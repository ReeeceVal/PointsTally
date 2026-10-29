"""Tests for version.py, the apps' version:  py tools/test_version.py"""
import contextlib
import io
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import version as v  # noqa: E402

BEFORE_STORE = "| 021 | planned | platform | **Store publication.** |\n"
AFTER_STORE = "| 021 | done | platform | **Store publication.** |\n"


class Format(unittest.TestCase):

    def test_plain_and_beta_versions_parse(self):
        self.assertEqual(v.parse("1.0.0"), (1, 0, 0, None))
        self.assertEqual(v.parse("1.2.10-b3"), (1, 2, 10, 3))

    def test_anything_else_is_refused(self):
        for bad in ("1.0", "1.0.0-beta.1", "1.0.0-b0", "1.0.0-b01", "01.0.0", "1.0.0b1", "v1.0.0", ""):
            self.assertIsNone(v.parse(bad), bad)

    def test_betas_sort_by_number_and_before_their_release(self):
        versions = ["1.0.0", "1.0.0-b10", "1.1.0-b1", "1.0.0-b9", "0.9.9"]
        self.assertEqual(sorted(versions, key=v.sort_key),
                         ["0.9.9", "1.0.0-b9", "1.0.0-b10", "1.0.0", "1.1.0-b1"])

    def test_the_repo_holds_a_valid_version(self):
        with open(v.ROADMAP, encoding="utf-8") as f:
            self.assertEqual(v.problems(v.read(), f.read()), [])


class BeforeTheStore(unittest.TestCase):

    def test_a_beta_is_fine(self):
        self.assertEqual(v.problems("1.0.0-b4", BEFORE_STORE), [])

    def test_a_plain_version_is_refused_until_the_store_row_is_done(self):
        self.assertTrue(v.problems("1.0.0", BEFORE_STORE))
        self.assertEqual(v.problems("1.0.0", AFTER_STORE), [])

    def test_a_malformed_version_is_refused(self):
        self.assertTrue(v.problems("1.0.0-beta.1", AFTER_STORE))


class Next(unittest.TestCase):

    def test_the_next_beta_of_the_same_version(self):
        self.assertEqual(v.next_version("1.0.0-b2", beta=True), "1.0.0-b3")

    def test_a_plain_version_starts_the_raised_parts_first_beta(self):
        self.assertEqual(v.next_version("1.0.0", beta=True, part="minor"), "1.1.0-b1")
        self.assertEqual(v.next_version("1.2.3", beta=True, part="patch"), "1.2.4-b1")
        self.assertEqual(v.next_version("1.2.3", beta=True, part="major"), "2.0.0-b1")

    def test_final_drops_the_beta(self):
        self.assertEqual(v.next_version("1.0.0-b3", final=True), "1.0.0")

    def test_the_impossible_steps_say_why(self):
        for kwargs, current in (({"beta": True}, "1.0.0"), ({"beta": True, "part": "minor"}, "1.0.0-b2"),
                                ({"final": True}, "1.0.0"), ({}, "1.0.0-b1")):
            with self.assertRaises(ValueError):
                v.next_version(current, **kwargs)


class Files(unittest.TestCase):

    def test_read_and_write_touch_only_the_constant(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "Version.mc")
            with open(path, "w", encoding="utf-8", newline="") as f:
                f.write('module Version {\n    //! 1.0.0-b1 in a comment\n    const VERSION = "1.0.0-b1";\n}\n')
            v.write("1.0.0-b2", path)
            self.assertEqual(v.read(path), "1.0.0-b2")
            with open(path, encoding="utf-8") as f:
                self.assertIn("1.0.0-b1 in a comment", f.read())

    def test_the_readme_line_is_read_and_replaced(self):
        readme = "# PointTally\n\nCurrent release: `1.0.0-b1`\n\nMore.\n"
        self.assertEqual(v.readme_version(readme), "1.0.0-b1")
        self.assertEqual(v.readme_version(v.set_readme(readme, "1.0.0-b2")), "1.0.0-b2")
        self.assertIsNone(v.readme_version("# PointTally\n"))

    def test_replacing_the_readme_line_changes_nothing_else(self):
        for eol in ("\n", "\r\n"):
            for line in ("Current release: `1.0.0-b1`", "Current release: `1.0.0-b1` \t"):
                with self.subTest(eol=eol, line=line):
                    readme = eol.join(["[badge]", "", line, "", "![hero]", ""])
                    self.assertEqual(v.set_readme(readme, "1.0.0-b2"),
                                     readme.replace("1.0.0-b1", "1.0.0-b2"))

    def test_replacing_the_readme_line_puts_back_its_backticks(self):
        for line in ("Current release: 1.0.0-b1", "Current release: `1.0.0-b1"):
            with self.subTest(line=line):
                self.assertEqual(v.set_readme(f"# PointTally\n\n{line}\n", "1.0.0-b2"),
                                 "# PointTally\n\nCurrent release: `1.0.0-b2`\n")

    def test_the_readme_line_can_end_the_file(self):
        for eol in ("", "\r"):
            with self.subTest(eol=eol):
                readme = "# PointTally\n\nCurrent release: `1.0.0-b1`" + eol
                self.assertEqual(v.set_readme(readme, "1.0.0-b2"),
                                 "# PointTally\n\nCurrent release: `1.0.0-b2`" + eol)

    def test_set_refuses_a_readme_without_the_line(self):
        with tempfile.TemporaryDirectory() as tmp:
            with open(os.path.join(tmp, "README.md"), "w", encoding="utf-8") as f:
                f.write("# PointTally\n")
            with mock.patch.object(v, "REPO_ROOT", tmp), mock.patch.object(v, "write") as write, \
                    contextlib.redirect_stderr(io.StringIO()):
                self.assertEqual(v.main(["set", "1.0.0-b2"]), 1)
            write.assert_not_called()


if __name__ == "__main__":
    unittest.main()
