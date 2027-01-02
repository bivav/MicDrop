#!/usr/bin/env python3
"""Finds where the apps drift apart. See AGENTS.md for the rules.

Usage: check.py            fails when something is wrong, and says what to do
       check.py --write    also writes the table of features in README.md again

It checks that
- every feature in shared/features has an entry for every app, whose tests and pictures exist,
- no feature is missing on a phone (the Mac may wait),
- colours, texts and icons come from shared/design, and no icon is there that nothing shows,
- the generated code and the table in README.md are up to date.
"""
import json
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
KINDS = {"done": "✓", "byHand": "✓", "missing": "Not yet", "different": "Different"}
PHONES = {"ios", "android"}  # A feature comes to both in the same change. Any other app may wait.

# Where each app's tests are, and where its own code is. A new app needs a line in both.
TESTS = {
    "ios": ["core/swift/Tests/**/*.swift", "apps/ios/Pictures/*.swift"],
    "android": ["core/kotlin/src/test/**/*.kt", "apps/android/app/src/test/**/*.kt", "apps/android/app/src/androidTest/**/*.kt"],
    "mac": ["apps/mac/Tests/**/*.swift"],
    "wear": ["apps/wear/src/test/**/*.kt", "apps/wear/src/androidTest/**/*.kt"],
}
SOURCES = ["apps/ios/App/**/*.swift", "apps/ios/Keyboard/**/*.swift", "apps/android/app/src/main/**/*.kt", "apps/android/app/src/main/res/values*/*.xml",
           "apps/mac/Sources/MicDropMac/*.swift", "apps/wear/src/main/kotlin/com/bivav/micdrop/wear/*.kt"]

COLOUR = re.compile(r"Color\((?:red|white|hue|\.sRGB|0x)|colorLiteral|\b0x[0-9A-Fa-f]{6,8}\b|Color\.(?:rgb|argb|parseColor)\(")
# A literal with a letter in it that isn't only a value put into it.
WORDS = r'"(?=(?:[^"\\$]|\\[^(])*[A-Za-z]{2})[^"]*"'
TEXT = re.compile(
    r"(?:\b(?:Text|Label|Button|Section|Toggle|Picker|TextField|SecureField|navigationTitle|alert|confirmationDialog|accessibility\w+|setText)"
    r"\(|\b(?:text|contentDescription|hint|label|title) = )" + WORDS)
STRING_RESOURCE = re.compile(r"<string (?!name=\"app_name\")")
# Icons of another set than shared/design/icons.json.
ICON = {
    ".swift": re.compile(r"\b(?:systemName|systemImage|systemSymbolName|symbolName)\s*:|SymbolConfiguration\("),
    ".kt": re.compile(r"\bR\.drawable\.|\bpainterResource\(|\bIcons\.\w+\.\w"),
}
ALLOWED = "// not in shared/design: "


def read_table(root):
    return json.loads((root / "shared/features/features.json").read_text(encoding="utf-8"))


def test_names(root, app):
    """The names of the tests in each file, by the file's name without its ending."""
    names = {}
    for pattern in TESTS.get(app, []):
        for path in root.glob(pattern):
            text = path.read_text(encoding="utf-8")
            found = re.findall(r"@Test\b(?:\([^\n]*\))?\s*(?:@\w+\s+)*fun(?:c)? (?:`([^`]+)`|(\w+))", text)
            found += [("", name) for name in re.findall(r"func (test\w+)", text)]
            names.setdefault(path.stem, set()).update(quoted or plain for quoted, plain in found)
    return names


def proof_problem(proof, tests, scenes):
    file, _, name = proof.partition(": ")
    if file == "picture":
        return None if name in scenes else f"there is no scene “{name}” in shared/pictures/scenes.json"
    if file not in tests:
        return f"there is no test file {file}"
    return None if name in tests[file] else f"there is no test “{name}” in {file}"


def feature_problems(root):
    table, problems = read_table(root), []
    apps, features = table["apps"], table["features"]
    scenes = json.loads((root / "shared/pictures/scenes.json").read_text(encoding="utf-8"))
    shared = scenes["keyboard"] + scenes["app"]
    scenes = {app: set(shared + scenes.get(app, [])) for app in apps}
    tests = {app: test_names(root, app) for app in apps}
    pages = {path.name: re.findall(r"^## (.+)$", path.read_text(encoding="utf-8"), re.M) for path in (root / "shared/features").glob("*.md")}

    for name, entry in features.items():
        if entry["page"] not in pages:
            problems.append(f"{name}: there is no page {entry['page']} in shared/features. Write it first.")
        elif entry["title"] not in pages[entry["page"]]:
            problems.append(f"{name}: {entry['page']} has no heading “## {entry['title']}”.")
        for app, title in apps.items():
            state = entry.get(app)
            if state is None:
                wait = "" if app in PHONES else f", or add {{\"{app}\": {{\"missing\": \"<why>\"}}}}"
                problems.append(f"{name} says nothing about {title}. Build it there too{wait}.")
                continue
            if not state or not set(state) <= set(KINDS):
                problems.append(f"{name} for {title} must be one of: {', '.join(KINDS)}.")
                continue
            if app in PHONES and "missing" in state:
                problems.append(f"{name} is missing on {title}. Build it there in the same change: every feature is on both phones.")
            for kind in set(state) - {"done"}:
                if not state[kind].strip():
                    problems.append(f"{name} for {title}: say why, or how it is checked.")
            if "done" in state and not state["done"]:
                problems.append(f"{name} for {title}: name the test or picture that proves it, or use byHand.")
            for proof in state.get("done", []):
                if problem := proof_problem(proof, tests[app], scenes[app]):
                    problems.append(f"{name} for {title}: {problem}.")

    used = {(entry["page"], entry["title"]) for entry in features.values()}
    for page, titles in sorted(pages.items()):
        problems += [f"“{title}” in {page} has no entry in shared/features/features.json. Add one, with every app."
                     for title in titles if (page, title) not in used]
    return problems


def source_problems(root):
    problems = []
    for pattern in SOURCES:
        for path in sorted(root.glob(pattern)):
            for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                if ALLOWED in line or line.lstrip().startswith(("//", "*", "/*")):
                    continue
                at = f"{path.relative_to(root)}:{number}"
                if path.suffix == ".xml":
                    if STRING_RESOURCE.search(line):
                        problems.append(f"{at}: a text written by hand. Put it in shared/design/strings.json and use Strings.")
                    continue
                if COLOUR.search(line):
                    problems.append(f"{at}: a colour written by hand. Put it in shared/design/tokens.json and use Design.Color.")
                if path.suffix in ICON and ICON[path.suffix].search(line):
                    problems.append(f"{at}: an icon of another set. Put it in shared/design/icons.json and use {'Image(line:)' if path.suffix == '.swift' else 'LineIcon'}.")
                if TEXT.search(line):
                    problems.append(f"{at}: a text written by hand. Put it in shared/design/strings.json and use Strings.")
    return problems


def icon_problems(root):
    path = root / "shared/design/icons.json"
    if not path.exists():
        return []
    code = "\n".join(file.read_text(encoding="utf-8") for pattern in SOURCES if pattern.endswith((".swift", ".kt")) for file in root.glob(pattern))
    problems = []
    for name in json.loads(path.read_text(encoding="utf-8"))["icons"]:
        first, *more = name.split("-")
        case = first + "".join(word.capitalize() for word in more)
        if not re.search(rf"\.{case}\b|\bLineIcon\.{name.replace('-', '_').upper()}\b", code):
            problems.append(f"shared/design/icons.json: nothing shows “{name}”. Take it out.")
    return problems


START, END = "<!-- features -->", "<!-- /features -->"


def table_text(root):
    table = read_table(root)
    apps = table["apps"]
    lines = [f"| Feature | {' | '.join(apps.values())} |", f"|---{'|---' * len(apps)}|"]
    pages = {}
    for entry in table["features"].values():
        pages.setdefault(entry["page"], []).append(entry)
    notes, whole = [], {}  # each note: the app, what it is about, and the reason
    for page, entries in pages.items():
        path = root / "shared/features" / page
        heading = re.search(r"^# (.+)$", path.read_text(encoding="utf-8"), re.M) if path.exists() else None
        title = heading.group(1) if heading else page
        cells = []
        for app, name in apps.items():
            states = [entry.get(app, {}) for entry in entries]
            if all(set(state) == {"different"} and state == states[0] for state in states):
                # One reason for the whole page gets one note, together with other such pages.
                reason = states[0]["different"]
                if (app, reason) not in whole:
                    notes.append((name, [], reason))
                    whole[app, reason] = len(notes)
                notes[whole[app, reason] - 1][1].append(title)
                cells.append(f"Different<sup>{whole[app, reason]}</sup>")
                continue
            open_points = [(kind, entry) for entry in entries for kind in ("missing", "different") if kind in entry.get(app, {})]
            marks = []
            for kind, entry in open_points:
                notes.append((name, [f"{title}: {entry['title'].lower()}"], f"{'Not yet: ' if kind == 'missing' else ''}{entry[app][kind]}"))
                marks.append(f"<sup>{len(notes)}</sup>")
            missing = [entry for kind, entry in open_points if kind == "missing"]
            cells.append(("Not yet" if len(missing) == len(entries) else "Partly" if missing else "✓") + " ".join(marks))
        lines.append(f"| [{title}](shared/features/{page}) | {' | '.join(cells)} |")
    return "\n".join(lines + [""] + [f"{i}. **{name}, {', '.join(about)}.** {reason}" for i, (name, about, reason) in enumerate(notes, 1)])


def readme_with_table(root):
    text = (root / "README.md").read_text(encoding="utf-8")
    before, start, rest = text.partition(START)
    _, end, after = rest.partition(END)
    if not start or not end:
        return None
    return f"{before}{START}\n{table_text(root)}\n{END}{after}"


def write_table(root):
    new = readme_with_table(root)
    if new:
        (root / "README.md").write_text(new, encoding="utf-8")


def table_problems(root):
    new = readme_with_table(root)
    if new is None:
        return [f"README.md has no {START} … {END} for the table of features."]
    if new != (root / "README.md").read_text(encoding="utf-8"):
        return ["The table in README.md is old. Run tools/parity/check.py --write."]
    return []


def generated_problems(root):
    result = subprocess.run([sys.executable, "-I", root / "shared/generate", "--check"], capture_output=True, text=True)
    return [result.stdout.strip() or result.stderr.strip()] if result.returncode else []


def all_problems(root):
    return feature_problems(root) + source_problems(root) + icon_problems(root) + table_problems(root) + generated_problems(root)


def main(arguments):
    if arguments not in ([], ["--write"]):
        print(__doc__)
        return 2
    if arguments:
        write_table(ROOT)
    problems = all_problems(ROOT)
    if problems:
        print("The apps drift apart (see AGENTS.md):\n" + "\n".join(f"- {problem}" for problem in problems))
        return 1
    print(f"{len(read_table(ROOT)['features'])} features, the same on every app or with a reason")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
