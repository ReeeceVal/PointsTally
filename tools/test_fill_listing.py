"""Tests for the store text filler:  py tools/test_fill_listing.py"""
import os
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "store"))
import fill_listing  # noqa: E402

LISTING = """# Store listing

Prose with {{NOT_IN_A_BOX}} is never written.

## Name

```text
PointTally
```

## Description

```text
Track your {{PROGRAMME}} points.

Independent of {{PROGRAMME}}.
```

## What's new

```text
First store release.
```
"""

PRIVACY = "Published by {{PUBLISHER}}.\n"
BOM = chr(0xFEFF)  # Notepad can save one at the start of vars.env


class Filler(unittest.TestCase):

    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        self.listing = self.write("listing.md", LISTING)
        self.privacy = self.write("privacy.md", PRIVACY)
        self.out = os.path.join(self.dir.name, "out")

    def write(self, name, text, encoding="utf-8"):
        path = os.path.join(self.dir.name, name)
        with open(path, "w", encoding=encoding) as f:
            f.write(text)
        return path

    def run_fill(self, vars_text, encoding="utf-8"):
        vars_path = self.write("vars.env", vars_text, encoding)
        return fill_listing.run(vars_path, self.out, self.listing, self.privacy)

    def read(self, name):
        with open(os.path.join(self.out, name), encoding="utf-8") as f:
            return f.read()

    def test_fills_every_box_and_the_privacy_note(self):
        names = self.run_fill("PROGRAMME=Acme Health\nPUBLISHER=Someone\n")
        self.assertEqual(names, ["name.txt", "description.txt", "whats-new.txt", "privacy.txt"])
        self.assertEqual(self.read("description.txt"),
                         "Track your Acme Health points.\n\nIndependent of Acme Health.\n")
        self.assertEqual(self.read("name.txt"), "PointTally\n")
        self.assertEqual(self.read("privacy.txt"), "Published by Someone.\n")

    def test_skips_comments_blank_lines_quotes_and_a_bom(self):
        self.run_fill(BOM + "# store values\n\nPROGRAMME = \"Acme Health\"\nPUBLISHER='Someone'\n")
        self.assertIn("Acme Health points", self.read("description.txt"))
        self.assertEqual(self.read("privacy.txt"), "Published by Someone.\n")

    def test_missing_value_writes_nothing_and_names_every_key(self):
        with self.assertRaises(fill_listing.FillError) as e:
            self.run_fill("OTHER=x\n")
        self.assertIn("PROGRAMME, PUBLISHER", str(e.exception))
        self.assertFalse(os.path.exists(self.out))

    def test_missing_file_says_which_keys_to_add(self):
        with self.assertRaises(fill_listing.FillError) as e:
            fill_listing.run(os.path.join(self.dir.name, "absent.env"), self.out,
                             self.listing, self.privacy)
        self.assertIn("PROGRAMME=...", str(e.exception))
        self.assertIn("PUBLISHER=...", str(e.exception))
        self.assertNotIn("NOT_IN_A_BOX", str(e.exception))
        self.assertFalse(os.path.exists(self.out))

    def test_error_never_shows_a_value(self):
        with self.assertRaises(fill_listing.FillError) as e:
            self.run_fill("PROGRAMME=Secret Name\n")
        self.assertNotIn("Secret Name", str(e.exception))

    def test_refuses_angle_brackets_the_form_rejects(self):
        with self.assertRaises(fill_listing.FillError):
            self.run_fill("PROGRAMME=<Acme>\nPUBLISHER=Someone\n")
        self.assertFalse(os.path.exists(self.out))

    def test_empty_value_counts_as_missing(self):
        with self.assertRaises(fill_listing.FillError) as e:
            self.run_fill("PROGRAMME=\nPUBLISHER=Someone\n")
        self.assertIn("no value for PROGRAMME", str(e.exception))

    def test_clears_text_files_left_from_last_time(self):
        os.makedirs(self.out)
        with open(os.path.join(self.out, "old-box.txt"), "w") as f:
            f.write("stale")
        self.run_fill("PROGRAMME=Acme\nPUBLISHER=Someone\n")
        self.assertFalse(os.path.exists(os.path.join(self.out, "old-box.txt")))

    def test_bad_line_is_an_error(self):
        with self.assertRaises(fill_listing.FillError):
            self.run_fill("just some words\n")

    def test_real_listing_has_boxes_and_only_known_placeholders(self):
        with open(fill_listing.LISTING, encoding="utf-8") as f:
            pieces = fill_listing.boxes(f.read())
        self.assertEqual([n for n, _ in pieces], ["name.txt", "description.txt", "whats-new.txt"])
        self.assertIn("PROGRAMME", fill_listing.needed_keys(pieces))


if __name__ == "__main__":
    unittest.main()
