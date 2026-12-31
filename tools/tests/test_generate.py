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


class IconTests(unittest.TestCase):
    def test_every_command_becomes_lines_and_curves(self):
        self.assertEqual(generate.simple_path("m6 9 6 6 6-6"), "M 6 9 L 12 15 L 18 9")
        self.assertEqual(generate.simple_path("M3 6h18v2H3z"), "M 3 6 L 21 6 L 21 8 L 3 8 Z")
        self.assertEqual(generate.simple_path("M8 14s1.5 2 4 2"), "M 8 14 C 8 14 9.5 16 12 16")
        self.assertEqual(generate.simple_path("M0 0q3 3 6 0"), "M 0 0 C 2 2 4 2 6 0")

    def test_an_arc_goes_through_where_it_should(self):
        path = generate.simple_path("M2 12a10 10 0 0 1 10-10")
        self.assertEqual(path, "M 2 12 C 2 6.477 6.477 2 12 2")
        self.assertEqual(generate.simple_path("M2 12a10 10 0 0110-10"), path) # the flags stick to the next number

    def test_a_path_that_makes_no_sense(self):
        for data in ("M1", "M1 2B3 4", "M1 2L3 x"):
            with self.assertRaises(generate.Problem):
                generate.simple_path(data)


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


class AppIconTests(unittest.TestCase):
    def test_androids_icon_is_drawn_from_the_iphones(self):
        files = {path.name: text for path, text in generate.app_icon_files().items()}
        self.assertEqual(set(files), {"icon_background.xml", "icon_foreground.xml", "icon_monochrome.xml"})
        for shape in (generate.ICON / "Assets").glob("*.svg"):
            path = generate.ET.parse(shape).getroot()[0].get("d")
            self.assertIn(path, files["icon_foreground.xml"], shape.name)
            self.assertIn(path, files["icon_monochrome.xml"], shape.name)
        self.assertIn("#FFFFB184", files["icon_foreground.xml"])  # the orange of the head
        self.assertIn("#FF2A151D", files["icon_background.xml"])

    def test_the_bounds_of_a_curve_leave_out_what_only_bends_it(self):
        self.assertEqual(generate.path_bounds("M0 0Q50 100 100 0Z"), (0, 0, 100, 50))

    def test_a_path_it_cannot_read_is_said(self):
        with self.assertRaises(generate.Problem):
            generate.path_bounds("M0 0A5 5 0 0 1 10 10")


if __name__ == "__main__":
    unittest.main()
