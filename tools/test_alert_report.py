"""Tests for alert_report.py (weekly-alerts): py tools/test_alert_report.py"""
import contextlib
import io
import os
import tempfile
import unittest

import alert_report as ar

START = 2000000000
LOG = ["OPEN,2000009999,1.0.3+api.3f2a9c1",
       f"{START + 2710},ALERT,workout,{START},2700,0,10,45,5265,119,100",
       f"{START + 2710},ALERT,sent,points,200,28000",
       f"{START + 3100},ALERT,garmin,{START},118,2700,100,119,100",
       f"{START + 9000},ALERT,workout,{START + 7000},1900,0,10,31,3410,112,0",
       f"{START + 9900},ALERT,garmin,{START + 7000},120,1900,100,112,0",
       f"{START + 9950},ALERT,steps,5009,50",
       f"{START + 9960},ALERT,workout,none,0",
       f"{START + 9970},SYNC,wake,ok,200,1,5,27608",
       f"{START + 9980},SYNC,app,ok,200,6,5,721440"]


class AlertReport(unittest.TestCase):
    def run_on(self, tmp, lines):
        os.makedirs(os.path.join(tmp, "logs"), exist_ok=True)
        with open(os.path.join(tmp, "logs", "TALLYSTORE_GCN75625.TXT"), "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(ar.main(["--data", tmp]), 0)
        return out.getvalue()

    def test_estimates_are_set_beside_garmins_figures(self):
        with tempfile.TemporaryDirectory() as tmp:
            text = self.run_on(tmp, LOG)
        self.assertIn("matched Garmin's points: 1 of 2", text)
        self.assertEqual(text.count("DIFFERENT"), 1)
        self.assertIn("6 min", text)
        self.assertIn("5.5 bpm on average, 1.0 to 10.0", text)
        self.assertIn("5,009 steps, the 50-point tier", text)
        self.assertIn("history didn't have: 1", text)
        self.assertIn("least at an alert: 27.3 KB", text)
        self.assertIn("least after asking Garmin: 27.0 KB", text)

    def test_the_ledger_outlives_the_watchs_log_without_doubling(self):
        with tempfile.TemporaryDirectory() as tmp:
            first = self.run_on(tmp, LOG)
            self.assertEqual(first, self.run_on(tmp, LOG))
            self.assertIn("1 of 2", self.run_on(tmp, ["OPEN,2000099999,1.0.3+api.3f2a9c1"]))

    def test_a_log_without_alerts_says_what_to_do(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.assertIn("Open Weekly Points", self.run_on(tmp, [""]))


if __name__ == "__main__":
    unittest.main()
