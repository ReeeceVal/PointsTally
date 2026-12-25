"""Tests for tools/watches/check.py (#022): python3 tools/watches/test_check.py"""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check  # noqa: E402


class TextTest(unittest.TestCase):
    def problems(self, screen, texts, shape="round"):
        return check.text_problems(screen, texts, 260, 260, shape)

    def test_text_in_the_middle_is_fine(self):
        self.assertEqual(self.problems("week", [(80, 120, 100, 20, "450")]), [])

    def test_text_past_the_round_edge_or_the_ring_is_cut_off(self):
        corner = (60, 15, 140, 20, "This week")
        self.assertEqual(self.problems("night", [(85, 15, 90, 20, "Wed")]), [])
        self.assertEqual(self.problems("week", [(85, 0, 90, 20, "Wed")]), ['week: "Wed" is cut off'])
        self.assertEqual(self.problems("night", [corner]), ['night: "This week" is cut off'])
        self.assertEqual(self.problems("night", [corner], "rectangle"), [])

    def test_a_rectangle_has_no_ring(self):
        self.assertEqual(self.problems("week", [(20, 10, 100, 20, "Yes")], "rectangle"), [])
        self.assertEqual(self.problems("week", [(200, 10, 100, 20, "No")], "rectangle"), ['week: "No" is cut off'])

    def test_overlaps_count_letters_not_their_empty_box(self):
        above, touching, over = (90, 100, 50, 20, "a"), (90, 113, 50, 20, "b"), (100, 106, 50, 20, "c")
        self.assertEqual(self.problems("night", [above, touching]), [])
        self.assertEqual(self.problems("night", [above, over]), ['night: "a" runs into "c"'])

    def test_the_same_text_drawn_twice_counts_once(self):
        self.assertEqual(self.problems("night", [(90, 100, 50, 20, "a")] * 2), [])


class ChoiceTest(unittest.TestCase):
    def test_every_kind_of_screen_is_a_listed_watch(self):
        self.assertEqual(check.chosen("types", "1/1"), check.TYPES)

    def test_shards_share_the_list_out(self):
        parts = [check.chosen("all", f"{n}/6") for n in range(1, 7)]
        self.assertEqual(sorted(sum(parts, [])), sorted(check.listed()))

    def test_an_unlisted_watch_is_refused(self):
        with self.assertRaises(SystemExit):
            check.chosen("fenix5", "1/1")


if __name__ == "__main__":
    unittest.main()
