"""Tests for spec.py, the spec viewer:  py tools/test_spec.py"""
import io
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import spec as sv  # noqa: E402

NEW_SHAPE = """<!-- template note -->

# 050 — Readable specs

**Status:** agreed (23 Oct 2026)
**Roadmap:** #050 · **Area:** tooling · **Branch:** `feat-readable-specs`

## In short

- Every spec starts with a short bullet summary.

## Where it sits

- Stage: agreed

## Changes

- Specs open with a bullet summary

## Your call

1. Which old specs to convert? **Decided (23 Oct):** field, friends' kit, pace line
2. Where does the page open? **Default:** your normal browser
3. A question with no default yet

## Risks

- Watch and scoring: none

## Done when

- Spec 048 opens the pace line spec

---

## For the builder

### Acceptance criteria

- [x] Done already
- [ ] Still to do
      over two lines
"""

OLD_SHAPE = """# 016 — Glance app v1

**Status:** shipped (merged 2026-10-01, #12)
**Branch:** `feat-glance-app-v1`

## Goal

The glance app.

## Approach

- `Rebuild.mc` rebuilds sessions.
"""


def checkout(path, branch="", main=False):
    return sv.Checkout(path, branch, main)


def spec_in(folder, name, text, co):
    os.makedirs(folder, exist_ok=True)
    path = os.path.join(folder, name)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)
    return sv.parse_spec(path, co)


class ParseTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)

    def test_reads_number_title_status_and_branch(self):
        spec = spec_in(self.tmp.name, "050-readable-specs.md", NEW_SHAPE, checkout(self.tmp.name))
        self.assertEqual((spec.id, spec.title, spec.status), ("050", "Readable specs", "agreed"))
        self.assertEqual(spec.branches, ["feat-readable-specs"])

    def test_reads_every_branch_on_the_line(self):
        text = "# 032 — Q\n\n**Status:** shipped\n**Branch:** `chore-quality-report` (A), then `feat-health-screen`\n"
        spec = spec_in(self.tmp.name, "032-q.md", text, checkout(self.tmp.name))
        self.assertEqual(spec.branches, ["chore-quality-report", "feat-health-screen"])

    def test_reads_a_named_spec(self):
        text = NEW_SHAPE.replace("# 050 — Readable specs", "# install-cutoff — Install-week cutoff")
        spec = spec_in(self.tmp.name, "install-cutoff.md", text, checkout(self.tmp.name))
        self.assertEqual((spec.id, spec.title), ("install-cutoff", "Install-week cutoff"))

    def test_spec_ids_from_file_names(self):
        self.assertEqual(sv.spec_id("048-glance-pace-line.md"), "048")
        self.assertEqual(sv.spec_id("install-cutoff.md"), "install-cutoff")
        for name in ("000-TEMPLATE.md", "README.md", "cutoff.md", "Install-Cutoff.md", "notes.txt"):
            self.assertIsNone(sv.spec_id(name), name)

    def test_id_rule(self):
        for ok in ("001", "053", "install-cutoff", "va4-widget", "pace-line-on-glance"):
            self.assertIsNone(sv.id_problem(ok), ok)
        for bad in ("054", "999", "cutoff", "Install-cutoff", "a-b-c-d-e", "install_cutoff",
                    "a-very-long-name-indeed-yes"):
            self.assertIsNotNone(sv.id_problem(bad), bad)

    def test_worktree_list(self):
        main, wt = os.path.join(self.tmp.name, "main"), os.path.join(self.tmp.name, "wt")
        os.makedirs(main)
        os.makedirs(wt)
        porcelain = (f"worktree {main}\nHEAD abc\nbranch refs/heads/main\n\n"
                     f"worktree {wt}\nHEAD def\nbranch refs/heads/worktree-feat-x\n\n"
                     f"worktree {os.path.join(self.tmp.name, 'gone')}\nHEAD 123\ndetached\nprunable\n")
        checkouts = sv.parse_worktrees(porcelain)
        self.assertEqual([(c.branch, c.main) for c in checkouts], [("main", True), ("worktree-feat-x", False)])


class FindTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.main = checkout(os.path.join(self.tmp.name, "main"), "main", True)
        self.wt = checkout(os.path.join(self.tmp.name, "wt"), "worktree-feat-readable-specs")
        self.other = checkout(os.path.join(self.tmp.name, "other"), "worktree-feat-something-else")
        for co in (self.main, self.wt, self.other):
            folder = os.path.join(co.path, sv.FEATURES)
            spec_in(folder, "000-TEMPLATE.md", "# NNN — <Feature name>\n", co)
            spec_in(folder, "050-readable-specs.md", NEW_SHAPE, co)
            spec_in(folder, "016-glance-app-v1.md", OLD_SHAPE, co)
            spec_in(folder, "README.md", "# Feature specs\n", co)
        # The other worktree was made last, so its copies are the newest files.
        for name in os.listdir(os.path.join(self.other.path, sv.FEATURES)):
            os.utime(os.path.join(self.other.path, sv.FEATURES, name), (2e9, 2e9))
        self.specs = sv.load_specs([self.main, self.wt, self.other])

    def test_skips_the_template(self):
        self.assertNotIn("000", {s.id for s in self.specs})
        self.assertEqual(len(self.specs), 6)

    def test_branch_names_match_in_every_form(self):
        for branch in ("worktree-feat-readable-specs", "feat/readable-specs", "feat-readable-specs"):
            self.assertEqual(sv.normal_branch(branch), "feat-readable-specs")

    def test_a_worktree_opens_its_own_copy_of_its_spec(self):
        spec = sv.spec_for_branch(self.specs, self.wt)
        self.assertEqual((spec.id, spec.checkout.path), ("050", self.wt.path))

    def test_a_renamed_branch_matches_by_worktree_folder(self):
        renamed = checkout(os.path.join(self.tmp.name, "feat-readable-specs"), "feat-readable-specs-v2")
        spec = spec_in(os.path.join(renamed.path, sv.FEATURES), "050-readable-specs.md", NEW_SHAPE, renamed)
        self.assertTrue(sv.builds(spec))
        self.assertIs(sv.spec_for_branch([spec], renamed), spec)

    def test_in_progress_is_a_status(self):
        text = NEW_SHAPE.replace("**Status:** agreed (23 Oct 2026)", "**Status:** in progress (part 1 built)")
        spec = spec_in(self.tmp.name, "050-x.md", text, self.main)
        self.assertEqual(spec.status, "in progress")
        self.assertIn('<span class="now">Building</span>', sv.render_page(spec))

    def test_no_spec_for_main_or_an_unrelated_branch(self):
        self.assertIsNone(sv.spec_for_branch(self.specs, self.main))
        self.assertIsNone(sv.spec_for_branch(self.specs, self.other))

    def test_the_building_worktree_beats_newer_files(self):
        best = {s.id: s for s in sv.best_copies(self.specs)}
        self.assertEqual(best["050"].checkout.path, self.wt.path)
        self.assertEqual(best["016"].checkout.path, self.main.path)

    def test_open_specs_leave_out_shipped_ones(self):
        self.assertEqual([s.id for s in sv.open_specs(self.specs)], ["050"])

    def test_a_number_prefers_this_checkout(self):
        self.assertEqual(sv.pick_copy(self.specs, "50", self.other).checkout.path, self.other.path)
        self.assertEqual(sv.pick_copy(self.specs, "050", None).checkout.path, self.wt.path)
        self.assertIsNone(sv.pick_copy(self.specs, "999", None))

    def test_a_named_spec_opens_by_name(self):
        text = NEW_SHAPE.replace("# 050 — Readable specs", "# install-cutoff — Install-week cutoff")
        spec_in(os.path.join(self.main.path, sv.FEATURES), "install-cutoff.md", text, self.main)
        specs = sv.load_specs([self.main])
        self.assertEqual(sv.pick_copy(specs, "Install-Cutoff", None).title, "Install-week cutoff")
        with mock.patch("builtins.input", return_value="install-cutoff"), redirect_stdout(io.StringIO()) as out:
            self.assertEqual(sv.choose(sv.open_specs(specs)).id, "install-cutoff")
        self.assertIn("  050             Readable specs", out.getvalue())

    def test_checkout_for_a_folder_inside_it(self):
        nested = checkout(os.path.join(self.main.path, ".claude", "worktrees", "wt"), "x")
        found = sv.checkout_for(os.path.join(nested.path, "tools"), [self.main, nested])
        self.assertEqual(found.path, nested.path)

    def test_the_picker_with_no_one_to_ask_opens_nothing(self):
        with mock.patch("builtins.input", side_effect=EOFError), redirect_stdout(io.StringIO()) as out:
            self.assertIsNone(sv.choose(sv.open_specs(self.specs)))
        self.assertIn("050  Readable specs", out.getvalue())
        self.assertIn("2 for you", out.getvalue())

    def test_the_picker_opens_the_number_typed(self):
        with mock.patch("builtins.input", return_value="050"), redirect_stdout(io.StringIO()):
            self.assertEqual(sv.choose(sv.open_specs(self.specs)).id, "050")


class ShapeTest(unittest.TestCase):
    def test_your_call_reads_defaults_and_decisions(self):
        _, body = next((h, b) for h, b in sv.split_shape(NEW_SHAPE)[0] if h == "Your call")
        calls = sv.your_calls(body)
        self.assertEqual(calls[0][:3], ("Which old specs to convert?", "field, friends' kit, pace line", True))
        self.assertEqual(calls[1][:3], ("Where does the page open?", "your normal browser", False))
        self.assertEqual(calls[2][:3], ("A question with no default yet", "", False))
        self.assertEqual(sv.open_calls(NEW_SHAPE), 2)

    def test_old_shape_has_no_split(self):
        self.assertIsNone(sv.split_shape(OLD_SHAPE))
        self.assertEqual(sv.open_calls(OLD_SHAPE), 0)
        self.assertEqual(sv.summary_warnings(OLD_SHAPE), [])

    def test_criteria_count(self):
        self.assertEqual(sv.criteria_count(sv.split_shape(NEW_SHAPE)[1]), (1, 2))

    def test_a_plain_summary_has_no_warnings(self):
        self.assertEqual(sv.summary_warnings(NEW_SHAPE), [])

    def test_warnings_for_jargon_paragraphs_and_long_bullets(self):
        text = NEW_SHAPE.replace("- Specs open with a bullet summary", "\n".join([
            "Some prose instead of a bullet.",
            "- Calls `Rebuild.wake` on each pass",
            "- Follows D-033 and #016",
            "- Edits tools/spec.py and Spec.cmd",
            "- " + " ".join(["word"] * 20),
        ]))
        joined = "\n".join(sv.summary_warnings(text))
        for expected in ("not a bullet", "code", "rule or item number", "file name", "20 words"):
            self.assertIn(expected, joined)

    def test_ordinary_words_with_slashes_are_not_file_names(self):
        text = NEW_SHAPE.replace("- Specs open with a bullet summary", "- Speed in km/h, and/or pace")
        self.assertEqual(sv.summary_warnings(text), [])


class MarkdownTest(unittest.TestCase):
    def test_inline(self):
        out = sv.inline("**bold** and *it* and `a<b>` and [x](https://example.com)")
        self.assertEqual(out, '<b>bold</b> and <i>it</i> and <code>a&lt;b&gt;</code> and '
                              '<a href="https://example.com">x</a>')

    def test_code_is_not_formatted(self):
        self.assertEqual(sv.inline("`**not bold**`"), "<code>**not bold**</code>")

    def test_html_is_escaped(self):
        self.assertIn("&lt;script&gt;", sv.markdown("<script>alert(1)</script>"))

    def test_comments_are_dropped(self):
        self.assertNotIn("hidden", sv.markdown("<!-- hidden\nstill hidden -->\nShown"))

    def test_relative_links_point_at_the_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            open(os.path.join(tmp, "VISION.md"), "w").close()
            out = sv.inline("[v](../VISION.md#goal)", os.path.join(tmp, "features"))
        self.assertIn('href="file:///', out)
        self.assertIn('VISION.md#goal"', out)

    def test_nested_lists_checkboxes_and_continuations(self):
        out = sv.markdown("- [ ] One\n      more\n      - Inner\n- [x] Two\n")
        self.assertEqual(out.count("<ul>"), 2)
        self.assertIn('<span class="box"></span>One more', out)
        self.assertIn('<span class="box on"></span>Two', out)
        self.assertIn("<li>Inner</li>", out)

    def test_a_list_after_a_deeper_start_keeps_every_item(self):
        out = sv.markdown("  - deep\n- shallow\n")
        self.assertIn("deep", out)
        self.assertIn("shallow", out)

    def test_numbered_list_table_heading_and_code(self):
        out = sv.markdown("### Head\n\n1. a\n2. b\n\n| A | B |\n|---|---|\n| 1 | 2 |\n\n```\nx < y\n```\n")
        self.assertIn("<h3>Head</h3>", out)
        self.assertIn("<ol><li>a</li><li>b</li></ol>", out)
        self.assertIn("<th>A</th>", out)
        self.assertIn("<td>2</td>", out)
        self.assertIn("<pre><code>x &lt; y</code></pre>", out)

    def test_a_renderer_failure_shows_the_text(self):
        with mock.patch.object(sv, "_markdown", side_effect=ValueError):
            self.assertEqual(sv.markdown("a < b"), "<pre>a &lt; b</pre>")


class PageTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.co = checkout(self.tmp.name, "main", True)

    def test_new_shape_page(self):
        spec = spec_in(self.tmp.name, "050-readable-specs.md", NEW_SHAPE, self.co)
        page = sv.render_page(spec)
        self.assertIn('<span class="now">Agreed</span>', page)
        self.assertIn("2 open", page)
        self.assertIn("card you wide waiting", page)
        self.assertIn("For the builder (1 of 2 criteria ticked)", page)
        self.assertIn("<details>", page)
        self.assertNotIn("template note", page)
        self.assertNotIn("http", page.replace('"http', ""))  # nothing loaded from the network
        self.assertLess(page.index("Your call"), page.index("Where it sits"))

    def test_old_shape_page_is_shown_whole(self):
        spec = spec_in(self.tmp.name, "016-glance-app-v1.md", OLD_SHAPE, self.co)
        page = sv.render_page(spec)
        self.assertIn("shown in full", page)
        self.assertIn("<code>Rebuild.mc</code>", page)
        self.assertIn('<span class="now">Shipped</span>', page)
        self.assertNotIn("<details>", page)

    def test_write_page(self):
        spec = spec_in(self.tmp.name, "050-readable-specs.md", NEW_SHAPE, self.co)
        path = sv.write_page(spec, os.path.join(self.tmp.name, "out"))
        self.assertTrue(path.endswith("050.html"))
        with open(path, encoding="utf-8") as f:
            self.assertIn("Readable specs", f.read())


NAMED = """# install-cutoff — Install-week cutoff

**Issue:** #91
**Roadmap:** `install-cutoff` · **Area:** rules · **Branch:** `feat-install-cutoff`

## In short

- A cutoff.
"""


class BoardStatusTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.co = checkout(self.tmp.name, "main", True)

    def test_reads_the_issue_line(self):
        spec = spec_in(self.tmp.name, "install-cutoff.md", NAMED, self.co)
        self.assertEqual((spec.issue, spec.status), (91, ""))

    def test_the_board_gives_a_spec_its_status(self):
        spec = spec_in(self.tmp.name, "install-cutoff.md", NAMED, self.co)
        sv.apply_board([spec], {91: "Now"})
        self.assertEqual(spec.status, "now")
        self.assertIn('<span class="now">Now</span>', sv.render_page(spec))

    def test_the_board_wins_over_an_old_status_line(self):
        text = NAMED.replace("**Issue:** #91", "**Status:** building\n**Issue:** #91")
        spec = spec_in(self.tmp.name, "install-cutoff.md", text, self.co)
        sv.apply_board([spec], {91: "done"})
        self.assertEqual(spec.status, "done")
        self.assertEqual(sv.open_specs([spec]), [])

    def test_without_the_board_the_spec_still_lists_and_renders(self):
        spec = spec_in(self.tmp.name, "install-cutoff.md", NAMED, self.co)
        sv.apply_board([spec], {})
        self.assertEqual(sv.open_specs([spec]), [spec])
        self.assertNotIn('class="track"', sv.render_page(spec))

    def test_a_legacy_spec_keeps_its_status_line(self):
        spec = spec_in(self.tmp.name, "050-readable-specs.md", NEW_SHAPE, self.co)
        sv.apply_board([spec], {0: "done"})
        self.assertEqual(spec.status, "agreed")


class RealSpecsTest(unittest.TestCase):
    def test_every_spec_in_the_repo_renders(self):
        co = checkout(sv.ROOT, "", True)
        for spec in sv.load_specs([co]):
            with self.subTest(spec=spec.id):
                self.assertIn("<h1>", sv.render_page(spec))


if __name__ == "__main__":
    unittest.main()
