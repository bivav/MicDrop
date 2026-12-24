import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "pictures"))
import compare  # noqa: E402


class CompareTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.old, self.new = pathlib.Path(folder.name, "old"), pathlib.Path(folder.name, "new")
        self.old.mkdir()
        self.new.mkdir()

    def draw(self, folder, name="a.png", colour=(200, 200, 200), changed=0, by=100, width=100, height=20):
        pixels = [colour] * (width * height)
        for i in range(changed):
            pixels[i] = tuple(v - by for v in colour)
        rows = [bytes(v for p in pixels[y * width:(y + 1) * width] for v in p) for y in range(height)]
        compare.write_png(folder / name, width, height, rows)

    def result(self):
        return compare.main([str(self.old), str(self.new)])

    def test_same_picture_passes(self):
        self.draw(self.old)
        self.draw(self.new)
        self.assertEqual(self.result(), 0)

    def test_a_few_changed_pixels_pass(self):
        self.draw(self.old)
        self.draw(self.new, changed=10)  # 0.5% of 2,000
        self.assertEqual(self.result(), 0)

    def test_more_changed_pixels_fail(self):
        self.draw(self.old)
        self.draw(self.new, changed=11)
        self.assertEqual(self.result(), 1)

    def test_slight_shade_everywhere_passes_and_clear_one_fails(self):
        self.draw(self.old)
        self.draw(self.new, colour=(224, 200, 200))
        self.assertEqual(self.result(), 0)
        self.draw(self.new, colour=(225, 200, 200))
        self.assertEqual(self.result(), 1)

    def test_other_size_missing_and_new_pictures_fail(self):
        self.draw(self.old)
        self.assertEqual(self.result(), 1)
        self.draw(self.new, width=101)
        self.assertEqual(self.result(), 1)
        self.draw(self.new)
        self.draw(self.new, name="b.png")
        self.assertEqual(self.result(), 1)

    def test_nothing_approved_fails(self):
        self.draw(self.new)
        self.assertEqual(self.result(), 1)


if __name__ == "__main__":
    unittest.main()
