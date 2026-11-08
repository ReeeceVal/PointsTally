"""Tests for the screen catalogue's generator and page (screen-catalogue):  py tools/screens/test_catalogue.py"""

import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "catalogue"))
import gen  # noqa: E402
import page  # noqa: E402

FIGURES = """DAYS,one,600,100,200,0,0:0:0;100:200:0;
PAST,one,600,850,950
NOTIFY,one,+100 points|5,000 steps today
"""
EXPECTED = {"goal": 600, "low": 100, "high": 200, "unknown": False, "days": [[0, 0, 0], [100, 200, 0]],
            "past": {"goal": 600, "low": 850, "high": 950}, "notify": [["+100 points", "5,000 steps today"]]}


def copy(**changes):
    return {**EXPECTED, **changes}


class States(unittest.TestCase):
    def setUp(self):
        self.data = gen.load()

    def test_ids_are_unique_and_safe_for_a_file_name(self):
        ids = [state["id"] for state in self.data["states"]]
        self.assertEqual(len(ids), len(set(ids)))
        for state_id in ids:
            self.assertRegex(state_id, r"^[a-z0-9-]+$")

    def test_a_state_expects_a_row_for_each_day_so_far(self):
        for state in self.data["states"]:
            self.assertEqual(len(state["expected"]["days"]), gen.days_into_week(state["clock"]) + 1, state["id"])

    def test_the_week_adds_up_from_its_days(self):
        for state in self.data["states"]:
            days = state["expected"]["days"]
            self.assertEqual(state["expected"]["low"], sum(day[0] for day in days), state["id"])
            self.assertEqual(state["expected"]["high"], sum(day[1] for day in days), state["id"])

    def test_every_screen_has_a_name_on_the_page(self):
        for state in self.data["states"]:
            for screen in gen.screen_list(state):
                self.assertIn(screen, page.SCREEN_NAMES, state["id"])


class Generator(unittest.TestCase):
    def test_saturday_is_day_zero_and_friday_six(self):
        self.assertEqual(gen.days_into_week([2026, 10, 3, 9, 0]), 0)
        self.assertEqual(gen.days_into_week([2026, 10, 9, 15, 0]), 6)

    def test_steps_fill_the_week_so_far_with_zeros_and_keep_last_week(self):
        state = {"clock": [2026, 10, 5, 15, 0], "steps": {"-7": 900, "1": 5000}}
        self.assertEqual(gen.step_table(state), [-7, 900, 0, 0, 1, 5000, 2, 0])

    def test_a_demo_state_has_no_steps_of_its_own(self):
        self.assertEqual(gen.step_table({"clock": [2026, 10, 5, 15, 0], "demo": {"seedAt": []}}), [])

    def test_workouts_are_oldest_first_and_no_heart_rate_has_no_samples(self):
        state = {"workouts": [{"day": 2, "hour": 7, "minutes": 40, "sport": "training", "fresh": True},
                              {"day": 0, "hour": 7, "minutes": 30, "bpm": 140, "sport": "walk"}]}
        self.assertEqual(gen.session_table(state), [[0, 7, 30, 1400, 30, 11, -1, 0], [2, 7, 40, -1, 0, 10, -1, 1]])

    def test_a_past_record_sums_its_days_and_adds_the_pending_points(self):
        state = {"past": {"goal": 600, "lows": [100, 200], "codes": [2, 2], "pending": 50, "manual": 0}}
        self.assertEqual(gen.past_record(state), [600, 300, 350, 0, 0, 100, 200, 2, 2])

    def test_due_alerts_become_bits(self):
        self.assertEqual(gen.due_mask({"due": ["goal", "steps"]}), 9)
        self.assertEqual(gen.due_mask({}), 0)

    def test_summaries_are_read_from_the_app_runs_lines(self):
        self.assertEqual(gen.parse_summaries("other\nSUMMARY,one,[1, -2, 3]\n"), {"one": [1, -2, 3]})

    def test_a_state_without_a_summary_gets_zeros(self):
        text = gen.render({"states": [{"id": "one", "clock": [2026, 10, 3, 9, 0], "expected": {}}]})
        self.assertIn("[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]", text)

    def test_a_summary_replaces_the_zeros(self):
        row = [2, 400, 400, 0, 8800, 100, 100, 0, 0, 5000, 50, 10000, 100]
        text = gen.render({"states": [{"id": "one", "clock": [2026, 10, 3, 9, 0], "expected": {}}]}, {"one": row})
        self.assertIn(str(row), text)

    def test_literals(self):
        self.assertEqual(gen.mc([1, None, "a", [2]]), '[1, null, "a", [2]]')


class Figures(unittest.TestCase):
    def test_a_day_and_week_are_read(self):
        one = page.parse_figures(FIGURES)["one"]
        self.assertEqual((one["goal"], one["low"], one["high"], one["unknown"]), (600, 100, 200, False))
        self.assertEqual(one["days"], [[0, 0, 0], [100, 200, 0]])
        self.assertEqual(one["past"], {"goal": 600, "low": 850, "high": 950})

    def test_a_comma_in_a_notification_stays_in_it(self):
        self.assertEqual(page.parse_figures(FIGURES)["one"]["notify"], [["+100 points", "5,000 steps today"]])


class Differences(unittest.TestCase):
    def setUp(self):
        self.real = page.parse_figures(FIGURES)["one"]

    def test_the_same_numbers_differ_in_nothing(self):
        self.assertEqual(page.differences(EXPECTED, self.real), [])

    def test_a_wrong_week_is_reported(self):
        self.assertEqual(page.differences(copy(low=150), self.real), [("week, firm", 150, 100)])

    def test_a_wrong_day_names_the_day(self):
        found = page.differences(copy(days=[[0, 0, 0], [100, 100, 0]]), self.real)
        self.assertEqual(found, [("Sun [low, high, unknown]", [100, 100, 0], [100, 200, 0])])

    def test_a_missing_day_is_reported(self):
        self.assertEqual(page.differences(copy(days=[[0, 0, 0]]), self.real)[0][1:], (None, [100, 200, 0]))

    def test_a_wrong_notification_is_reported(self):
        self.assertEqual(page.differences(copy(notify=[]), self.real)[0][0], "notification")

    def test_last_week_is_only_compared_when_expected(self):
        expected = copy()
        del expected["past"]
        self.assertEqual(page.differences(expected, self.real), [])

    def test_a_state_with_no_figures_is_a_difference(self):
        self.assertEqual(len(page.differences(EXPECTED, None)), 1)


class Toasts(unittest.TestCase):
    def test_a_choice_gives_each_literal(self):
        self.assertEqual(page.toast_texts('cleared ? "Cleared" : "Couldn\'t save"'), ["Cleared", "Couldn't save"])

    def test_a_plain_message(self):
        self.assertEqual(page.toast_texts('"Couldn\'t save"'), ["Couldn't save"])

    def test_a_built_up_message_marks_what_the_app_fills_in(self):
        self.assertEqual(page.toast_texts('Manual.LABELS[label] + " " + value.format("%d") + " added"'), ["… added"])
        self.assertTrue(page.toast_texts('name + " added"')[0].startswith("…"))
        self.assertTrue(page.toast_texts('name + " added"')[0].endswith("added"))

    def test_the_app_has_toasts_and_the_helper_itself_isnt_one(self):
        texts = [text for text, _ in page.scan_toasts()]
        self.assertIn("Deleted", texts)
        self.assertFalse(any("text" == t for t in texts))


class Page(unittest.TestCase):
    def build(self, figures):
        return self.render(figures)

    def render(self, figures):
        data = {"notifications": [], "notificationRules": "", "states": [
            {"id": "one", "words": "A <day>", "clock": [2026, 10, 4, 15, 0], "expected": EXPECTED}]}
        folder = tempfile.mkdtemp()
        os.mkdir(os.path.join(folder, "vivoactive5"))
        if figures is not None:
            with open(os.path.join(folder, "vivoactive5", "figures.txt"), "w", encoding="utf-8") as f:
                f.write(figures)
        with open(os.path.join(folder, "vivoactive5", "one-week.png"), "wb") as f:
            f.write(b"x")
        return page.render(folder, data, "test")

    def test_matching_numbers_are_not_marked(self):
        text = self.build(FIGURES)
        self.assertIn("matches", text)
        self.assertNotIn('class="state wrong"', text)

    def test_a_wrong_number_marks_the_state(self):
        text = self.build(FIGURES.replace("600,100,200", "600,150,200"))
        self.assertIn('class="state wrong"', text)
        self.assertIn("week, firm", text)

    def test_a_screen_has_its_id_and_a_missing_one_says_so(self):
        text = self.build(FIGURES)
        self.assertIn("one-week@vivoactive5", text)
        self.assertIn('src="vivoactive5/one-week.png"', text)
        self.assertIn("not captured", text)  # the glance, day list and day have no file here

    def test_a_watch_that_printed_nothing_is_not_a_match(self):
        text = self.render(None)
        self.assertIn('class="state wrong"', text)
        self.assertNotIn("situations match", text)

    def test_words_are_escaped(self):
        self.assertIn("A &lt;day&gt;", self.build(FIGURES))


if __name__ == "__main__":
    unittest.main()
