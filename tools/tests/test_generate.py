import importlib.machinery
import importlib.util
import pathlib
import unittest

PATH = pathlib.Path(__file__).resolve().parents[2] / "shared" / "generate"
loader = importlib.machinery.SourceFileLoader("generate", str(PATH))
generate = importlib.util.module_from_spec(importlib.util.spec_from_loader("generate", loader))
loader.exec_module(generate)


class LiteralTests(unittest.TestCase):
    def test_quotes_backslashes_and_line_breaks(self):
        self.assertEqual(generate.swift_text('a "b" \\ c\nd'), '"a \\"b\\" \\\\ c\\nd"')
        self.assertEqual(generate.kotlin_text('a "b" \\ c\nd'), '"a \\"b\\" \\\\ c\\nd"')

    def test_dollar_is_escaped_in_kotlin_only(self):
        self.assertEqual(generate.kotlin_text("$5"), '"\\$5"')
        self.assertEqual(generate.swift_text("$5"), '"$5"')

    def test_other_scripts_and_emoji_stay_readable(self):
        self.assertEqual(generate.kotlin_text("आज 🙏"), '"आज 🙏"')


class TextTests(unittest.TestCase):
    def lines(self, value, platform="ios"):
        return generate.text_lines("group.name", value, platform)

    def test_plain_text(self):
        self.assertEqual(self.lines("Fix"), ['public static let name = "Fix"'])
        self.assertEqual(self.lines("Fix", "android"), ['const val name: String = "Fix"'])

    def test_blanks_become_parameters_in_order(self):
        text = "{count:int} of {what}"
        self.assertEqual(self.lines(text), ['public static func name(count: Int, what: String) -> String { "\\(count) of \\(what)" }'])
        self.assertEqual(self.lines(text, "android"), ['fun name(count: Int, what: String): String = "${count} of ${what}"'])

    def test_text_that_differs_needs_a_reason(self):
        self.assertEqual(self.lines({"ios": "iPhone", "android": "phone", "why": "device name"}, "android"),
                         ['const val name: String = "phone"'])
        with self.assertRaisesRegex(generate.Problem, "group.name.*why"):
            self.lines({"ios": "iPhone", "android": "phone"})

    def test_text_for_one_app_only_is_left_out_of_the_other(self):
        self.assertEqual(self.lines({"ios": "Full Access", "why": "iPhone only"}, "android"), [])

    def test_unknown_app_is_refused(self):
        with self.assertRaisesRegex(generate.Problem, "andriod"):
            self.lines({"ios": "a", "andriod": "b", "why": "typo"})


class ColourTests(unittest.TestCase):
    def test_opacity_is_optional(self):
        self.assertEqual(generate.colour("#0F0F11"), (0x0F0F11, 255))
        self.assertEqual(generate.colour("#FFFFFF0F"), (0xFFFFFF, 15))

    def test_bad_colour_is_refused(self):
        with self.assertRaises(generate.Problem):
            generate.colour("#FFF")


class MacTests(unittest.TestCase):
    def test_only_the_mac_gets_its_texts_and_colours(self):
        (path, text), = generate.mac_files().items()
        self.assertEqual(path, generate.MAC / "MacDesign.swift")
        self.assertIn('        static func title(key: String) -> String { "Tap \\(key), and talk" }\n', text)
        self.assertIn("static let voice = ThemeColor(dark: 0x", text)
        self.assertNotIn("public", text)
        self.assertNotIn("Tap \\(key)", "".join(generate.design_files().values()))


class ProjectTests(unittest.TestCase):
    def test_generated_twice_is_the_same(self):
        self.assertEqual(generate.outputs(), generate.outputs())

    def test_committed_files_are_up_to_date(self):
        self.assertEqual(generate.out_of_date(), [])


if __name__ == "__main__":
    unittest.main()
