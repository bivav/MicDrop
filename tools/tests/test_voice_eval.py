import importlib.util
import os
import pathlib
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

ROOT = pathlib.Path(__file__).resolve().parents[2]
TOOL = ROOT / "tools/prompt-eval/voice.py"
spec = importlib.util.spec_from_file_location("voice", TOOL)
voice = importlib.util.module_from_spec(spec)
spec.loader.exec_module(voice)


class VoiceTests(unittest.TestCase):
    """Recordings are tried with what the apps send, and judged by their words."""

    def test_the_prompt_is_the_apps(self):
        printed = subprocess.run(["bash", str(ROOT / "tools/prompt-eval/run.sh"), "--print-prompt"], capture_output=True, text=True)
        self.assertEqual(voice.rules(), printed.stdout)
        self.assertIn("ne", voice.setups("HEAD")["now"]["languages"])
        self.assertNotIn("hi", voice.setups("HEAD")["now, without Hindi"]["languages"])

    def test_spelling_either_way_is_right(self):
        self.assertEqual(voice.compare("Aaja hawa chiso-chiso cha, bato ma.", "aja hawa chiso chiso chha batoma 😊"), (1.0, []))

    def test_other_words_are_wrong(self):
        score, wrong = voice.compare("sky ekdam halka blue thiyo", "aakash ekdam halka blue tha")
        self.assertEqual(wrong, [("sky", "akash"), ("thiyo", "tha")])
        self.assertAlmostEqual(score, 0.6)
        self.assertEqual(voice.compare("ani", "")[0], 0)

    def test_the_sound_goes_with_its_languages(self):
        sent = []
        def answer(path, body, kind, key):
            sent.append((path, body))
            return {"text": " ani sky "} if "audio" in path else {"choices": [{"message": {"content": "Ani sky."}}]}
        with tempfile.TemporaryDirectory() as folder, mock.patch.object(voice, "ask", answer):
            file = pathlib.Path(folder) / "a.m4a"
            file.write_bytes(b"AUDIO")
            self.assertEqual(voice.dictate(file, {"hint": "HINT", "languages": ["en", "ne"], "rules": "RULES"}, "made-up"), ("ani sky", "Ani sky."))
        self.assertEqual(sent[0][1].count(b'name="languages[]"'), 2)
        for part in (b"HINT", b"AUDIO", b"gpt-transcribe"):
            self.assertIn(part, sent[0][1])
        self.assertIn(b"<transcript>\\nani sky\\n</transcript>", sent[1][1])

    def test_it_says_what_is_missing(self):
        without = {name: value for name, value in os.environ.items() if name != "OPENAI_API_KEY"}
        with tempfile.TemporaryDirectory() as folder:
            def run():
                return subprocess.run([sys.executable, str(TOOL), folder], capture_output=True, text=True, env=without)
            self.assertIn("No recordings", run().stderr)
            (pathlib.Path(folder) / "a.txt").write_text("hi")
            (pathlib.Path(folder) / "a.m4a").write_bytes(b"AUDIO")
            self.assertIn("OPENAI_API_KEY is not set", run().stderr)


if __name__ == "__main__":
    unittest.main()
