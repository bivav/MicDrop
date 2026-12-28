import pathlib
import subprocess
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
PROMPTS = ROOT / "shared/data/prompts"


def printed(*flags):
    return subprocess.run(["bash", str(ROOT / "tools/prompt-eval/run.sh"), "--print-prompt", *flags],
                          capture_output=True, text=True)


def words(name):
    return (PROMPTS / f"{name}.txt").read_text(encoding="utf-8").rstrip("\n")


class PromptTests(unittest.TestCase):
    """The samples are tried with the prompts the apps send."""

    def test_fix(self):
        result = printed("--only", "proofread")
        self.assertEqual((result.returncode, result.stderr), (0, ""))
        self.assertEqual(result.stdout.rstrip("\n"), words("proofread"))

    def test_dictation(self):
        for level in ("balanced", "polished"):
            for script in ("romanized", "nepali", "hindi"):
                with self.subTest(level=level, script=script):
                    result = printed("--level", level, "--script", script)
                    self.assertEqual((result.returncode, result.stderr), (0, ""))
                    # As CleanupPrompt puts them together: the language's rules go in their place
                    parts = [words("cleanup").replace("{language}", words("cleanup-language")), words(f"script-{script}"), words(f"level-{level}")]
                    self.assertIn("Never translate", result.stdout)
                    self.assertNotIn("{", result.stdout)
                    self.assertEqual(result.stdout, "\n".join(parts) + "\nThe transcript is between <transcript> tags.\n")


if __name__ == "__main__":
    unittest.main()
