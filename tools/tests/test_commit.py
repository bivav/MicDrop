import pathlib
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
SCRIPT = "tools/release/commit.sh"


class CommitTests(unittest.TestCase):
    """What the apps say they were built from."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.top = pathlib.Path(folder.name)
        self.repo = self.top / "a repo"
        (self.repo / SCRIPT).parent.mkdir(parents=True)
        shutil.copy(ROOT / SCRIPT, self.repo / SCRIPT)
        shutil.copy(ROOT / ".gitattributes", self.repo)

    def git(self, *arguments):
        return subprocess.run(["git", "-c", "user.name=test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false", *arguments],
                              cwd=self.repo, check=True, capture_output=True).stdout

    def commit(self):
        self.git("init", "-q")
        self.git("add", ".")
        self.git("commit", "-qm", "test")
        return self.git("rev-parse", "HEAD").decode()[:7]

    def said(self, folder):
        return subprocess.run(["sh", str(folder / SCRIPT)], check=True, capture_output=True, text=True).stdout.strip()

    def test_the_commit(self):
        self.assertEqual(self.commit(), self.said(self.repo))

    def test_a_plus_when_files_were_changed_or_added(self):
        commit = self.commit()
        (self.repo / "new").write_text("x")
        self.assertEqual(commit + "+", self.said(self.repo))
        (self.repo / "new").unlink()
        (self.repo / ".gitattributes").write_text("")
        self.assertEqual(commit + "+", self.said(self.repo))

    def test_exported_without_git_as_the_renewal_does(self):
        commit = self.commit()
        out = self.top / "out"
        out.mkdir()
        subprocess.run(["tar", "-x", "-C", str(out)], input=self.git("archive", "HEAD"), check=True)
        self.assertFalse((out / ".git").exists())
        self.assertEqual(commit, self.said(out))

    def test_nothing_without_git(self):
        self.assertEqual("", self.said(self.repo))

    def test_nothing_from_a_repository_around_it(self):
        subprocess.run(["git", "init", "-q", str(self.top)], check=True)
        self.assertEqual("", self.said(self.repo))

    def test_every_app_for_phones_uses_it(self):
        for file in ("apps/ios/project.yml", "apps/android/app/build.gradle.kts"):
            self.assertTrue(re.search(re.escape(SCRIPT), (ROOT / file).read_text()), file)


if __name__ == "__main__":
    unittest.main()
