#!/usr/bin/env bash
# Prompt-tuning harness: runs samples.json through the real cleanup prompt.
# Key is read only from env OPENAI_API_KEY. Never echoed or written to disk.
set -u
set -o pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SWIFT="$DIR/../../core/swift/Sources/DictationCore/OpenAI/CleanupPrompt.swift"
PROOF_SWIFT="$DIR/../../core/swift/Sources/DictationCore/OpenAI/ProofreadPrompt.swift"
SAMPLES="$DIR/samples.json"
MODEL="gpt-6-luna"
REASONING="none"
PROMPT_FILE=""
PRINT_PROMPT=0
LEVEL="balanced"
SCRIPT="romanized"
ONLY=""

need_val() { [ "$#" -ge 2 ] || { echo "missing value for $1" >&2; echo "usage: run.sh [--prompt FILE] [--model NAME] [--reasoning EFFORT] [--level light|balanced|polished] [--script romanized|nepali|hindi] [--only cleanup|proofread|lang] [--print-prompt]" >&2; exit 2; }; }

while [ $# -gt 0 ]; do
  case "$1" in
    --prompt) need_val "$@"; PROMPT_FILE="${2:-}"; shift 2 ;;
    --reasoning) need_val "$@"; REASONING="${2:-}"; shift 2 ;;
    --model) need_val "$@"; MODEL="${2:-}"; shift 2 ;;
    --level) need_val "$@"; LEVEL="${2:-}"; shift 2 ;;
    --script) need_val "$@"; SCRIPT="${2:-}"; shift 2 ;;
    --only) need_val "$@"; ONLY="${2:-}"; shift 2 ;;
    --print-prompt) PRINT_PROMPT=1; shift ;;
    -h|--help) echo "usage: run.sh [--prompt FILE] [--model NAME] [--reasoning EFFORT] [--level light|balanced|polished] [--script romanized|nepali|hindi] [--only cleanup|proofread|lang] [--print-prompt]"; exit 0 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done
case "$LEVEL" in light|balanced|polished) ;; *) echo "invalid --level '$LEVEL' (use light|balanced|polished)" >&2
  echo "usage: run.sh [--prompt FILE] [--model NAME] [--reasoning EFFORT] [--level light|balanced|polished] [--script romanized|nepali|hindi] [--only cleanup|proofread|lang] [--print-prompt]" >&2; exit 2 ;; esac

case "$SCRIPT" in romanized|nepali|hindi) ;; *) echo "invalid --script '$SCRIPT' (use romanized|nepali|hindi)" >&2; exit 2 ;; esac
case "$ONLY" in ""|all|cleanup|proofread|lang) ;; *) echo "invalid --only '$ONLY' (use cleanup|proofread|lang)" >&2; exit 2 ;; esac

# Rebuild exactly what CleanupPrompt.prompt(for: level, script:) returns:
# base literal + "\n" + script literal + "\n" + level literal + "\nThe transcript is between <transcript> tags.\n".
# With kind "proofread" it returns ProofreadPrompt.system instead.
# Swift strips the closing delimiter's indentation from every line; the newline before the closing """ is excluded.
extract_prompt() { # kind(cleanup|proofread) script
  python3 -I - "$SWIFT" "$LEVEL" "${2:-romanized}" "$1" "$PROOF_SWIFT" <<'PY'
import sys
kind = sys.argv[4]
lines = open(sys.argv[5 if kind == "proofread" else 1], encoding="utf-8").read().split("\n")
level = sys.argv[2]
script = sys.argv[3]

def l_(i): return lines[i]

def literal(marker, after="static let base ="):
    a = next((i for i, l in enumerate(lines) if after in l), None)
    if a is None: sys.exit("marker not found: " + after)
    m = next((i for i in range(a, len(lines)) if marker in l_(i)), None)
    if m is None: sys.exit("marker not found: " + marker)
    start = next((i for i in range(m, len(lines)) if lines[i].rstrip().endswith('"""') and lines[i].count('"""') == 1), None)
    if start is None: sys.exit("no opening \"\"\" after " + marker)
    end = next((i for i in range(start + 1, len(lines)) if lines[i].strip() == '"""'), None)
    if end is None: sys.exit("no closing \"\"\" after " + marker)
    indent = lines[end][: len(lines[end]) - len(lines[end].lstrip())]
    body = []
    for l in lines[start + 1 : end]:
        if l.startswith(indent): l = l[len(indent):]
        elif l.strip(): sys.exit("line less indented than closing delimiter")
        body.append(l)
    text = "\n".join(body)
    if "\\" in text: sys.exit("backslash escape in literal; extractor does not handle it")
    return text

if kind == "proofread":
    sys.stdout.write(literal("static let system =", after="static let system ="))
    sys.exit(0)
base = literal("static let base =")
srules = literal("case ." + script + ":", after="static func scriptRules")
rules = literal("case ." + level + ":", after="static func levelRules")
sys.stdout.write(base + "\n" + srules + "\n" + rules + "\nThe transcript is between <transcript> tags.\n")
PY
}

# prompt_for KIND SCRIPT -> sets PROMPT. A --prompt FILE replaces the cleanup prompt (not proofread's).
prompt_for() {
  if [ "$1" = cleanup ] && [ -n "$PROMPT_FILE" ]; then PROMPT="$(cat "$PROMPT_FILE")"; return; fi
  # trailing "x" keeps the final newline that $(...) would otherwise strip
  PROMPT="$(extract_prompt "$1" "$2" && printf x)" || { echo "failed to extract the $1 prompt" >&2; exit 2; }
  PROMPT="${PROMPT%x}"
}
[ -z "$PROMPT_FILE" ] || [ -f "$PROMPT_FILE" ] || { echo "prompt file not found: $PROMPT_FILE" >&2; exit 2; }

if [ "$PRINT_PROMPT" = 1 ]; then
  if [ "$ONLY" = proofread ]; then prompt_for proofread ""; else prompt_for cleanup "$SCRIPT"; fi
  printf '%s' "$PROMPT"; exit 0
fi

if [ -z "${OPENAI_API_KEY:-}" ]; then
  echo "OPENAI_API_KEY is not set. In your own terminal run: export OPENAI_API_KEY=...  (do not paste the key into chat)" >&2
  exit 1
fi
command -v curl >/dev/null || { echo "curl is required" >&2; exit 2; }
HAVE_JQ=0; command -v jq >/dev/null && HAVE_JQ=1
[ "$HAVE_JQ" = 1 ] || command -v python3 >/dev/null || { echo "need jq or python3" >&2; exit 2; }

# JSON helpers
sample_field() { # idx field  (missing optional fields print empty)
  if [ "$HAVE_JQ" = 1 ]; then jq -r ".[$1].$2 // empty" "$SAMPLES"
  else python3 -I -c 'import json,sys;print(json.load(open(sys.argv[1]))[int(sys.argv[2])].get(sys.argv[3],""))' "$SAMPLES" "$1" "$2"; fi
}
# Reasoning models (gpt-6*/gpt-5*) get reasoning_effort/verbosity; others get temperature 0.2.
case "$MODEL" in gpt-6*|gpt-5*) IS_REASONING=1 ;; *) IS_REASONING=0 ;; esac
build_body() { # prompt user model
  if [ "$HAVE_JQ" = 1 ]; then
    jq -n --arg p "$1" --arg u "$2" --arg m "$3" --arg r "$REASONING" --argjson rs "$IS_REASONING" \
      '{model:$m,messages:[{role:"system",content:$p},{role:"user",content:$u}],store:false}
       + (if $rs == 1 then {reasoning_effort:$r,verbosity:"low",max_completion_tokens:400} else {temperature:0.2} end)'
  else
    python3 -I -c 'import json,sys
b={"model":sys.argv[3],"messages":[{"role":"system","content":sys.argv[1]},{"role":"user","content":sys.argv[2]}],"store":False}
if sys.argv[5]=="1": b.update({"reasoning_effort":sys.argv[4],"verbosity":"low","max_completion_tokens":400})
else: b["temperature"]=0.2
print(json.dumps(b))' "$1" "$2" "$3" "$REASONING" "$IS_REASONING"
  fi
}
extract_content() { # json on stdin
  if [ "$HAVE_JQ" = 1 ]; then jq -r '.choices[0].message.content // empty'
  else python3 -I -c 'import json,sys;print(json.load(sys.stdin)["choices"][0]["message"]["content"] or "")'; fi
}
extract_error() {
  if [ "$HAVE_JQ" = 1 ]; then jq -r '.error.message // "unexpected response"' 2>/dev/null || echo "unparseable response"
  else echo "API error"; fi
}

if [ "$HAVE_JQ" = 1 ]; then COUNT="$(jq length "$SAMPLES")"
else COUNT="$(python3 -I -c 'import json,sys;print(len(json.load(open(sys.argv[1]))))' "$SAMPLES")"; fi

if [ -n "$PROMPT_FILE" ]; then LEVEL_LABEL="n/a (custom file $PROMPT_FILE)"; else LEVEL_LABEL="$LEVEL"; fi
TS="$(date +%Y%m%d-%H%M%S)"
OUT="$DIR/results-$TS.md"
{
  echo "# Prompt eval $TS"
  echo
  if [ "$IS_REASONING" = 1 ]; then echo "Model: $MODEL | reasoning_effort $REASONING | verbosity low | prompt: ${PROMPT_FILE:-CleanupPrompt.swift} | level: $LEVEL_LABEL"
  else echo "Model: $MODEL | temperature 0.2 | prompt: ${PROMPT_FILE:-CleanupPrompt.swift} | level: $LEVEL_LABEL"; fi
  echo
} > "$OUT"

emit() { # id category transcript output expect latency
  printf '=== %s [%s] (%s)\n  transcript: %s\n  output    : %s\n  expect    : %s\n\n' "$1" "$2" "$6" "$3" "$4" "$5"
  {
    printf '## %s (%s) - %s\n\n' "$1" "$2" "$6"
    printf -- '- **Transcript:** %s\n- **Expect:** %s\n- **Output:**\n\n```\n%s\n```\n\n' "$3" "$5" "$4"
  } >> "$OUT"
}

i=0
while [ "$i" -lt "$COUNT" ]; do
  id="$(sample_field $i id)"; cat_="$(sample_field $i category)"
  tr_="$(sample_field $i transcript)"; ex="$(sample_field $i expect)"
  mode="$(sample_field $i mode)"; [ -n "$mode" ] || mode=cleanup
  scr="$(sample_field $i script)"; [ -n "$scr" ] || scr="$SCRIPT"
  case "$ONLY" in
    ""|all) ;;
    cleanup|proofread) [ "$mode" = "$ONLY" ] || { i=$((i+1)); continue; } ;;
    lang) case "$id" in lang-*) ;; *) i=$((i+1)); continue ;; esac ;;
  esac
  prompt_for "$mode" "$scr"
  [ "$mode" = cleanup ] && cat_="$cat_ · script $scr"
  if [ -z "$(printf '%s' "$tr_" | tr -d '[:space:]')" ]; then
    emit "$id" "$cat_" "$tr_" "(skipped: empty → expect nothing inserted)" "$ex" "0 ms"
    i=$((i+1)); continue
  fi
  if [ "$mode" = proofread ]; then user="$(printf '<text>\n%s\n</text>' "$tr_")"
  else user="$(printf '<transcript>\n%s\n</transcript>' "$tr_")"; fi
  body="$(build_body "$PROMPT" "$user" "$MODEL")"
  start=$(python3 -I -c 'import time;print(int(time.time()*1000))')
  resp="$(printf '%s' "$body" | curl -sS --max-time 60 https://api.openai.com/v1/chat/completions \
    -H "Content-Type: application/json" -K <(printf 'header = "Authorization: Bearer %s"\n' "$OPENAI_API_KEY") \
    --data-binary @- 2>&1)"
  end=$(python3 -I -c 'import time;print(int(time.time()*1000))')
  lat="$((end-start)) ms"
  if result="$(printf '%s' "$resp" | extract_content 2>/dev/null)" && [ -n "$result" ]; then :
  else result="(error: $(printf '%s' "$resp" | extract_error))"; fi
  emit "$id" "$cat_" "$tr_" "$result" "$ex" "$lat"
  i=$((i+1))
done
echo "Wrote $OUT"
