import importlib.util
import json
import pathlib
import re
import tempfile
import unittest

PATH = pathlib.Path(__file__).resolve().parents[1] / "parity" / "check.py"
spec = importlib.util.spec_from_file_location("parity", PATH)
parity = importlib.util.module_from_spec(spec)
spec.loader.exec_module(parity)


class FeatureTests(unittest.TestCase):
    """Each starts from a small repository where everything is right, and breaks one thing."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = pathlib.Path(folder.name)
        self.write("shared/pictures/scenes.json", json.dumps({"keyboard": ["keys"], "app": ["setup"], "ios": ["home"]}))
        self.write("shared/features/fix.md", "# Fix\n\n## Button\n\nText\n")
        self.write("core/swift/Tests/DictationCoreTests/FixTests.swift", "@Test func fixes() {}\n@Test(arguments: [1]) func many(n: Int) {}\n")
        self.write("apps/android/app/src/test/kotlin/FixTest.kt", "@Test fun `it fixes, really`() = bench {}\n@Test fun plain() {}\n")
        self.write("README.md", "Hello\n<!-- features -->\n<!-- /features -->\n")
        self.entry = {"page": "fix.md", "title": "Button", "ios": {"done": ["FixTests: fixes", "picture: keys"]},
                      "android": {"done": ["FixTest: it fixes, really"]}}
        self.apps = {"ios": "iPhone", "android": "Android"}
        self.save()
        parity.write_table(self.root)

    def write(self, name, text):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def save(self):
        self.write("shared/features/features.json", json.dumps(
            {"about": "", "apps": self.apps, "features": {"fix.button": self.entry}}))

    def problems(self):
        self.save()
        return "\n".join(parity.feature_problems(self.root) + parity.table_problems(self.root) + parity.source_problems(self.root))

    def test_an_icon_of_another_set(self):
        self.write("apps/ios/App/Page.swift", 'Image(line: .trash2)\nImage(systemName: "trash")\nImage(systemName: "mic") // not in shared/design: why\n')
        found = [problem for problem in self.problems().splitlines() if "another set" in problem]
        self.assertEqual(len(found), 1)
        self.assertIn("Page.swift:2", found[0])

    def test_an_icon_of_another_set_on_android(self):
        self.write("apps/android/app/src/main/kotlin/Page.kt", "Symbol(LineIcon.TRASH_2)\nlook.icon(R.drawable.ic_bin)\nIcon(Icons.Default.Delete, null)\n")
        found = [problem for problem in self.problems().splitlines() if "another set" in problem]
        self.assertEqual([re.search(r"Page.kt:\d", problem)[0] for problem in found], ["Page.kt:2", "Page.kt:3"])

    def test_an_icon_that_nothing_shows(self):
        self.write("shared/design/icons.json", json.dumps({"icons": {"trash-2": {}, "undo-2": {}, "x": {}}}))
        self.write("apps/ios/App/Page.swift", "Image(line: .trash2)\nImage(line: isOpen ? .x : .undo2)\n")
        self.assertEqual(parity.icon_problems(self.root), [])
        self.write("apps/ios/App/Page.swift", "Image(line: .trash2)\nImage(line: .undo2)\n")
        self.write("apps/android/app/src/main/kotlin/Page.kt", "Symbol(LineIcon.X)\n")
        self.assertEqual(parity.icon_problems(self.root), [])
        self.write("apps/android/app/src/main/kotlin/Page.kt", "Symbol(LineIcon.UNDO_2)\n")
        self.assertIn("nothing shows “x”", "\n".join(parity.icon_problems(self.root)))

    def test_nothing_wrong(self):
        self.assertEqual(self.problems(), "")

    def test_an_app_without_an_entry(self):
        del self.entry["android"]
        found = self.problems()
        self.assertIn("fix.button says nothing about Android. Build it there too.", found)
        self.assertNotIn("missing", found)

    def test_nothing_is_missing_on_a_phone(self):
        done = {"ios": self.entry["ios"], "android": self.entry["android"]}
        for app, title in (("ios", "iPhone"), ("android", "Android")):
            for state in ({"missing": "The other phone first."}, {**done[app], "missing": "Half of it."}):
                self.entry.update(done)
                self.entry[app] = state
                self.assertIn(f"fix.button is missing on {title}. Build it there in the same change", self.problems())

    def test_the_mac_may_wait(self):
        self.apps["mac"] = "Mac"
        self.assertIn('fix.button says nothing about Mac. Build it there too, or add {"mac": {"missing": "<why>"}}.', self.problems())
        self.entry["mac"] = {"missing": "The phones first."}
        self.save()
        parity.write_table(self.root)
        self.assertEqual(self.problems(), "")
        self.assertIn("Not yet: The phones first.", (self.root / "README.md").read_text())

    def test_a_test_that_does_not_exist(self):
        self.entry["ios"] = {"done": ["FixTests: fixesMore"]}
        self.assertIn("no test “fixesMore” in FixTests", self.problems())
        self.entry["ios"] = {"done": ["Nowhere: fixes"]}
        self.assertIn("no test file Nowhere", self.problems())

    def test_the_test_of_another_app_proves_nothing(self):
        self.entry["android"] = {"done": ["FixTests: fixes"]}
        self.assertIn("no test file FixTests", self.problems())

    def test_a_test_with_arguments_and_a_plain_one(self):
        self.entry["ios"] = {"done": ["FixTests: many"]}
        self.entry["android"] = {"done": ["FixTest: plain"]}
        self.assertEqual(self.problems(), "")

    def test_a_picture_only_one_app_draws(self):
        self.entry["ios"] = {"done": ["picture: home"]}
        self.save()
        self.assertEqual(parity.feature_problems(self.root), [])
        self.entry["android"] = {"done": ["picture: home"]}
        self.save()
        self.assertEqual(len(parity.feature_problems(self.root)), 1)

    def test_a_picture_that_is_not_drawn(self):
        self.entry["ios"] = {"done": ["picture: nothing"]}
        self.assertIn("no scene “nothing”", self.problems())

    def test_done_without_proof(self):
        self.entry["ios"] = {"done": []}
        self.assertIn("name the test", self.problems())

    def test_reasons_are_needed(self):
        for kind in ("missing", "different", "byHand"):
            self.entry["ios"] = {kind: ""}
            self.assertIn("say why", self.problems())
        self.entry["ios"] = {"later": "x"}
        self.assertIn("fix.button for iPhone must be one of", self.problems())

    def test_a_page_or_heading_that_does_not_exist(self):
        self.entry["title"] = "Knob"
        self.assertIn("fix.md has no heading “## Knob”", self.problems())
        self.entry["page"] = "other.md"
        self.assertIn("there is no page other.md", self.problems())

    def test_a_heading_without_an_entry(self):
        self.write("shared/features/fix.md", "# Fix\n\n## Button\n\n## New thing\n")
        self.assertIn("“New thing” in fix.md has no entry", self.problems())

    def test_an_old_table_in_the_readme(self):
        self.entry["android"] = {"different": "issue 12"}
        self.assertIn("README.md", self.problems())
        parity.write_table(self.root)
        self.assertEqual(self.problems(), "")
        self.assertIn("issue 12", (self.root / "README.md").read_text())

    def test_a_page_with_one_reason_gets_one_note(self):
        self.entry["ios"] = {"different": "No keys there."}
        self.write("shared/features/keys.md", "# Keys\n\n## Row\n\n## Column\n")
        rows = [{"page": "keys.md", "title": title, "ios": {"different": "No keys there."}, "android": {"byHand": "Look."}} for title in ("Row", "Column")]
        table = {"about": "", "apps": {"ios": "iPhone", "android": "Android"}, "features": {"fix.button": self.entry, "keys.row": rows[0], "keys.column": rows[1]}}
        self.write("shared/features/features.json", json.dumps(table))
        text = parity.table_text(self.root)
        self.assertIn("| [Fix](shared/features/fix.md) | Different<sup>1</sup> | ✓ |", text)
        self.assertIn("| [Keys](shared/features/keys.md) | Different<sup>1</sup> | ✓ |", text)
        self.assertTrue(text.endswith("\n1. **iPhone, Fix, Keys.** No keys there."))
        rows[1]["ios"] = {"different": "No columns."}
        self.write("shared/features/features.json", json.dumps(table))
        self.assertIn("✓<sup>2</sup> <sup>3</sup>", parity.table_text(self.root))

    def test_colours_written_by_hand(self):
        for app, line in (("ios/App/A.swift", "let c = Color(red: 1, green: 0, blue: 0)"), ("mac/Sources/MicDropMac/A.swift", "Color(white: 0.5)"), ("ios/Keyboard/A.swift", "UIColor(white: 0.5, alpha: 1)"),
                          ("android/app/src/main/kotlin/A.kt", "val c = 0xFF112233"), ("android/app/src/main/kotlin/A.kt", 'Color.parseColor("#112233")')):
            self.write(f"apps/{app}", f"// one\n{line}\n")
            found = self.problems()
            self.assertIn(f"apps/{app}:2", found)
            self.assertIn("shared/design/tokens.json", found)
            self.write(f"apps/{app}", f"{line} // not in shared/design: a mask\n")
            self.assertEqual(self.problems(), "")

    def test_texts_written_by_hand(self):
        for app, line in (("ios/App/A.swift", 'Text("Hello there")'), ("mac/Sources/MicDropMac/A.swift", 'Toggle("Hello", isOn: $on)'), ("ios/App/A.swift", 'Button("Save", action: save)'),
                          ("android/app/src/main/kotlin/A.kt", 'Text("Hello")'), ("android/app/src/main/kotlin/A.kt", 'text = "Hello"'),
                          ("android/app/src/main/kotlin/A.kt", 'contentDescription = "Close"'),
                          ("android/app/src/main/res/values/a.xml", '<string name="hello">Hello</string>')):
            self.write(f"apps/{app}", line + "\n")
            found = self.problems()
            self.assertIn(f"apps/{app}:1", found)
            self.assertIn("shared/design/strings.json", found)
            (self.root / "apps" / app).unlink()

    def test_what_is_no_text(self):
        self.write("apps/ios/App/A.swift", 'Text("\\(count)")\n// Text("in a comment")\nImage("Logo")\n')
        self.write("apps/android/app/src/main/kotlin/A.kt", 'text = "$count"\nval name = "swipe-words.bin"\n')
        self.assertEqual(self.problems(), "")


class RepositoryTests(unittest.TestCase):
    def test_this_repository(self):
        self.assertEqual(parity.all_problems(parity.ROOT), [])


if __name__ == "__main__":
    unittest.main()
