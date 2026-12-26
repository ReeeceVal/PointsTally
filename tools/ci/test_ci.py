"""Tests for conventions.py, repo_checks.py, changes.py and ci_test.py:  py tools/ci/test_ci.py"""
import contextlib
import io
import json
import os
import re
import shutil
import sys
import tempfile
import time
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import changes as ch  # noqa: E402
import ci_test as ct  # noqa: E402
import compile_check as cc  # noqa: E402
import simrun as sr  # noqa: E402
import conventions as c  # noqa: E402
import repo_checks as r  # noqa: E402
import hero  # noqa: E402  (tools/screens, on the path through repo_checks)
import png  # noqa: E402
import compare as cmp  # noqa: E402  (tools/screens, like hero)
import capture as cap  # noqa: E402
import watch_checks as wc  # noqa: E402
import screen_sets as ss  # noqa: E402
import approve  # noqa: E402  (tools/screens)
import store_export as se  # noqa: E402
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "store"))
import build_api_beta as api_beta  # noqa: E402
import build_store as bs  # noqa: E402


class HeaderTest(unittest.TestCase):
    def ok(self, header):
        self.assertEqual(c.check_header(header), [], header)

    def bad(self, header, fragment):
        problems = c.check_header(header)
        self.assertTrue(any(fragment in p for p in problems), f"{header}: {problems}")

    def test_valid_headers(self):
        self.ok("feat(display): show the time to the next tier")
        self.ok("fix: drop sessions shorter than a minute")
        self.ok("refactor(classifier)!: rename Schema.tiers to bands")
        self.ok("docs(watch-check): explain the ORPHAN status")
        self.ok("feat(log): add FIT start time to SESSION lines")  # acronym first is fine
        self.ok("chore: tidy tools (#12)")  # squash merge suffix

    def test_shape(self):
        self.bad("Add README", "isn't")
        self.bad("feat:no space", "isn't")
        self.bad("feat(): empty scope", "isn't")

    def test_type_and_scope(self):
        self.bad("feature: add x", 'unknown type "feature"')
        self.bad("fix(ui): add x", 'unknown scope "ui"')

    def test_subject(self):
        self.bad("fix: Commit on reset", "lower case")
        self.bad("fix: added fallback commit", "imperative")
        self.bad("fix: commit on reset.", "full stop")
        self.bad("docs: " + "x" * 80, "characters")

    def test_brand_names(self):
        self.bad(f"docs: explain {r.BRAND_WORDS[1].lower()} points", "brand")
        self.assertIn("brand", c.check_message(f"fix: a\n\nMatches the {r.BRAND_WORDS[0]} app.")[0])

    def test_pr_number_doesnt_count_towards_length(self):
        self.ok("docs: " + "x" * 66 + " (#123)")

    def test_pr_title_counts_a_trailing_roadmap_number(self):
        # PR #19: 74 characters with "(#038)". The PR check passed it, and main then failed.
        title = "feat(glance): show points in 50-point blocks and label days by rule (#038)"
        self.assertEqual(c.main(["pr-title", title]), 1)
        self.assertEqual(c.check_message(title + " (#19)", merged=True)[0],
                         "the header is 74 characters; keep it to 72")
        self.assertEqual(c.main(["pr-title", "feat(glance): label days by rule (#038)"]), 0)

    def test_commit_header_counts_a_trailing_roadmap_number(self):
        # 13 Oct: the commit-msg hook passed this 74-character subject, the PR title check didn't.
        subject = "ci: compile Monkey C before pushing and approve screens in one step (#045)"
        self.assertEqual(c.check_message(subject), ["the header is 74 characters; keep it to 72"])
        self.assertEqual(c.check_message(subject + " (#43)", merged=True), [
            "the header is 74 characters; keep it to 72"])
        self.assertEqual(c.check_message("docs: " + "x" * 66 + " (#43)", merged=True), [])

    def test_a_trailing_roadmap_name_counts(self):
        # Named items (#053) end a subject with "[name]", which counts like "(#038)" does.
        self.assertEqual(c.check_message("docs: " + "x" * 49 + " [install-cutoff]"), [])
        self.assertEqual(c.check_message("docs: " + "x" * 50 + " [install-cutoff]"),
                         ["the header is 73 characters; keep it to 72"])
        self.assertEqual(c.main(["pr-title", "feat(glance): add the install-week cutoff [install-cutoff]"]), 0)


class MessageTest(unittest.TestCase):
    def test_body_and_comments(self):
        msg = "fix(field): commit on reset\n\nBody line.\n# a comment Git strips\n"
        self.assertEqual(c.check_message(msg), [])

    def test_needs_blank_line(self):
        self.assertIn("blank line", c.check_message("fix: a\nbody")[0])

    def test_long_body_line_but_urls_are_fine(self):
        self.assertTrue(c.check_message("fix: a\n\n" + "y" * 101))
        self.assertEqual(c.check_message("fix: a\n\nhttps://example.com/" + "y" * 100), [])

    def test_merged_skips_the_body_layout_but_not_brand_names(self):
        # Squash merges #26, #28 and #29 turned main red with nothing left to fix (ROADMAP #045).
        msg = "docs: a (#26)\n" + "y" * 396
        self.assertTrue(c.check_message(msg))
        self.assertEqual(c.check_message(msg, merged=True), [])
        self.assertIn("header", c.check_message("docs: " + "y" * 70 + " (#26)", merged=True)[0])
        self.assertIn("brand", c.check_message(f"fix: a\n\n{r.BRAND_WORDS[0]}", merged=True)[0])

    def test_git_generated_messages_pass(self):
        for msg in ["Merge branch 'main' into feat/x", 'Revert "fix: a"', "fixup! fix: a"]:
            self.assertEqual(c.check_message(msg), [], msg)

    def test_empty(self):
        self.assertEqual(c.check_message("# only comments\n"), ["the commit message is empty"])


class BranchTest(unittest.TestCase):
    def test_valid(self):
        for name in ["main", "feat/on-watch-settings", "fix/reset-race", "refs/heads/ci/pr-checks",
                     "dependabot/github_actions/actions/checkout-7.1.0", "br/project-thread-uzv8km", "release/v1.0.0",
                     "release/v1.0.0-b2"]:
            self.assertEqual(c.check_branch(name), [], name)

    def test_invalid(self):
        for name in ["feature/x", "feat/Upper", "feat/under_score", "feat/", "patch-1", "feat/a--b"]:
            self.assertTrue(c.check_branch(name), name)

    def test_worktree_branches_suggest_the_remote_name(self):
        self.assertEqual(c.remote_branch_for("worktree-ci+pr-checks"), "ci/pr-checks")
        self.assertEqual(c.remote_branch_for("worktree-feat-on-watch-settings"), "feat/on-watch-settings")
        self.assertEqual(c.remote_branch_for("worktree-readme"), "worktree-readme")
        self.assertIn('"ci/pr-checks"', c.check_branch("worktree-ci+pr-checks")[0])


class RepoChecksTest(unittest.TestCase):
    def test_config_tiers(self):
        text = "new Tier(60, 30, 100),\n new Tier(70,15,100)"
        self.assertEqual(r.config_tiers(text), {(60, 30, 100), (70, 15, 100)})

    def test_brand_words_anywhere(self):
        word = r.BRAND_WORDS[0]
        texts = {"AGENTS.md": word, "source/A.mc": f"// {word.lower()} points", "README.md": "discoverable"}
        problems = r.check_brand(list(texts), texts)
        self.assertEqual([p.split(":")[0] for p in problems], ["AGENTS.md", "source/A.mc"])

    def test_private_files(self):
        files = ["bin/PointTally.prg", "watch_data/x.txt", "GARMIN/A.FIT", "keys/dev.der", "POINTTALLY.TXT",
                 "source/A.mc", "tools/fit_session.py"]
        flagged = {p.split(":")[0] for p in r.check_private(files)}
        self.assertEqual(flagged, set(files[:5]))

    def test_secrets(self):
        texts = {"a.txt": "token = ghp_" + "a" * 36, "b.txt": "-----BEGIN RSA " + "PRIVATE KEY-----", "c.txt": "ok"}
        self.assertEqual(len(r.check_secrets(list(texts), texts)), 2)

    def test_demo_patch(self):
        field, glance = r.DEMO_MARKERS
        texts = {"apps/field/source/F.mc": f"x; // {field}", "apps/glance/source/G.mc": f"x; // {glance}",
                 "tools/sim.ps1": field + glance}
        self.assertEqual(len(r.check_demo(list(texts), texts)), 2)

    def test_every_process_code_keeps_its_type_checks(self):
        bad = ("class A {\n    (:typecheck([disableBackgroundCheck, disableGlanceCheck]))\n"
               "    //! Starts.\n    public function onStart(state as Dictionary?) as Void {\n")
        fine = ("class A {\n    //! Not (:typecheck) here.\n    public function onStart(state) as Void {\n"
                "    (:typecheck(disableGlanceCheck))\n    public function getInitialView() {\n")
        texts = {"apps/glance/source/A.mc": bad, "apps/widget/source/B.mc": fine, "tools/x.mc": bad}
        self.assertEqual(r.check_every_process(list(texts), texts),
                         ["apps/glance/source/A.mc:2: onStart runs in the glance and background too, "
                          "so keep their type checks on"])

    def test_readme_images(self):
        texts = {"README.md": '![hero](docs/hero.png) <img src="a/b.png" width="9"> '
                              '![CI](https://x/badge.svg) <img src="gone.png">'}
        files = ["README.md", "docs/hero.png", "a/b.png"]
        self.assertEqual(r.check_readme_images(files, texts),
                         ["README.md: shows gone.png, which isn't a tracked file"])

    def test_readme_watches(self):
        text = ("## Supported watches\n\n| Watch | PointTally app | Workout data field | Model ID |\n"
                "|---|---|---|---|\n| A | ✓ | ✓ | `vivoactive5` |\n| B | ✓ |  | `fr255` |\n\n## Install\n"
                "| Not | ✓ | ✓ | `ignored` |\n")
        self.assertEqual(r.readme_watches(text), {"apps/glance/manifest.xml": {"vivoactive5", "fr255"},
                                                  "apps/widget/manifest.xml": set(),
                                                  "apps/field/manifest.xml": {"vivoactive5"}})
        problems = r.check_readme_watches({"README.md": text})
        self.assertIn("README.md: Supported watches lists fr255, which apps/glance/manifest.xml doesn't build", problems)
        self.assertIn("README.md: Supported watches is missing fenix7x, which apps/glance/manifest.xml builds", problems)
        self.assertIn("README.md: Supported watches is missing vivoactive4, which apps/widget/manifest.xml builds", problems)
        self.assertEqual(r.check_readme_watches({"README.md": open(os.path.join(r.ROOT, "README.md"), encoding="utf-8").read()}), [])
        self.assertEqual(r.check_readme_watches({"README.md": "# x"}), ["README.md: no Supported watches table"])

    def test_specs(self):
        files = ["docs/features/052-va4-widget.md", "docs/features/install-cutoff.md",
                 "docs/features/pace-line.md", "docs/features/Notes.md", "docs/features/000-TEMPLATE.md",
                 "docs/features/README.md", "docs/features/images/x.md"]
        texts = {"docs/features/052-va4-widget.md": "# 052\n",
                 "docs/features/install-cutoff.md": "**Status:** draft\n**Issue:** #91\n",
                 "docs/features/pace-line.md": "**Status:** draft\n"}
        self.assertEqual(r.check_specs(files, texts), [
            "docs/features/pace-line.md: add an '**Issue:** #<n>' line for its issue on the board "
            "(py tools/roadmap.py show pace-line)",
            "docs/features/Notes.md: name a spec <id>.md after its roadmap ID",
        ])

    def test_the_roadmap_file_is_frozen(self):
        history = {r.ROADMAP_HISTORY: "# Roadmap history\n"}
        with mock.patch.object(r, "ROADMAP_HISTORY_SHA256", r.history_sha256("# Roadmap history\r\n")):
            self.assertEqual(r.check_roadmap_history([r.ROADMAP_HISTORY], history), [])
            self.assertEqual(len(r.check_roadmap_history([r.ROADMAP_HISTORY], {r.ROADMAP_HISTORY: "edited"})), 1)
            self.assertIn("on the board now", r.check_roadmap_history([r.ROADMAP_HISTORY, r.OLD_ROADMAP], history)[0])

    def test_the_real_specs_and_history_pass(self):
        files = r.tracked_files()
        texts = {p: r.read_text(p) for p in files if p.startswith("docs/")}
        self.assertEqual(r.check_specs(files, texts) + r.check_roadmap_history(files, texts), [])


class ChangesTest(unittest.TestCase):
    def test_docs_only(self):
        self.assertTrue(ch.is_docs_only(["docs/ROADMAP.md", "docs/features/029-x.md", "AGENTS.md"]))
        self.assertTrue(ch.is_docs_only(["docs/img/flow.png", "apps/glance/README.md"]))
        self.assertTrue(ch.is_docs_only(["docs\\DECISIONS.md"]))

    def test_anything_else_runs_everything(self):
        self.assertFalse(ch.is_docs_only(["docs/ROADMAP.md", "shared/source/PointsConfig.mc"]))
        self.assertFalse(ch.is_docs_only(["reference/2026.csv"]))
        self.assertFalse(ch.is_docs_only(["tools/sim.ps1"]))
        self.assertFalse(ch.is_docs_only([".github/workflows/ci.yml"]))
        self.assertFalse(ch.is_docs_only(["documentation.txt"]))

    def test_no_paths_runs_everything(self):
        self.assertFalse(ch.is_docs_only([]))
        self.assertFalse(ch.is_docs_only([""]))

    def test_affected_one_app(self):
        self.assertEqual(ch.affected_apps(["apps/field/source/FieldDisplay.mc"]), ["field"])
        self.assertEqual(ch.affected_apps(["tools/screens/approved/goal-week.png"]), ["glance"])
        self.assertEqual(ch.affected_apps(["apps/widget/source/WidgetView.mc"]), ["widget"])
        self.assertEqual(ch.affected_apps(["apps/api/source/ApiFetch.mc"]), ["api"])
        self.assertEqual(ch.affected_apps(["apps\\field\\manifest.xml"]), ["field"])

    def test_the_widget_follows_the_glance_apps_source(self):
        pair = ["glance", "widget", "api"]
        self.assertEqual(ch.affected_apps(["apps/glance/source/WeekView.mc", "docs/ROADMAP.md"]), pair)
        self.assertEqual(ch.affected_apps(["tools/glance_demo/GlanceDemo.mc"]), pair)
        self.assertEqual(ch.affected_apps(["tools/gen_shared.py"]), pair + ["weekly", "weekly-widget"])

    def test_weekly_follows_only_what_it_takes_from_the_glance_app(self):
        self.assertEqual(ch.affected_apps(["apps/weekly/source/Sync.mc"]), ["weekly", "weekly-widget"])
        self.assertEqual(ch.affected_apps(["apps/weekly-widget/front/FrontView.mc"]), ["weekly-widget"])
        self.assertEqual(ch.affected_apps(["apps/glance/source/Marks.mc"]), ["glance", "widget", "api", "weekly", "weekly-widget"])

    def test_affected_every_app(self):
        every = ["field", "glance", "widget", "api", "weekly", "weekly-widget"]
        self.assertEqual(ch.affected_apps(["apps/field/a.mc", "apps/glance/b.mc", "apps/weekly/c.mc"]), every)
        self.assertEqual(ch.affected_apps(["shared/source/Classifier.mc"]), every)
        self.assertEqual(ch.affected_apps(["shared/test/ClassifierTest.mc"]), every)
        self.assertEqual(ch.affected_apps(["shared/source/Version.mc"]), every)
        self.assertEqual(ch.affected_apps(["tools/ci/monkeyc.sh"]), every)
        self.assertEqual(ch.affected_apps(["tools/ci/simrun.py"]), every)
        self.assertEqual(ch.affected_apps([".github/workflows/ci.yml"]), every)

    def test_paths_no_app_builds_run_no_app(self):
        for path in ("tools/quality_report.py", "tools/test_quality_report.py", "tools/sim.ps1",
                     "tools/kit/Kit.psm1", "tools/store/assets/banner.png", "tools/store/assets.py",
                     "tools/ci/test_ci.py", "tools/ci/changes.py", "tools/ci/repo_checks.py",
                     "tools/ci/watch_checks.py", "reference/2027.csv", "Check-Watch.cmd",
                     "something/new.txt"):
            self.assertEqual(ch.affected_apps([path]), [], path)
        self.assertEqual(ch.affected_apps([".github/workflows/ci.yml"], workflow_reaches_apps=False), [])

    def test_the_store_export_runs_only_the_glance(self):
        self.assertEqual(ch.affected_apps(["tools/ci/store_export.py"]), ["glance"])

    def test_every_jungle_builds_only_from_its_apps_inputs(self):
        # A new folder in a monkey.jungle must join APP_INPUTS, or its changes wouldn't run CI.
        self.assertEqual(ch.uncovered_jungle_paths(), [])
        for jungles in ch.JUNGLES.values():
            for jungle in jungles:
                self.assertTrue(ch.jungle_paths(jungle), jungle)

    def test_jungle_paths_fill_in_variables(self):
        self.assertIn("tools/glance_demo", ch.jungle_paths("tools/screens/screens.jungle"))
        self.assertIn("apps/glance/source", ch.jungle_paths("apps/widget/monkey.jungle"))
        self.assertIn("apps/field/manifest.xml", ch.jungle_paths("apps/field/monkey.jungle"))

    def test_simulator_job_reads_the_image_and_the_job(self):
        text = ("env:\n  TESTER_IMAGE: img@1\njobs:\n  repo:\n    runs-on: x\n"
                "  simulator:\n    name: Build\n    steps: []\n  watches:\n    runs-on: y\n")
        self.assertEqual(ch.simulator_job(text),
                         ["  TESTER_IMAGE: img@1", "  simulator:", "    name: Build", "    steps: []"])
        other = text.replace("runs-on: x", "runs-on: z").replace("runs-on: y", "runs-on: w")
        self.assertEqual(ch.simulator_job(text), ch.simulator_job(other))
        self.assertNotEqual(ch.simulator_job(text), ch.simulator_job(text.replace("img@1", "img@2")))

    def test_powershell_runs_only_for_powershell(self):
        for paths in (["tools/sim.ps1"], ["tools/kit/Kit.psm1"], ["tools/ci/PSScriptAnalyzerSettings.psd1"],
                      ["tools/kit/models.json"], [".github/workflows/ci.yml"]):
            self.assertTrue(ch.powershell_needed(paths), paths)
        for paths in (["apps/glance/source/Week.mc"], ["tools/quality_report.py"], ["Check-Watch.cmd"], []):
            self.assertFalse(ch.powershell_needed(paths), paths)

    def test_store_inputs(self):
        for path in ("apps/glance/manifest.xml", "apps/glance/monkey.jungle", "apps/glance/icons/54/x.png",
                     "apps/glance/resources/drawables/launcher_icon.png", "tools/ci/store_export.py",
                     "apps/glance/palette/mip/Colours.mc", "apps/glance/layout/fr165/Layout.mc",
                     "apps/glance/channel/dev/54/launcher_icon.png", "apps/glance/channel/beta/40/launcher_icon.png"):
            self.assertTrue(ch.store_inputs_changed([path]), path)
        self.assertFalse(ch.store_inputs_changed(["apps/glance/source/Week.mc",
                                                  "apps/glance/resources/strings/strings.xml"]))

    def test_affected_docs_only_runs_neither(self):
        self.assertEqual(ch.affected_apps(["docs/ROADMAP.md", "apps/glance/README.md"]), [])

    def test_affected_no_paths_runs_every_app(self):
        self.assertEqual(ch.affected_apps([]), ["field", "glance", "widget", "api", "weekly", "weekly-widget"])
        self.assertEqual(ch.affected_apps([""]), ["field", "glance", "widget", "api", "weekly", "weekly-widget"])

    def test_affected_command_prints_json(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(ch.main(["affected", "--paths", "apps/glance/x.mc"]), 0)
        self.assertEqual(out.getvalue().strip(), '["glance","widget","api"]')

    def test_ci_event_ranges(self):
        head = "HEAD"
        pr = {"pull_request": {"base": {"sha": "abc"}, "head": {"sha": "def"}}}
        self.assertEqual(ch.event_range("pull_request", pr), ("abc", "def"))
        self.assertEqual(ch.event_range("push", {"before": head, "after": head}), (head, head))
        self.assertIsNone(ch.event_range("push", {"before": "0" * 40, "after": head}))
        self.assertIsNone(ch.event_range("workflow_dispatch", {}))

    def test_ci_runs_everything_without_a_range(self):
        self.assertEqual(ch.ci_outputs("workflow_dispatch", {}),
                         ["docs-only=false", 'apps=["field","glance","widget","api","weekly","weekly-widget"]', "powershell=true",
                          "store=true", "tested="])
        self.assertEqual(ch.ci_outputs("workflow_dispatch", {}, "glance")[-1], "run=true")

    def _outputs(self, event_name, paths, tested=None, workflow_changed=True):
        event = ({"pull_request": {"base": {"sha": "a"}, "head": {"sha": "b"}}} if event_name == "pull_request"
                 else {"before": "a", "after": "b"})
        with mock.patch.object(ch, "event_range", return_value=("a", "b")), \
                mock.patch.object(ch, "changed_paths", return_value=paths), \
                mock.patch.object(ch, "simulator_job_changed", return_value=workflow_changed), \
                mock.patch.object(ch, "tested_as_pr", return_value=tested) as asked:
            lines = ch.ci_outputs(event_name, event, "glance")
        return dict(line.split("=", 1) for line in lines), asked

    def test_ci_a_glance_change(self):
        out, _ = self._outputs("pull_request", ["apps/glance/source/Week.mc"])
        self.assertEqual((out["apps"], out["powershell"], out["store"], out["run"]),
                         ('["glance","widget","api"]', "false", "false", "true"))

    def test_ci_a_tool_change_runs_no_app(self):
        out, _ = self._outputs("pull_request", ["tools/quality_report.py", "tools/kit/Kit.psm1"])
        self.assertEqual((out["apps"], out["powershell"], out["run"]), ("[]", "true", "false"))

    def test_ci_the_store_export_runs_for_a_release_or_packaging(self):
        out, _ = self._outputs("pull_request", ["shared/source/Version.mc"])
        self.assertEqual(out["store"], "true")
        out, _ = self._outputs("pull_request", ["apps/glance/manifest.xml"])
        self.assertEqual(out["store"], "true")

    def test_ci_a_release_runs_every_app_whatever_it_changed(self):
        every = '["field","glance","widget","api","weekly","weekly-widget"]'
        out, _ = self._outputs("pull_request", ["shared/source/Version.mc", "tools/version.py"])
        self.assertEqual((out["apps"], out["store"]), (every, "true"))
        # The sweep itself, not shared/'s inputs: a release that only touched a tool still runs all.
        with mock.patch.object(ch, "watch_checks_needed", return_value=True):
            out, _ = self._outputs("pull_request", ["tools/quality_report.py"])
        self.assertEqual((out["apps"], out["store"], out["run"]), (every, "true", "true"))
        lines = ch.ci_outputs("workflow_dispatch", {"inputs": {"watches": "true"}}, "field")
        self.assertIn(f"apps={every}", lines)
        self.assertEqual(lines[-1], "run=true")

    def test_ci_a_many_watches_run_does_only_the_weekly_app(self):
        lines = ch.ci_outputs("workflow_dispatch", {"inputs": {"weekly-watches": "types", "watches": "false"}}, "glance")
        older = ch.ci_outputs("workflow_dispatch", {"inputs": {"weekly-watches": "older:types"}})
        self.assertIn('apps=["weekly-widget"]', older)
        self.assertEqual(lines, ["docs-only=false", 'apps=["weekly"]', "powershell=false", "store=false", "tested=", "run=false"])

    def test_ci_a_workflow_change_outside_the_simulator_job_runs_no_app(self):
        out, _ = self._outputs("pull_request", [".github/workflows/ci.yml"], workflow_changed=False)
        self.assertEqual((out["apps"], out["powershell"]), ("[]", "true"))
        out, _ = self._outputs("pull_request", [".github/workflows/ci.yml"], workflow_changed=True)
        self.assertEqual(out["apps"], '["field","glance","widget","api","weekly","weekly-widget"]')

    def test_ci_a_tested_merge_runs_nothing_again(self):
        out, _ = self._outputs("push", ["apps/glance/source/Week.mc", "tools/sim.ps1"], tested=215)
        self.assertEqual((out["apps"], out["powershell"], out["store"], out["tested"], out["run"]),
                         ("[]", "false", "false", "215", "false"))
        out, _ = self._outputs("push", ["apps/glance/source/Week.mc"], tested=None)
        self.assertEqual((out["apps"], out["tested"]), ('["glance","widget","api"]', ""))

    def test_ci_a_pr_never_asks_whether_it_was_tested(self):
        _, asked = self._outputs("pull_request", ["apps/glance/source/Week.mc"])
        asked.assert_not_called()

    def test_tested_as_pr(self):
        tree = ch._git("rev-parse", "HEAD^{tree}").strip()
        sha = ch._git("rev-parse", "HEAD").strip()
        pulls = [{"number": 7, "merge_commit_sha": sha, "head": {"sha": "h"}}]
        passed = {"check_runs": [{"conclusion": "success"}]}

        def api(answers):
            return lambda path: next(value for prefix, value in answers if path.startswith(prefix))
        with mock.patch.dict(os.environ, {"GITHUB_TOKEN": "t", "GITHUB_REPOSITORY": "o/r"}):
            cases = (
                ([("commits/" + sha, pulls), ("git/commits/h", {"tree": {"sha": tree}}),
                  ("commits/h/check-runs", passed)], 7),
                ([("commits/" + sha, pulls), ("git/commits/h", {"tree": {"sha": "other"}})], None),
                ([("commits/" + sha, pulls), ("git/commits/h", {"tree": {"sha": tree}}),
                  ("commits/h/check-runs", {"check_runs": [{"conclusion": "failure"}]})], None),
                ([("commits/" + sha, [dict(pulls[0], merge_commit_sha="x")])], None),
            )
            for answers, expected in cases:
                with mock.patch.object(ch, "_api", side_effect=api(answers)):
                    self.assertEqual(ch.tested_as_pr(sha), expected, answers)
            with mock.patch.object(ch, "_api", side_effect=OSError("offline")):
                self.assertIsNone(ch.tested_as_pr(sha))
        with mock.patch.dict(os.environ, {"GITHUB_TOKEN": ""}):
            self.assertIsNone(ch.tested_as_pr(sha))

    def test_watch_checks_run_for_a_release_or_on_request(self):
        pr = {"pull_request": {"base": {"sha": "abc"}, "head": {"sha": "def"}}}
        with mock.patch.object(ch, "changed_paths", return_value=["README.md", "shared/source/Version.mc"]):
            self.assertTrue(ch.watch_checks_needed("pull_request", pr))
        with mock.patch.object(ch, "changed_paths", return_value=["apps/glance/source/Week.mc"]):
            self.assertFalse(ch.watch_checks_needed("pull_request", pr))
        self.assertFalse(ch.watch_checks_needed("push", {"before": "abc", "after": "def"}))
        self.assertFalse(ch.watch_checks_needed("workflow_dispatch", {}))
        self.assertFalse(ch.watch_checks_needed("workflow_dispatch", {"inputs": {"watches": "false"}}))
        self.assertTrue(ch.watch_checks_needed("workflow_dispatch", {"inputs": {"watches": "true"}}))


class CompileCheckTest(unittest.TestCase):
    def test_only_build_inputs_compile(self):
        for paths in (["docs/ROADMAP.md"], ["tools/quality_report.py"], ["tools/screens/compare.py"],
                      ["tools/screens/approved/goal-week.png"], ["tools/sim.ps1"], []):
            self.assertEqual(cc.builds_needed(paths), [], paths)

    def test_each_app_builds_only_for_its_own_paths(self):
        self.assertEqual(cc.builds_needed(["apps/field/source/FieldDisplay.mc"]), ["field"])
        self.assertEqual(cc.builds_needed(["apps/glance/test/DayListTest.mc"]), ["glance", "widget", "api"])
        self.assertEqual(cc.builds_needed(["tools/screens/ScreenTour.mc"]), ["glance"])
        self.assertEqual(cc.builds_needed(["tools/glance_demo/GlanceDemo.mc"]), ["glance", "widget", "api"])
        self.assertEqual(cc.builds_needed(["apps/widget/source/WidgetView.mc"]), ["widget"])
        self.assertEqual(cc.builds_needed(["shared/source/Classifier.mc"]), ["field", "glance", "widget", "api", "weekly", "weekly-widget"])
        self.assertEqual(cc.builds_needed(["apps\\field\\manifest.xml", "docs/a.md"]), ["field"])

    def test_glance_also_gets_the_screens_build(self):
        names = [build[0] for build in cc.build_list(["field", "glance"], "out")][:3]
        self.assertEqual(names, ["field tests", "glance tests", "glance screens"])

    def test_glance_also_gets_the_catalogue_build_on_one_watch(self):
        builds = [build for build in cc.build_list(["glance"], "out") if build[1] == "tools/screens/catalogue.jungle"]
        self.assertEqual([build[4] for build in builds], [cc.DEVICE])
        self.assertEqual(cc.builds_needed(["tools/screens/catalogue/states.json"]), ["glance"])

    def test_glance_builds_every_other_model_in_its_manifest(self):
        builds = cc.build_list(["glance"], "out")
        others = {build[4] for build in builds if build[0].startswith("glance ") and build[4] != cc.DEVICE}
        self.assertEqual(others, set(cc.products("glance")) - {cc.DEVICE})
        self.assertTrue(others)
        screens = {build[4] for build in builds if build[1] == "tools/screens/screens.jungle"}
        self.assertEqual(screens, set(cc.products("glance")))
        self.assertEqual({build[4] for build in cc.build_list(["field"], "out")}, {cc.DEVICE})

    def test_widget_builds_for_its_own_watches(self):
        builds = cc.build_list(["widget"], "out")
        self.assertEqual(builds[0][0], "widget tests")
        self.assertEqual({build[4] for build in builds}, set(cc.products("widget")))
        self.assertNotIn(cc.DEVICE, cc.products("widget"))

    def test_api_builds_for_the_glance_apps_watches(self):
        builds = cc.build_list(["api"], "out")
        self.assertEqual((builds[0][0], builds[0][4]), ("api tests", cc.DEVICE))
        self.assertEqual({build[4] for build in builds}, set(cc.products("api")))
        self.assertEqual(cc.products("api"), cc.products("glance"))

    def test_weekly_widget_builds_a_watch_of_each_kind(self):
        builds = cc.build_list(["weekly-widget"], "out")
        self.assertEqual([build[4] for build in builds], ["vivoactive4", "fr945", "fenix5plus"])
        self.assertLessEqual({build[4] for build in builds}, set(cc.products("weekly-widget")))


class SimrunTest(unittest.TestCase):
    def test_decodes_app_output(self):
        line = "[3][E6B284D17CC5419C80EB12C6145B42E8][0]SCREEN,midweek,week,64632\\n\n"
        self.assertEqual(sr.decode(line), "SCREEN,midweek,week,64632")
        many = "[4][E6B284D17CC5419C80EB12C6145B42E8][0]Ran 2 tests\\n\\nPASSED (passed=2)\\n"
        self.assertEqual(sr.decode(many), "Ran 2 tests\n\nPASSED (passed=2)")

    def test_ignores_the_shells_own_lines(self):
        self.assertIsNone(sr.decode("Connecting to device..."))
        self.assertIsNone(sr.decode("[2][0]appStarted E6B284D17CC5419C80EB12C6145B42E8"))
        self.assertTrue(sr.TERMINATED_RE.search("[2][0]appTerminated E6B284D17CC5419C80EB12C6145B42E8\n"))
        self.assertFalse(sr.TERMINATED_RE.search(
            "[2][0]appTerminated E6B284D17CC5419C80EB12C6145B42E8 backgroundApp"))

    def test_reads_the_app_id(self):
        root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
        self.assertEqual(sr.app_id(os.path.join(root, "apps", "glance", "manifest.xml")),
                         "e6b284d17cc5419c80eb12c6145b42e8")


class ScreensCompareTest(unittest.TestCase):
    """compare.py's memory budget lines (ROADMAP #041, #045)."""

    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.tmp)

    def compare(self, used):
        new, approved = os.path.join(self.tmp, "new"), os.path.join(self.tmp, "approved")
        for folder in (new, approved):
            os.makedirs(folder, exist_ok=True)
            png.write_png(os.path.join(folder, "goal-glance.png"), 2, 2, b"\x10" * 12)
        with open(os.path.join(new, "screens.csv"), "w", encoding="utf-8") as f:
            f.write(f"state,screen,used\ngoal,glance,{used}\n")
        return cmp.compare(new, approved)

    def test_a_glance_near_its_budget_warns_but_passes(self):
        problems, warnings, _ = self.compare(int(47 * 1024))
        self.assertEqual(problems, [])
        self.assertEqual(warnings, ["NEAR BUDGET,glance,47.0 KB of 48 (98%)"])

    def test_well_under_is_quiet_and_over_fails(self):
        self.assertEqual(self.compare(int(40.2 * 1024))[:2], ([], []))  # #020's peak on 4 Nov
        problems, warnings, _ = self.compare(49 * 1024)
        self.assertEqual(warnings, [])
        self.assertTrue(problems[0].startswith("OVER BUDGET,goal-glance"))


class ScreenSetsTest(unittest.TestCase):
    """One screen set per screen type of the launch list (store-screens)."""

    def test_every_listed_watch_is_in_one_set(self):
        listed = sorted(wc.listed_watches() + sorted(wc.COVERED))
        self.assertEqual(sorted(w for s in cmp.SETS.values() for w in s["covers"]), listed)

    def test_each_set_tours_a_watch_it_stands_for_in_a_folder_of_its_name(self):
        # Approve-Screens.cmd takes a folder's name for its watch.
        for device, screen_set in cmp.SETS.items():
            self.assertIn(device, screen_set["covers"])
            self.assertEqual(screen_set["folder"], "" if device == cmp.DEFAULT_DEVICE else device)

    def test_a_sets_lines_carry_its_folder(self):
        tmp = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, tmp)
        new, approved = os.path.join(tmp, "new"), os.path.join(tmp, "approved")
        os.makedirs(new)
        os.makedirs(approved)
        for name in ("goal-glance", "goal-week"):
            png.write_png(os.path.join(new, name + ".png"), 2, 2, b"\x10" * 12)
        png.write_png(os.path.join(approved, "goal-glance.png"), 2, 2, b"\x10" * 12)
        png.write_png(os.path.join(approved, "stale-glance.png"), 2, 2, b"\x10" * 12)
        with open(os.path.join(new, "screens.csv"), "w", encoding="utf-8") as f:
            f.write(f"state,screen,used\ngoal,glance,1000\ngoal,week,{60 * 1024}\n")
        problems, _, summary = cmp.compare(new, approved, "fr165")
        self.assertEqual(problems, ["NEW,fr165/goal-week,no approved image",
                                    "MISSING,fr165/stale-glance,approved but not captured"])
        self.assertEqual(summary, "SCREENS,fr165,2 checked,1 changed,glance peak 1.0 KB of 48,app peak 60.0 KB")

    def test_the_screens_jobs_lines_cover_every_set(self):
        log = "\n".join([
            "Build and unit tests (glance)\tRun\t2026-11-02T18:41:46Z SCREENS,13 checked,0 changed",
            "Screens\tRun\t2026-11-02T18:43:47Z SCREENS,13 checked,0 changed",
            "Screens\tRun\t2026-11-02T18:43:47Z CHANGED,fenix7x/goal-week,3 pixels,see fenix7x/goal-week-diff.png",
            "Screens\tRun\t2026-11-02T18:43:47Z SCREENS,fenix7x,13 checked,1 changed",
        ])
        jobs = {"Screens": "failure", "CI passed": "failure"}
        lines = ct.summary(1, "https://x", jobs, ct.parse_log(log), "bin/ci/1.log")
        self.assertIn("  SCREENS,fenix7x,13 checked,1 changed", lines)
        self.assertEqual(ct.outcome(jobs, ct.parse_log(log)), ct.SCREENS_ONLY)


class ScreenSetsFailureTest(unittest.TestCase):
    """A tour that didn't finish never reaches approve as a change (store-screens review)."""

    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.tmp)
        self.new, self.approved = os.path.join(self.tmp, "new"), os.path.join(self.tmp, "approved")
        os.makedirs(self.approved)
        for state in ("goal", "stale"):
            png.write_png(os.path.join(self.approved, f"{state}-glance.png"), 2, 2, b"\x10" * 12)
        dirs = mock.patch.object(cmp, "set_dirs", return_value=(self.new, self.approved))
        dirs.start()
        self.addCleanup(dirs.stop)

    def partial_capture(self, argv):
        """capture.main for a tour that timed out after one screen: a partial screens.csv."""
        os.makedirs(self.new, exist_ok=True)
        png.write_png(os.path.join(self.new, "goal-glance.png"), 2, 2, b"\x10" * 12)
        with open(os.path.join(self.new, "screens.csv"), "w", encoding="utf-8") as f:
            f.write("state,screen,used\ngoal,glance,1000\n")
        print("PROBLEM,the glance tour didn't finish")
        return 1

    def check(self, **capture):
        with mock.patch.object(ss.cap, "main", **capture), contextlib.redirect_stdout(io.StringIO()) as out:
            result = ss.check("fr165", "a.prg")
        return result, out.getvalue()

    def test_a_partial_capture_is_incomplete_and_marked(self):
        (captured, matched, lines), out = self.check(side_effect=self.partial_capture)
        self.assertFalse(captured)
        self.assertFalse(matched)
        self.assertEqual(lines[0], "INCOMPLETE,fr165,the glance tour didn't finish")
        self.assertEqual(cmp.incomplete(self.new), "the glance tour didn't finish")
        self.assertIn("::error title=Screens not captured (fr165)::", out)
        # capture.py's PROBLEM line shows once, with the watch's name.
        self.assertNotIn("\nPROBLEM,the glance", "\n" + out)

    def test_a_crash_is_incomplete_too(self):
        (captured, _, lines), _ = self.check(side_effect=RuntimeError("no calibration screen"))
        self.assertFalse(captured)
        self.assertEqual(lines[0], "INCOMPLETE,fr165,the simulator run failed: no calibration screen")
        self.assertIsNotNone(cmp.incomplete(self.new))

    def test_approve_refuses_an_incomplete_set_and_keeps_the_approved_images(self):
        self.check(side_effect=self.partial_capture)
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(approve.main(["--device", "fr165", "--new", self.new]), 1)
        self.assertIn("didn't finish", out.getvalue())
        self.assertEqual(sorted(os.listdir(self.approved)), ["goal-glance.png", "stale-glance.png"])

    def test_a_complete_capture_is_not_marked(self):
        def full(argv):
            with contextlib.redirect_stdout(io.StringIO()):
                self.partial_capture(argv)
            with open(os.path.join(self.new, "screens.csv"), "a", encoding="utf-8") as f:
                f.write("stale,glance,1000\n")
            png.write_png(os.path.join(self.new, "stale-glance.png"), 2, 2, b"\x10" * 12)
            return 0

        (captured, matched, lines), _ = self.check(side_effect=full)
        self.assertEqual((captured, matched), (True, True))
        self.assertIsNone(cmp.incomplete(self.new))
        self.assertEqual(lines, ["SCREENS,fr165,2 checked,0 changed,glance peak 1.0 KB of 48"])

    def test_finish(self):
        result = os.path.join(self.tmp, "result.txt")
        good, changed = (True, True, ["SCREENS,a"]), (True, False, ["SCREENS,b"])
        incomplete = (False, False, ["INCOMPLETE,c,timed out"])
        self.assertEqual(ss.finish([good, changed], result), 0)  # the Screens job reports it
        with open(result, encoding="utf-8") as f:
            self.assertEqual(f.read(), "fail\nSCREENS,a\nSCREENS,b\n")
        self.assertEqual(ss.finish([good, incomplete], result), 1)  # the job itself fails
        with open(result, encoding="utf-8") as f:
            self.assertEqual(f.readline(), "fail\n")
        self.assertEqual(ss.finish([good], result), 0)
        self.assertEqual(ss.finish([good, changed], None), 1)

    def test_ci_test_reads_an_incomplete_tour_as_a_failure(self):
        log = "\n".join([
            "Screens\tRun\t2026-11-15T20:00:00Z INCOMPLETE,fr165,the glance tour didn't finish",
            "Screens\tRun\t2026-11-15T20:00:00Z SCREENS,fr165,1 checked,0 changed",
        ])
        parsed = ct.parse_log(log)
        self.assertEqual(ct.outcome({"Screens": "failure", "CI passed": "failure"}, parsed), ct.FAILED)
        self.assertEqual(ct.outcome({"Screens": "failure", "Screens tour (other watches)": "failure",
                                     "CI passed": "failure"}, parsed), ct.FAILED)


class CaptureGrabTest(unittest.TestCase):
    """capture.py takes a screen only once it has stopped changing (ROADMAP #045)."""

    class Frames:
        """A framebuffer that shows each frame in turn, then stays on the last."""

        def __init__(self, *frames):
            self.frames = list(frames)

        def read(self, x, y, width, height):
            return self.frames.pop(0) if len(self.frames) > 1 else self.frames[0]

    FACE = (0, 0, 1, b"\x01")

    def test_waits_for_two_matching_frames(self):
        frames = self.Frames(b"\x01\x01\x01", b"\x02\x02\x02", b"\x03\x03\x03")
        self.assertEqual(cap.grab(frames, self.FACE), b"\x03\x03\x03")

    def test_masks_outside_the_screen(self):
        self.assertEqual(cap.grab(self.Frames(b"\x07\x07\x07"), (0, 0, 1, b"\x00")), b"\x00\x00\x00")

    def test_a_screen_that_never_settles_isnt_taken(self):
        class Changing:
            n = 0

            def read(self, x, y, width, height):
                self.n += 1
                return bytes([self.n % 256] * 3)

        self.assertIsNone(cap.grab(Changing(), self.FACE, settle_max_s=0.1))


class HeroTest(unittest.TestCase):
    """The README's hero strip (ROADMAP #023)."""

    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.approved = os.path.join(self.tmp, "approved")
        os.makedirs(self.approved)
        for name, _ in hero.SCREENS:
            png.write_png(os.path.join(self.approved, name + ".png"), 390, 390, b"\x80\x40\x20" * 390 * 390)
        self.hero = os.path.join(self.tmp, "hero.png")

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def alpha(self, image, x, y):
        width, _, pixels = image
        return pixels[(y * width + x) * 4 + 3]

    def test_shapes(self):
        image = hero.build(self.approved)
        width, height, _ = image
        self.assertEqual((width, height), (362 + 3 * 390 + 3 * hero.GAP, 390))
        face = 362 + hero.GAP
        self.assertEqual(self.alpha(image, face, 0), 0)                # a face's corner
        self.assertEqual(self.alpha(image, face + 195, 195), 255)      # its centre
        self.assertEqual(self.alpha(image, 181, 50), 0)                # above the card
        self.assertEqual(self.alpha(image, 0, 121), 0)                 # the card's rounded corner
        self.assertEqual(self.alpha(image, 181, 195), 255)             # the card's middle
        edge = [self.alpha(image, face + x, 40) for x in range(195)]
        self.assertTrue(any(0 < a < 255 for a in edge))                # an anti-aliased edge

    def test_write_then_check(self):
        self.assertIn("missing", hero.stale(self.approved, self.hero))
        self.assertTrue(hero.write(self.approved, self.hero))
        self.assertIsNone(hero.stale(self.approved, self.hero))
        self.assertFalse(hero.write(self.approved, self.hero))

    def test_stale_after_a_screen_changes(self):
        hero.write(self.approved, self.hero)
        name = hero.SCREENS[1][0]
        png.write_png(os.path.join(self.approved, name + ".png"), 390, 390, b"\x00\x00\xff" * 390 * 390)
        self.assertIn("stale", hero.stale(self.approved, self.hero))

    def test_missing_screen_named(self):
        os.remove(os.path.join(self.approved, hero.SCREENS[2][0] + ".png"))
        self.assertIn(hero.SCREENS[2][0], hero.stale(self.approved, self.hero))

    def test_png_alpha_round_trip(self):
        path = os.path.join(self.tmp, "a.png")
        png.write_png(path, 2, 1, b"\x01\x02\x03\x04\x05\x06\x07\x08", alpha=True)
        self.assertEqual(png.read_png(path, alpha=True), (2, 1, b"\x01\x02\x03\x04\x05\x06\x07\x08"))
        self.assertEqual(png.read_png(path), (2, 1, b"\x01\x02\x03\x05\x06\x07"))
        png.write_png(path, 1, 1, b"\x01\x02\x03")
        self.assertEqual(png.read_png(path, alpha=True), (1, 1, b"\x01\x02\x03\xff"))

    def test_committed_hero_is_current(self):
        self.assertIsNone(hero.stale())


class WatchChecksTest(unittest.TestCase):
    def test_listed_watches_leave_out_the_vivoactive5(self):
        watches = wc.listed_watches()
        self.assertNotIn("vivoactive5", watches)
        self.assertIn("fr165", watches)

    def test_launch_problem(self):
        self.assertIsNone(wc.launch_problem(3, ["HEALTH,1,2"]))  # still running at the timeout
        self.assertIn("didn't start", wc.launch_problem(sr.NOT_STARTED, []))
        self.assertIn("ended", wc.launch_problem(0, []))
        self.assertIn("Out Of Memory", wc.launch_problem(3, ["Error: Out Of Memory Error"]))
        self.assertIn("Out Of Memory", wc.launch_problem(sr.NOT_STARTED, ["Out Of Memory Error"]))
        # A crash keeps the simulator's app alive, so only its text says so (seen in CI, 8 Nov).
        self.assertEqual(wc.launch_problem(3, ["\nError: Array Out Of Bounds Error\nDetails"]),
                         "crashed at launch: Error: Array Out Of Bounds Error")

    def test_background_peak_reads_the_last_health_line(self):
        health = "HEALTH,1,2,3,4,0,0,0,0,0,{},4,0,0,0,1.0.0-b4"
        self.assertEqual(wc.background_peak([health.format(100), "OTHER", health.format(200)]), 200)
        self.assertIsNone(wc.background_peak(["OTHER"]))
        self.assertIsNone(wc.background_peak([health.format(0)]))  # no wake has run

    def test_report_line(self):
        line = wc.report_line("fr165", [], {"glance": 43 * 1024, "app": 89 * 1024}, None, 5.2, 14.8)
        self.assertEqual(line, "WATCH,fr165,ok,launch 5 s,tour 15 s,glance peak 43.0 KB of 48,app peak 89.0 KB,background: no wake ran")
        self.assertTrue(wc.report_line("fr165", ["bad"], {}, 2048, 1, 0).startswith("WATCH,fr165,FAILED"))

    def test_a_simulator_failure_is_only_that_watchs_problem(self):
        with mock.patch.object(wc, "launch", side_effect=RuntimeError("no calibration screen")), \
                contextlib.redirect_stdout(io.StringIO()) as out:
            problems = wc.check_watch("fr165", "a.prg", "b.prg")
        self.assertEqual(problems, ["the simulator run failed: no calibration screen"])
        self.assertIn("WATCH,fr165,FAILED", out.getvalue())


class StoreExportTest(unittest.TestCase):
    # The compiler's own words, SDK 9.2.
    SCALED = ("WARNING: fr165: The launcher icon (56x56) isn't compatible with the specified launcher icon size "
              "of the device 'fr165' (54x54). The image will be scaled to the target size.")
    CLEAN = "\n".join(["WARNING: fr165: Rebuild.mc:329,12: Statement is not reachable.", "BUILD SUCCESSFUL"])

    def test_a_scaled_launcher_icon_is_a_problem(self):
        self.assertEqual(se.problems_with(0, "\n".join([self.CLEAN, self.SCALED]), True), [self.SCALED])

    def test_other_warnings_are_not(self):
        self.assertEqual(se.problems_with(0, self.CLEAN, True), [])

    def test_a_failed_export_is_a_problem_whatever_it_printed(self):
        self.assertEqual(se.problems_with(100, self.CLEAN, False), ["the export failed (exit 100)"])

    def test_success_with_no_file_is_a_problem(self):
        self.assertEqual(se.problems_with(0, self.CLEAN, False), ["the export reported success but wrote no file"])

    def test_a_compiler_that_wont_start_is_a_failed_export(self):
        with tempfile.TemporaryDirectory() as folder, \
                mock.patch.object(se.subprocess, "run", side_effect=FileNotFoundError("monkeyc")):
            status, output = se.export("key.der", os.path.join(folder, "store", "Tally.iq"))
        self.assertEqual(status, 127)
        self.assertIn("couldn't run the compiler", output)

    def test_an_old_file_cant_pass_for_a_new_one(self):
        with tempfile.TemporaryDirectory() as folder:
            out = os.path.join(folder, "Tally.iq")
            with open(out, "w", encoding="utf-8") as f:
                f.write("old")
            with mock.patch.object(se, "export", return_value=(0, self.CLEAN)), \
                    mock.patch.object(sys, "argv", ["store_export.py", "--out", out]), \
                    contextlib.redirect_stdout(io.StringIO()) as printed:
                self.assertEqual(se.main(), 1)
            self.assertIn("wrote no file", printed.getvalue())

    def test_ci_runs_monkeyc_as_before(self):
        with mock.patch.object(se.shutil, "which", return_value="/sdk/bin/monkeyc"):
            self.assertEqual(se.compiler(False), ["/sdk/bin/monkeyc"])

    def test_local_runs_the_sdks_java_with_a_smaller_heap_and_crash_files_out_of_the_way(self):
        with mock.patch.object(se, "sdk_jar", return_value="/sdk/bin/monkeybrains.jar"):
            command = se.compiler(True)
        self.assertEqual(command[0], "java")
        self.assertIn("-Xmx768m", command)
        self.assertEqual(command[-3:], ["-cp", "/sdk/bin/monkeybrains.jar", se.MONKEYBRAINS])
        crash = [arg for arg in command if arg.startswith("-XX:ErrorFile=")]
        self.assertEqual(len(crash), 1)
        self.assertTrue(crash[0].startswith("-XX:ErrorFile=" + tempfile.gettempdir()))

    def test_local_without_an_sdk_fails_plainly(self):
        with tempfile.TemporaryDirectory() as folder, mock.patch.object(se, "sdk_jar", return_value=None), \
                contextlib.redirect_stdout(io.StringIO()) as printed:
            problems = se.run("key.der", os.path.join(folder, "Tally.iq"), local=True)
        self.assertEqual(problems, ["the export failed (exit 127)"])
        self.assertNotIn("::", printed.getvalue())

    def test_a_failed_exports_partial_file_is_deleted(self):
        with tempfile.TemporaryDirectory() as folder:
            out = os.path.join(folder, "Tally.iq")

            def half_built(*_args):
                with open(out, "w", encoding="utf-8") as f:
                    f.write("partial")
                return 1, "java.lang.OutOfMemoryError"
            with mock.patch.object(se, "export", side_effect=half_built), \
                    contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(se.run("key.der", out), ["the export failed (exit 1)"])
            self.assertFalse(os.path.exists(out))

    def test_crash_files_are_the_new_ones_with_the_prefix(self):
        with tempfile.TemporaryDirectory() as folder:
            def touch(name, age=0):
                path = os.path.join(folder, name)
                open(path, "w").close()
                os.utime(path, (time.time() - age, time.time() - age))
                return path
            new = touch(se.CRASH_PREFIX + "123_hs_err.log")
            replay = touch(se.CRASH_PREFIX + "123_replay.log")
            touch(se.CRASH_PREFIX + "99_hs_err.log", age=3600)
            touch("other_hs_err.log")
            self.assertEqual(se.crash_files(time.time() - 5, folder), sorted([new, replay]))

    def run_with_crash_file(self, status):
        with tempfile.TemporaryDirectory() as folder:
            crash = os.path.join(folder, se.CRASH_PREFIX + "1_hs_err.log")
            open(crash, "w").close()
            out = os.path.join(folder, "Tally.iq")

            def export(*_args):
                with open(out, "w", encoding="utf-8") as f:
                    f.write("iq")
                return status, self.CLEAN
            with mock.patch.object(se, "compiler", return_value=["java"]), \
                    mock.patch.object(se, "export", side_effect=export), \
                    mock.patch.object(se, "crash_files", return_value=[crash]), \
                    contextlib.redirect_stdout(io.StringIO()):
                problems = se.run("key.der", out, local=True)
            return problems, crash, os.path.exists(crash)

    def test_a_failed_runs_crash_file_is_kept_and_named(self):
        problems, crash, kept = self.run_with_crash_file(1)
        self.assertTrue(kept)
        self.assertIn(f"the JVM left a crash file: {crash}", problems)

    def test_a_good_runs_crash_file_is_tidied_away(self):
        problems, _, kept = self.run_with_crash_file(0)
        self.assertEqual(problems, [])
        self.assertFalse(kept)


class BuildStoreTest(unittest.TestCase):
    MANIFEST = ('<iq:manifest xmlns:iq="http://www.garmin.com/xml/connectiq" version="3">\n'
                '    <iq:application id="e6b284d17cc5419c80eb12c6145b42e8" type="watch-app" entry="TallyApp">\n'
                '        <iq:products><iq:product id="vivoactive5"/></iq:products>\n'
                '    </iq:application>\n</iq:manifest>\n')
    RELEASE = "d1a1e4637f134aa6941abda1ccb3486d"
    BETA = "f7f5f803156d43bb9224228e6b4cf025"

    def ids_file(self, folder, content):
        path = os.path.join(folder, "app_ids.json")
        with open(path, "w", encoding="utf-8") as f:
            f.write(content if isinstance(content, str) else json.dumps(content))
        return path

    def test_the_store_ids_never_change(self):
        # The store knows the app by its ID: a different one would be a new app that no install
        # could update to. If this fails, put app_ids.json back; never update these literals.
        self.assertEqual(bs.read_ids(), {"release": self.RELEASE, "beta": self.BETA})

    def test_the_api_beta_is_an_app_of_its_own(self):
        # The listing's ID, like the two above: never update this literal.
        self.assertEqual(api_beta.read_api_id(), "ef678461841f4a568d21c01dc2108280")
        self.assertEqual(api_beta.read_api_id(form=api_beta.WIDGET), "761ad970ac10467c9a8119927550fcb9")
        self.assertEqual(api_beta.read_api_id(form=api_beta.PUBLIC), "075ce598d1d34a158e2a90a00641626c")
        with open(bs.IDS_FILE, encoding="utf-8") as f:
            self.assertEqual(json.load(f)["api"], "4f34177c935b4828a81b7cf7b37b4489")
        ids = {"release": self.RELEASE, "beta": self.BETA}
        with tempfile.TemporaryDirectory() as folder:
            for bad in ({}, {"weekly": "nope"}, {"weekly": self.BETA}, {"weekly": self.RELEASE},
                        {"api": "4" * 32, "weekly": "4" * 32}):
                with self.assertRaises(bs.StoreError, msg=bad):
                    api_beta.read_api_id(self.ids_file(folder, {**ids, **bad}))

    def test_the_api_beta_takes_its_name_from_outside_the_repo(self):
        with open(os.path.join(bs.REPO, api_beta.STRINGS), encoding="utf-8") as f:
            text = f.read()
        self.assertIn('<string id="AppName" scope="background">A &amp; B</string>', api_beta.named(text, "A & B"))
        named = api_beta.named(text, "Acme Pts Glance")
        self.assertIn('scope="background">Acme Exercise Goal</string>', named)
        self.assertIn('scope="background">Acme Sleep Goal</string>', named)
        self.assertIn(">Weekly exercise goal (points)</string>", named)
        self.assertEqual(api_beta.named(text, None), text)
        self.assertIsNone(api_beta.own_name(os.path.join(bs.REPO, "no-such-file")))
        with self.assertRaises(bs.StoreError):
            api_beta.named("<strings/>", "A")

    def test_the_api_betas_version_rises_with_time(self):
        self.assertEqual(api_beta.beta_version(1796083200 + 6000), "0.3.10")

    def test_two_api_betas_never_share_a_version(self):
        start = 1796083200
        times = [start + 6000, start + 6010, start + 6020, start + 6700, start + 12000]
        self.assertEqual([api_beta.beta_version(*times[:n]) for n in range(1, 6)],
                         ["0.3.10", "0.3.11", "0.3.12", "0.3.13", "0.3.20"])

    def test_a_public_version_is_never_the_betas(self):
        for bad in ("0.3.3644", "1.0.0", "2.0", "2.0.0-b1", "v2.0.0", "02.0.0"):
            with self.assertRaises(bs.StoreError, msg=bad):
                api_beta.check_public(bad)

    def test_the_public_build_has_no_badged_icon(self):
        icons = api_beta.launcher_icon
        badged = {**icons.BETA_ICONS, **{f"weekly {size}": path for size, path in icons.WEEKLY_ICONS.items()}}
        with open(os.path.join(bs.REPO, "apps", "weekly", "monkey.jungle"), encoding="utf-8") as f:
            sizes = set(re.findall(r"(?:channel/beta|;icons)/(\d+)", f.read()))
        self.assertEqual(sizes, {str(size) for size in [*icons.BETA_ICONS, *icons.WEEKLY_ICONS]})
        with tempfile.TemporaryDirectory() as folder:
            copies = [os.path.join(folder, os.path.relpath(path, icons.REPO)) for path in badged.values()]
            for path in copies:
                os.makedirs(os.path.dirname(path), exist_ok=True)
            api_beta.plain_icons(folder)
            for path, original in zip(copies, badged.values()):
                size, height, drawn = api_beta.png.read_png(path, alpha=True)
                self.assertEqual((size, height, drawn), icons.draw(size))
                self.assertNotEqual(drawn, api_beta.png.read_png(original, alpha=True)[2])

    def test_the_tool_never_makes_an_id(self):
        with open(bs.__file__, encoding="utf-8") as f:
            source = f.read()
        for word in ("uuid", "secrets", "random", "token_hex", "os.urandom"):
            self.assertNotIn(word, source)

    def test_the_kit_keeps_its_own_id(self):
        with open(os.path.join(bs.REPO, bs.MANIFEST), encoding="utf-8") as f:
            kit = bs.manifest_id(f.read())
        self.assertEqual(kit, "e6b284d17cc5419c80eb12c6145b42e8")
        self.assertNotIn(kit, bs.read_ids().values())

    def test_a_missing_ids_file_stops_the_build(self):
        with tempfile.TemporaryDirectory() as folder:
            with self.assertRaisesRegex(bs.StoreError, "missing.*never make new IDs"):
                bs.read_ids(os.path.join(folder, "app_ids.json"))

    def test_a_malformed_id_stops_the_build(self):
        bad = [{"release": self.RELEASE}, {"release": self.RELEASE, "beta": self.BETA.upper()},
               {"release": self.RELEASE[:-1], "beta": self.BETA}, {"release": self.RELEASE, "beta": self.RELEASE},
               ["not", "a", "dict"], "{not json"]
        with tempfile.TemporaryDirectory() as folder:
            for content in bad:
                with self.assertRaises(bs.StoreError, msg=content):
                    bs.read_ids(self.ids_file(folder, content))

    def test_the_swap_changes_only_the_application_id(self):
        swapped = bs.swap_id(self.MANIFEST, self.RELEASE)
        self.assertEqual(bs.manifest_id(swapped), self.RELEASE)
        self.assertEqual(swapped, self.MANIFEST.replace("e6b284d17cc5419c80eb12c6145b42e8", self.RELEASE))

    def test_every_build_from_the_repo_shows_the_dev_items(self):
        with open(os.path.join(bs.REPO, bs.DEV_ITEMS_MC), encoding="utf-8") as f:
            source = f.read()
        self.assertEqual(source.count(bs.DEV_ITEMS_ON), 1)
        self.assertNotIn(bs.DEV_ITEMS_OFF, source)

    def test_the_release_hides_the_dev_items(self):
        with open(os.path.join(bs.REPO, bs.DEV_ITEMS_MC), encoding="utf-8") as f:
            source = f.read()
        hidden = bs.hide_dev_items(source)
        self.assertEqual(hidden, source.replace(bs.DEV_ITEMS_ON, bs.DEV_ITEMS_OFF))

    def test_a_tag_without_the_dev_items_switch_is_refused(self):
        for text in ("", "const SHOWN = false;", "const SHOWN = true;\nconst SHOWN = true;"):
            with self.assertRaisesRegex(bs.StoreError, "hide-dev-settings", msg=text):
                bs.hide_dev_items(text)

    def test_a_manifest_without_one_id_is_refused(self):
        with self.assertRaises(bs.StoreError):
            bs.swap_id("<iq:manifest/>", self.RELEASE)

    def test_the_real_build_refuses_a_beta_version(self):
        self.assertIn("beta version", bs.version_problems("1.0.0-b4", beta=False)[0])
        self.assertEqual(bs.version_problems("1.0.0-b4", beta=True), [])
        self.assertEqual(bs.version_problems("1.0.0", beta=False), [])
        self.assertTrue(bs.version_problems("1.0", beta=True))

    def test_the_beta_build_refuses_a_release(self):
        self.assertIn("only beta versions", bs.version_problems("1.0.0", beta=True)[0])

    def test_a_beta_number_stays_under_100(self):
        self.assertIn("under 100", bs.version_problems("1.0.0-b100", beta=True)[0])
        self.assertEqual(bs.version_problems("1.0.0-b99", beta=True), [])

    def test_the_version_to_type(self):
        # A beta is typed numbers only (the user's choice, 15 Nov), and keeps rising.
        self.assertEqual(bs.form_version("1.0.0"), "1.0.0")
        self.assertEqual(bs.form_version("1.0.0-b4"), "1.0.4")
        self.assertEqual(bs.form_version("1.0.1-b2"), "1.0.102")
        self.assertLess(bs.versions.sort_key("1.0.99"), bs.versions.sort_key("1.0.101"))

    def test_the_id_is_read_back_out_of_the_built_manifest(self):
        built = ('<!-- generated --><iq:manifest xmlns:iq="http://www.garmin.com/xml/connectiq" version="3">'
                 f'<iq:application id="{self.BETA}"><iq:products>'
                 '<iq:product partNumber="006-B4426-00" id="x"/><iq:product partNumber="006-B3907-00"/>'
                 '</iq:products></iq:application></iq:manifest>')
        self.assertEqual(bs.iq_contents(built), (self.BETA, ["006-B3907-00", "006-B4426-00"]))
        with self.assertRaises(bs.StoreError):
            bs.iq_contents("not xml")

    def test_the_id_is_read_out_of_a_real_archive(self):
        # The same tar call the tool makes on a built .iq. A real .iq is 7-Zip, which only
        # bsdtar (Windows' own tar) reads; a plain tar archive goes through the same path everywhere.
        import tarfile
        manifest = (f'<iq:manifest xmlns:iq="http://www.garmin.com/xml/connectiq"><iq:application id="{self.RELEASE}">'
                    '<iq:products><iq:product partNumber="006-B4426-00"/></iq:products></iq:application></iq:manifest>')
        if not shutil.which(bs.tar()) and not os.path.isfile(bs.tar()):
            self.skipTest("no tar here")
        with tempfile.TemporaryDirectory() as folder:
            with open(os.path.join(folder, "manifest.xml"), "w", encoding="utf-8") as f:
                f.write(manifest)
            archive = os.path.join(folder, "Tally.iq")
            with tarfile.open(archive, "w") as tar:
                tar.add(os.path.join(folder, "manifest.xml"), arcname="manifest.xml")
            self.assertEqual(bs.iq_contents(bs.read_iq_manifest(archive)), (self.RELEASE, ["006-B4426-00"]))
            with self.assertRaisesRegex(bs.StoreError, "couldn't read manifest.xml"):
                bs.read_iq_manifest(os.path.join(folder, "manifest.xml"))

    def test_the_remote_tags_commit(self):
        light = "aaa111\trefs/tags/v1.0.0\n"
        annotated = "bbb222\trefs/tags/v1.0.0\nccc333\trefs/tags/v1.0.0^{}\n"
        self.assertEqual(bs.remote_tag_commit(light, "v1.0.0"), "aaa111")
        self.assertEqual(bs.remote_tag_commit(annotated, "v1.0.0"), "ccc333")
        self.assertIsNone(bs.remote_tag_commit("", "v1.0.0"))

    # --- build(), with git, the export and the read-back faked ---------------------------------

    COMMIT = "c0ffee" + "0" * 34
    TAG_OBJECT = "7a90b1" + "0" * 34

    def setUp(self):
        self.folder = tempfile.mkdtemp(prefix="test_build_store_")
        self.addCleanup(shutil.rmtree, self.folder, True)
        self.key = os.path.join(self.folder, "key.der")
        open(self.key, "wb").close()
        self.out_dir = os.path.join(self.folder, "dist")
        self.temp = os.path.join(self.folder, "temp")
        self.calls = []

    JUNGLE = ("# channel/dev marks every build from here as the dev build.\n"
              "base.resourcePath = resources;channel/dev/name;channel/dev/56\n"
              "fr165.resourcePath = resources;icons/54;channel/dev/name;channel/dev/54\n")

    def fake_run_git(self, status="", local=COMMIT, remote=COMMIT, ancestor=True, fetch_ok=True, version="1.0.0",
                     betas=("v1.0.0-b5",), jungle=JUNGLE, dev_items="module DevItems { const SHOWN = true; }\n",
                     beta_folder=True):
        def run_git(*args, cwd=None):
            self.calls.append(args)
            command = args[0]
            if command == "status":
                return 0, status
            if command == "fetch":
                return (0 if fetch_ok else 1), ""
            if args[:2] == ("ls-remote", "--tags"):
                return 0, "".join(f"{self.TAG_OBJECT}\trefs/tags/{tag}\n" for tag in betas)
            if command == "ls-remote":
                # Annotated, as Release.cmd -Tag makes it: the tag object, then the commit.
                return 0, (f"{self.TAG_OBJECT}\t{args[2]}\n{remote}\t{args[2]}^{{}}\n" if remote else "")
            if command == "rev-parse":
                return (0, local + "\n") if local else (1, "")
            if command == "merge-base":
                return (0 if ancestor else 1), ""
            if args[:2] == ("worktree", "add"):
                source = args[-2]
                for path, text in ((bs.VERSION_MC, f'module Version {{ const VERSION = "{version}"; }}\n'),
                                   (bs.MANIFEST, self.MANIFEST), (os.path.join("tools", "gen_shared.py"), ""),
                                   (bs.DEV_ITEMS_MC, dev_items), (bs.JUNGLE, jungle)):
                    if text is None:
                        continue
                    os.makedirs(os.path.dirname(os.path.join(source, path)), exist_ok=True)
                    with open(os.path.join(source, path), "w", encoding="utf-8") as f:
                        f.write(text)
                for size in ((("56", "54") if beta_folder is True else beta_folder) or ()):
                    folder = os.path.join(source, "apps", "glance", "channel", "beta", size)
                    os.makedirs(folder)
                    open(os.path.join(folder, "drawables.xml"), "w").close()
            return 0, ""
        return run_git

    def build(self, beta=False, tag="v1.0.0", export_problems=(), built_id=None, prgs=None, skip_beta=False, **git):
        """Runs build() in the fake. Returns (path or StoreError, what it printed)."""
        def export(_key, out, jungle, local):
            self.assertTrue(local)
            # What the export compiled: DevItems.mc in the tag's temporary copy.
            path = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(jungle))), bs.DEV_ITEMS_MC)
            with open(path, encoding="utf-8") as f:
                self.exported_dev_items = f.read()
            with open(jungle, encoding="utf-8") as f:
                self.exported_jungle = f.read()
            os.makedirs(os.path.dirname(out), exist_ok=True)
            with open(out, "wb") as f:
                f.write(b"iq")
            return list(export_problems)
        real_id = self.BETA if beta else self.RELEASE
        manifest = (f'<iq:manifest xmlns:iq="x"><iq:application id="{built_id or real_id}"><iq:products>'
                    '<iq:product partNumber="006-B4426-00"/></iq:products></iq:application></iq:manifest>')

        def mkdtemp(prefix=""):
            os.makedirs(self.temp)
            return self.temp
        with contextlib.ExitStack() as stack:
            stack.enter_context(mock.patch.object(bs, "run_git", self.fake_run_git(**git)))
            stack.enter_context(mock.patch.object(bs.tempfile, "mkdtemp", mkdtemp))
            stack.enter_context(mock.patch.object(bs.store_export, "run", export))
            stack.enter_context(mock.patch.object(bs, "read_iq_manifest", return_value=manifest))
            stack.enter_context(mock.patch.object(bs, "read_iq_prgs",
                                                  return_value=prgs or [("006-B4426-00/Tally.prg", b"PointTally")]))
            printed = stack.enter_context(contextlib.redirect_stdout(io.StringIO()))
            try:
                result = bs.build(beta=beta, tag=tag, key=self.key, out_dir=self.out_dir, skip_beta=skip_beta)
            except bs.StoreError as error:
                result = error
        return result, printed.getvalue()

    def out(self, form="release"):
        return os.path.join(self.out_dir, form, "Tally.iq")

    def assert_cleaned_up(self):
        self.assertFalse(os.path.exists(self.temp), "the temporary folder was left")
        self.assertIn(("worktree", "remove", "--force", os.path.join(self.temp, "src")), self.calls)
        self.assertIn(("worktree", "prune"), self.calls)

    def test_a_release_builds_from_the_checked_commit(self):
        result, printed = self.build()
        self.assertEqual(result, self.out())
        self.assertTrue(os.path.exists(self.out()))
        self.assertIn(("worktree", "add", "--detach", "--quiet", os.path.join(self.temp, "src"), self.COMMIT), self.calls)
        self.assertIn("Version to type into the upload form: 1.0.0", printed)
        self.assert_cleaned_up()

    def test_the_release_is_built_without_the_dev_items(self):
        result, _ = self.build()
        self.assertEqual(result, self.out())
        self.assertIn(bs.DEV_ITEMS_OFF, self.exported_dev_items)
        self.assertNotIn(bs.DEV_ITEMS_ON, self.exported_dev_items)

    def test_the_beta_keeps_the_dev_items(self):
        result, _ = self.build(beta=True, tag="v1.0.0-b4", version="1.0.0-b4")
        self.assertEqual(result, self.out("beta"))
        self.assertIn(bs.DEV_ITEMS_ON, self.exported_dev_items)

    def test_a_release_tag_without_dev_items_is_refused(self):
        result, _ = self.build(dev_items=None)
        self.assertIsInstance(result, bs.StoreError)
        self.assertIn("hide-dev-settings", str(result))
        self.assertFalse(os.path.exists(self.out()))
        self.assert_cleaned_up()

    def test_a_beta_says_to_type_the_numbers_only_version(self):
        result, printed = self.build(beta=True, tag="v1.0.0-b5", version="1.0.0-b5")
        self.assertEqual(result, self.out("beta"))
        self.assertIn("Version to type into the upload form: 1.0.5 (that is 1.0.0-b5)", printed)
        self.assertIn("numbers-only style for good", printed)

    def test_a_tag_whose_version_doesnt_match_is_refused(self):
        result, _ = self.build(version="1.0.1")
        self.assertRegex(str(result), "holds version 1.0.1")
        self.assertFalse(os.path.exists(self.out()))
        self.assert_cleaned_up()

    def test_the_wrong_version_form_inside_the_tag_is_refused(self):
        result, _ = self.build(beta=True, tag="v1.0.0", version="1.0.0")
        self.assertRegex(str(result), "only beta versions")
        self.assert_cleaned_up()
        result, _ = self.build(tag="v1.0.0-b5", version="1.0.0-b5")
        self.assertRegex(str(result), "is a beta version")

    def test_a_file_with_the_wrong_id_is_deleted(self):
        result, _ = self.build(built_id=self.BETA)
        self.assertIsInstance(result, bs.StoreError)
        self.assertRegex(str(result), "carries the ID")
        self.assertFalse(os.path.exists(self.out()))
        self.assert_cleaned_up()

    def test_a_failed_export_keeps_nothing(self):
        result, _ = self.build(export_problems=["the export failed (exit 1)"])
        self.assertRegex(str(result), "export failed")
        self.assertFalse(os.path.exists(self.out()))
        self.assert_cleaned_up()

    def test_a_tag_github_hasnt_got_is_refused(self):
        result, _ = self.build(remote="")
        self.assertRegex(str(result), r"GitHub has no tag v1.0.0.*git tag -d v1.0.0.*Release.cmd -Tag")
        self.assertFalse(os.path.exists(self.temp), "refused before any worktree")

    def test_a_local_tag_unlike_githubs_is_refused(self):
        result, _ = self.build(local="deadbe" + "0" * 34)
        self.assertRegex(str(result), "points at deadbe0, but GitHub's at c0ffee0")

    def test_a_tag_only_on_github_needs_a_fetch(self):
        result, _ = self.build(local="")
        self.assertRegex(str(result), "git fetch --tags")

    def test_a_tag_off_main_is_refused(self):
        result, _ = self.build(ancestor=False)
        self.assertRegex(str(result), "isn't merged into origin/main")

    def test_no_connection_is_refused(self):
        result, _ = self.build(fetch_ok=False)
        self.assertRegex(str(result), "couldn't fetch origin/main")

    # --- dev-channel: the store's builds are never marked as dev, and a release follows a beta ---

    def test_the_store_jungle_loses_every_dev_path(self):
        self.build()
        self.assertNotIn("channel/dev/", self.exported_jungle.split("\n", 1)[1])
        self.assertIn("base.resourcePath = resources\n", self.exported_jungle)
        self.assertIn("fr165.resourcePath = resources;icons/54\n", self.exported_jungle)

    def test_the_real_glance_jungle_strips_clean(self):
        with open(os.path.join(bs.REPO, bs.JUNGLE), encoding="utf-8") as f:
            text = f.read()
        self.assertIn("channel/dev/name", text, "the repo's own build should be the dev build")
        lines = [line for line in bs.strip_dev(text).splitlines() if not line.lstrip().startswith("#")]
        self.assertFalse([line for line in lines if "channel/dev" in line])

    def test_a_dev_path_that_cant_be_stripped_is_refused(self):
        result, _ = self.build(jungle="base.resourcePath = channel/dev/name;resources\n")
        self.assertRegex(str(result), "still names channel/dev")
        self.assertFalse(os.path.exists(self.out()))
        self.assert_cleaned_up()

    def test_strip_dev_keeps_comments_and_other_paths(self):
        text = "# channel/dev is the dev build\nbase.resourcePath = resources;channel/dev/name; channel/dev/56\n"
        self.assertEqual(bs.strip_dev(text), "# channel/dev is the dev build\nbase.resourcePath = resources\n")

    def test_a_file_holding_the_dev_name_is_deleted(self):
        result, _ = self.build(prgs=[("a/Tally.prg", b"PointTally"), ("b/Tally.prg", b"..Tally Dev..")])
        self.assertRegex(str(result), "b/Tally.prg .*dev build's name")
        self.assertFalse(os.path.exists(self.out()))
        self.assert_cleaned_up()

    def test_a_release_without_a_beta_is_refused(self):
        result, _ = self.build(betas=())
        self.assertRegex(str(result), r"no store beta.*-SkipBeta")
        self.assertFalse(os.path.exists(self.out()))
        self.assert_cleaned_up()

    def test_skip_beta_builds_it_and_says_so(self):
        result, printed = self.build(betas=(), skip_beta=True)
        self.assertEqual(result, self.out())
        self.assertIn("skipped with -SkipBeta", printed)

    def test_a_release_names_the_betas_it_follows(self):
        _, printed = self.build(betas=("v1.0.0-b2", "v1.0.0-b10", "v1.0.1-b1", "v1.0.0"))
        self.assertIn("Worn as the store beta first: v1.0.0-b2, v1.0.0-b10", printed)

    def test_a_beta_build_doesnt_ask_for_a_beta(self):
        result, _ = self.build(beta=True, tag="v1.0.0-b5", version="1.0.0-b5", betas=())
        self.assertEqual(result, self.out("beta"))
        self.assertFalse(any(call[:2] == ("ls-remote", "--tags") for call in self.calls))

    def test_skip_beta_is_refused_for_a_beta(self):
        with mock.patch.object(bs, "build") as build, contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(bs.main(["-Beta", "-SkipBeta"]), 1)
        build.assert_not_called()

    # --- beta-badge: the store beta's icon carries a BETA badge, the release's none ---

    def test_the_beta_jungle_swaps_the_dev_icons_for_the_beta_ones(self):
        _, printed = self.build(beta=True, tag="v1.0.0-b5", version="1.0.0-b5")
        self.assertIn("base.resourcePath = resources;channel/beta/56\n", self.exported_jungle)
        self.assertIn("fr165.resourcePath = resources;icons/54;channel/beta/54\n", self.exported_jungle)
        self.assertNotIn("channel/dev/", self.exported_jungle.split("\n", 1)[1])
        self.assertNotIn("plain icon", printed)

    def test_the_release_jungle_names_no_beta_icon(self):
        self.build()
        self.assertNotIn("channel/beta", self.exported_jungle)

    def test_the_real_glance_jungle_gives_every_watch_a_beta_icon(self):
        with open(os.path.join(bs.REPO, bs.JUNGLE), encoding="utf-8") as f:
            text = f.read()
        lines = [line for line in bs.strip_dev(bs.beta_icons(text)).splitlines()
                 if ".resourcePath" in line and not line.lstrip().startswith("#")]
        self.assertTrue(lines)
        for line in lines:
            self.assertNotIn("channel/dev", line)
            folder = re.search(r"channel/beta/(\d+)", line)
            self.assertTrue(folder, line)
            self.assertTrue(os.path.isfile(os.path.join(bs.REPO, "apps", "glance", "channel", "beta",
                                                        folder.group(1), "launcher_icon.png")), line)

    def test_a_beta_line_without_a_dev_icon_is_refused(self):
        result, _ = self.build(beta=True, tag="v1.0.0-b5", version="1.0.0-b5",
                               jungle="base.resourcePath = resources;channel/dev/name\n")
        self.assertRegex(str(result), "no channel/dev/<size> icon")
        self.assertFalse(os.path.exists(self.out("beta")))
        self.assert_cleaned_up()

    def test_a_release_jungle_naming_the_beta_icon_is_refused(self):
        result, _ = self.build(jungle="base.resourcePath = resources;channel/beta/56\n")
        self.assertRegex(str(result), "carry the beta's badge")
        self.assertFalse(os.path.exists(self.out()))

    def test_a_beta_from_before_beta_badge_keeps_the_plain_icon(self):
        result, printed = self.build(beta=True, tag="v1.0.0-b5", version="1.0.0-b5", beta_folder=False)
        self.assertEqual(result, self.out("beta"))
        self.assertIn("base.resourcePath = resources\n", self.exported_jungle)
        self.assertIn("from before beta-badge: this beta keeps the plain icon", printed)

    def test_a_beta_missing_a_sizes_badged_icon_is_refused(self):
        result, _ = self.build(beta=True, tag="v1.0.0-b5", version="1.0.0-b5", beta_folder=("56",))
        self.assertRegex(str(result), "channel/beta/54 has no badged icon")
        self.assertFalse(os.path.exists(self.out("beta")))
        self.assert_cleaned_up()

    def test_beta_icons_leaves_comments_and_the_dev_name(self):
        text = "# channel/dev/56 here\nbase.resourcePath = resources;channel/dev/name; channel/dev/56\n"
        self.assertEqual(bs.beta_icons(text),
                         "# channel/dev/56 here\nbase.resourcePath = resources;channel/dev/name;channel/beta/56\n")

    def test_the_prgs_are_read_out_of_a_real_archive(self):
        import tarfile
        if not shutil.which(bs.tar()) and not os.path.isfile(bs.tar()):
            self.skipTest("no tar here")
        with tempfile.TemporaryDirectory() as folder:
            os.makedirs(os.path.join(folder, "006-B4426-00"))
            with open(os.path.join(folder, "006-B4426-00", "Tally.prg"), "wb") as f:
                f.write(b"..Tally Dev..")
            archive = os.path.join(folder, "Tally.iq")
            with tarfile.open(archive, "w") as tar:
                tar.add(os.path.join(folder, "006-B4426-00", "Tally.prg"), arcname="006-B4426-00/Tally.prg")
            self.assertEqual(bs.dev_marked(bs.read_iq_prgs(archive)), ["006-B4426-00/Tally.prg"])

    def test_the_tag_is_checked_against_the_fetched_main(self):
        self.build()
        self.assertIn(("fetch", "--quiet", "origin", "main"), self.calls)
        self.assertIn(("merge-base", "--is-ancestor", self.COMMIT, "origin/main"), self.calls)

    def test_a_refusal_leaves_no_earlier_file_behind(self):
        os.makedirs(os.path.dirname(self.out()))
        with open(self.out(), "w", encoding="utf-8") as f:
            f.write("an earlier release")
        result, _ = self.build(status="?? stray.txt\n")
        self.assertRegex(str(result), "uncommitted")
        self.assertFalse(os.path.exists(self.out()))

    def test_a_missing_key_is_refused(self):
        with mock.patch.object(bs, "run_git", self.fake_run_git()):
            with self.assertRaisesRegex(bs.StoreError, "developer key"):
                bs.build(key=os.path.join(self.folder, "none.der"), out_dir=self.out_dir)


class CiTestTest(unittest.TestCase):
    LOG = "\n".join([
        "Build and unit tests (glance)\tRun\t2026-11-02T18:41:31.2379679Z classifier_2026StepTiers                PASS",
        "Build and unit tests (glance)\tRun\t2026-11-02T18:41:31.2380332Z week_goalMetTurnsPurple                 FAIL",
        "Build and unit tests (glance)\tRun\t2026-11-02T18:41:31.2396785Z FAILED (passed=103, failed=1, errors=0)",
        "Build and unit tests (glance)\tRun\t2026-11-02T18:41:31.2396785Z STOREFAIL,1793644885,journal",
        "Build and unit tests (glance)\tRun\t2026-11-02T18:41:31.2396785Z ##[error]Unit tests failed (glance)",
        "Build and unit tests (glance)\tRun\t2026-11-02T18:41:31.2396785Z ##[error]FAILED (passed=103, failed=1, errors=0)",
        "Build and unit tests (glance)\tRun\t2026-11-02T18:41:31.2396785Z ##[error]Process completed with exit code 1.",
        "Build and unit tests (vivoactive5)\tRun\t2026-11-02T18:41:31.2396785Z ##[error]Process completed with exit code 1.",
        "Build and unit tests (field)\tRun\t2026-11-02T18:41:31.2396785Z ERROR: vivoactive5: apps/field/source/A.mc:3,1: no",
        "Build and unit tests (widget)\tRun\t2026-11-02T18:41:31.2396785Z PASSED (passed=37, failed=0, errors=0)",
        "Build and unit tests (glance)\tRun\t2026-11-02T18:41:46.1805344Z SCREENS,13 checked,0 changed,glance peak 36.9 KB of 40",
        "Screens\tRun\t2026-11-02T18:43:47.4186841Z SCREENS,13 checked,0 changed,glance peak 36.9 KB of 40",
    ])

    def test_parse_log(self):
        jobs = ct.parse_log(self.LOG)
        glance = jobs["Build and unit tests (glance)"]
        self.assertEqual(glance["tests"], ["FAILED (passed=103, failed=1, errors=0)"])
        self.assertEqual(glance["failed"], ["week_goalMetTurnsPurple FAIL"])
        self.assertEqual(glance["errors"], ["Unit tests failed (glance)"])  # STOREFAIL lines aren't failures
        self.assertEqual(jobs["Build and unit tests (field)"]["errors"], ["ERROR: vivoactive5: apps/field/source/A.mc:3,1: no"])
        self.assertEqual(jobs["Screens"]["screens"], ["SCREENS,13 checked,0 changed,glance peak 36.9 KB of 40"])

    def test_outcome(self):
        parsed = ct.parse_log(self.LOG)
        green = {"Build and unit tests (glance)": "success", "PowerShell lint": "skipped", "CI passed": "success"}
        screens_red = {**green, "Screens": "failure", "CI passed": "failure"}
        self.assertEqual(ct.outcome(green, parsed), ct.PASSED)
        self.assertEqual(ct.outcome(screens_red, parsed), ct.SCREENS_ONLY)
        self.assertEqual(ct.outcome({**green, "Screens": "failure", "Repo checks": "failure"}, parsed), ct.FAILED)
        self.assertEqual(ct.outcome({**green, "Build and unit tests (glance)": "failure"}, parsed), ct.FAILED)
        # A red "CI passed" without a red Screens isn't the screens: something else is wrong.
        self.assertEqual(ct.outcome({**green, "CI passed": "failure"}, parsed), ct.FAILED)
        # A red Screens job that never compared (no SCREENS line) is a failed capture.
        self.assertEqual(ct.outcome(screens_red, {}), ct.FAILED)
        lines = ct.summary(1, "https://x", screens_red, {}, "bin/ci/1.log")
        self.assertIn("  Screens: failure, and nothing was compared (the capture failed?)", lines)
        self.assertIn("FAILED (above).", lines)

    def test_summaryCancelledApp(self):
        lines = ct.summary(1, "https://x", {"Build and unit tests (glance)": "cancelled"}, {}, "bin/ci/1.log")
        self.assertEqual(lines[1], "  glance  cancelled cancelled (by a newer push, or by hand)")

    def test_summary(self):
        jobs = {"Build and unit tests (widget)": "success", "Build and unit tests (glance)": "failure",
                "Build and unit tests (field)": "success", "Repo checks": "success", "CI passed": "failure",
                "Build and unit tests (vivoactive5)": "failure"}
        lines = ct.summary(1, "https://x", jobs, ct.parse_log(self.LOG), "bin/ci/1.log")
        self.assertEqual(lines[1:4], [
            "  field   success  not touched by this change",
            "  glance  failure  FAILED (passed=103, failed=1, errors=0)",
            "      week_goalMetTurnsPurple FAIL",
        ])
        self.assertIn("      Unit tests failed (glance)", lines)
        self.assertIn("  widget  success  PASSED (passed=37, failed=0, errors=0)", lines)
        self.assertNotIn("  Repo checks: success", lines)
        self.assertFalse([line for line in lines if "vivoactive5" in line or "exit code" in line], lines)
        self.assertEqual(lines[-2:], ["FAILED (above).", "Full log: bin/ci/1.log"])


class CiTestRunChoiceTest(unittest.TestCase):
    """run_for_head's choice of run, with gh faked: {event: [runs, newest first]} and an open PR or not."""

    HEAD = "a" * 40

    def run_choice(self, runs, pr=False, new=False, appear=None):
        runs = {event: list(rs) for event, rs in runs.items()}
        calls = []

        def gh(*args, retries=3):
            calls.append(args[:2])
            if args[:2] == ("pr", "list"):
                return "[{\"number\": 7}]" if pr else "[]"
            if args[:2] == ("workflow", "run"):
                runs.setdefault("workflow_dispatch", []).insert(0, appear)
                return ""
            event = args[args.index("--event") + 1]
            return json.dumps(runs.get(event, []))

        with mock.patch.object(ct, "gh", gh), mock.patch.object(ct.time, "sleep"), \
                mock.patch.object(ct, "FIND_TIMEOUT_S", 0), contextlib.redirect_stdout(io.StringIO()):
            try:
                return ct.run_for_head("b", self.HEAD, new), calls
            except SystemExit as e:
                return e, calls

    def fake_run(self, run_id, conclusion="success", sha=None):
        return {"databaseId": run_id, "headSha": sha or self.HEAD, "status": "completed", "conclusion": conclusion}

    def started(self, calls):
        return ("workflow", "run") in calls

    def test_prRunUsed(self):
        run, calls = self.run_choice({"pull_request": [self.fake_run(5)]}, pr=True)
        self.assertEqual(run["databaseId"], 5)
        self.assertFalse(self.started(calls))

    def test_prWithoutRunFallsBackToManual(self):
        # GitHub starts no pull_request run for a PR with merge conflicts.
        run, calls = self.run_choice({}, pr=True, appear=self.fake_run(9))
        self.assertEqual(run["databaseId"], 9)
        self.assertTrue(self.started(calls))

    def test_earlierManualRunReused(self):
        run, calls = self.run_choice({"workflow_dispatch": [self.fake_run(4, "failure"), self.fake_run(3, sha="b" * 40)]})
        self.assertEqual(run["databaseId"], 4)
        self.assertFalse(self.started(calls))

    def test_manyWatchesRunNotReused(self):
        # It tests only Weekly Points (#022).
        watches = {**self.fake_run(4), "displayTitle": "Many watches (types)"}
        run, calls = self.run_choice({"workflow_dispatch": [watches]}, appear=self.fake_run(8))
        self.assertEqual(run["databaseId"], 8)
        self.assertTrue(self.started(calls))
        with open(os.path.join(ch.ROOT, ".github", "workflows", "ci.yml"), encoding="utf-8") as f:
            self.assertIn(f"format('{ct.MANY_WATCHES}", f.read())

    def test_manyWatchesRunNeverPassesForTheCommit(self):
        # The ruleset requires "CI passed", and approve_screens.ps1 takes the newest run.
        with open(os.path.join(ch.ROOT, ".github", "workflows", "ci.yml"), encoding="utf-8") as f:
            workflow = f.read()
        for name in ct.ROLLUP_JOBS:
            self.assertIn(f"|| '{name}' }}}}", workflow)
            self.assertNotIn(f"    name: {name}\n", workflow)
        with open(os.path.join(ch.ROOT, "tools", "approve_screens.ps1"), encoding="utf-8-sig") as f:
            self.assertIn(f"-notlike '{ct.MANY_WATCHES}*'", f.read())

    def test_cancelledRunNotReused(self):
        run, calls = self.run_choice({"workflow_dispatch": [self.fake_run(4, "cancelled")]}, appear=self.fake_run(8))
        self.assertEqual(run["databaseId"], 8)
        self.assertTrue(self.started(calls))

    def test_newStartsAFreshRun(self):
        # The earlier run for HEAD is never mistaken for the new one, and the PR isn't asked about.
        run, calls = self.run_choice({"workflow_dispatch": [self.fake_run(4)]}, pr=True, new=True, appear=self.fake_run(8))
        self.assertEqual(run["databaseId"], 8)
        self.assertNotIn(("pr", "list"), calls)

    def test_newRunThatNeverShowsExits(self):
        result, _ = self.run_choice({"workflow_dispatch": [self.fake_run(4)]}, new=True, appear=self.fake_run(4))
        self.assertIsInstance(result, SystemExit)


if __name__ == "__main__":
    unittest.main()
