# kit-howto-design — Install page redesign

**Status:** shipped (merged 2 Nov 2026, #124)
**Issue:** #122
**Roadmap:** `kit-howto-design` · **Area:** tooling · **Branch:** `fix-kit-howto-design`

## In short

- A clean, hand-made How to install page, with no overlaps.

## Where it sits

- Needs first: nothing
- Affects: the How to install page only; the installer and the apps are untouched
- Next: nothing; it went out in kit 1.0.0-b4

## Changes

- Step 6's watch list no longer overlaps: one model per line, readable
- One column of steps, so no ragged gaps between pictures
- Real screenshots only, shown big enough to read; the drawn clip art goes
- Plain numbers and black text, no purple circles
- The disclaimer moves to the bottom
- If something goes wrong: short headed answers instead of the lettered table
- Prints cleanly on two A4 pages at most

## Your call

1. Drop the drawn pictures for steps with no real screenshot? **Decided (2 Nov):** yes, text alone
2. One column at every width? **Decided (2 Nov):** yes
3. Keep each step's words? **Decided (2 Nov):** yes, bar layout tweaks
4. Disclaimer at the bottom? **Decided (2 Nov):** yes, one line at the top
5. Any colour at all? **Decided (2 Nov):** one dark accent for headings and numbers, nothing else

## Not doing

- Rewriting the instructions or changing the steps
- The installer's own window, which already has its own screens
- A PDF version

## Risks

- Sessions and scoring: none
- Memory: none
- Existing installs: none; only the next kit gets the new page
- The installer points at the "Without the installer" heading: kept word for word

## Done when

- You like it on your PC, your phone and printed

---

## For the builder

Everything below is for the agent building this; the user doesn't need to read it.

### Acceptance criteria

- [x] No text overlaps any other text or picture at 1100 px, 768 px and 375 px wide, with the
      placeholders filled for every model in `models.json` (browser, by eye and by script).
- [x] Step 6 shows each model's name and its `glanceStep` on its own line, unclipped (browser).
- [x] The drawn SVG pictures are gone; each remaining picture is a real installer or watch
      screenshot at a readable size (installer shots at least their natural width, capped to
      the column) (browser).
- [x] The heading text `Without the installer` and its `id="by-hand"` anchor are unchanged,
      since `Kit.psm1` and `Install-Tally.cmd` quote them (grep).
- [x] The step wording is unchanged except where the summary's Your call 3 allows (diff).
- [x] Print preview fits on at most two A4 pages, with no step split across a page (browser).
- [x] `Build-Kit.cmd -Draft` still builds, with no `{{placeholder}}` left (local).
- [x] The user has looked at the page on a PC and a phone and approved it.

### Approach

- Only `tools/kit/howto/how-to.html` changes. `build_kit.ps1`'s placeholders (`VERSION`,
  `MODELS`, `STEP6`, `img:`) stay, so the build is untouched; the page stays one
  self-contained file with inline CSS and data-URI images, no web fonts (it opens offline).
- The overlap's cause: `.steps li` is a descendant selector, so it also turns the nested
  `ul.models li` (filled by `STEP6`) into a `38px 1fr` grid, squeezing each `<b>model:</b>`
  into 38 px. Scope the step rules with a child selector (`.steps > li`) or a class.
- Layout: one column, max width about 680 px. Each step is a row: number, text, then its
  picture below the text (beside it only when the picture is a small watch screen, which fits
  next to the text at 1100 px). This removes the two-column grid that left gaps beside the
  tall step 3 and the two installer shots in step 4.
- Pictures: keep `installer-ready.png`, `installer-done.png`, `midweek-glance.png` and
  `midweek-week.png`. Drop the inline SVGs (steps 1, 2, 3, 5, 7 and all four by-hand steps).
  Show the installer shots at their natural pixel width, `max-width: 100%`.
- Look: system font stack, near-black text on white, one accent (dark, for headings and step
  numbers), plain numbers rather than filled circles, no borders under headings beyond a hair
  rule. Avoid the generic generated look: no pill badges, no grey small-print walls.
- Top: title, one sentence on what Tally is, the kit version and its watch list. The full
  disclaimer (not affiliated, no warranty, the programme's app is always right, ages 18–64)
  moves to an "About" paragraph above the footer; the public-repo spec only requires it to be
  in the how-to, not at the top.
- The school/work laptop note (Problem 11) stays near the top, as one line.
- Trouble section: the A–E table becomes short `<h3>` questions with an answer each, in the
  same order. Nothing outside the page refers to the letters (only old specs).
- Print: `@media print` keeps steps whole (`break-inside: avoid`), drops the max width, and
  shrinks pictures; check both the Install and Without the installer sections.
- To look at it without building a kit: fill the placeholders into a scratch copy (a few lines
  of Python mirroring `build_kit.ps1` lines 94–106) and serve it on 127.0.0.1; the browser pane
  can't drive `file://` pages.
- Rejected: a CSS framework or web font (needs the internet, the page must open offline);
  generating a PDF (the kit already prints from the browser, and a PDF can't take the models
  list without a new build step).

### Rollback

- Revert the one file; the next `Build-Kit.cmd` produces the old page. Kits already sent keep
  whichever page they were built with.

### Verification

- 2 Nov 2026: the current page, built from `models.json` and viewed at 1100 px: step 6's model
  names overlap their instructions; steps 3/4 and 7/8 leave uneven gaps; installer shots at
  200 px are unreadable.
- 2 Nov 2026: the new page, filled from `models.json`: a script found no overlapping text or
  pictures and no sideways scroll at 1100, 768 and 375 px; checked by eye at each. Step 6's
  list reads one model per line. The glance picture is cropped to its strip (the round crop cut
  it off). Edge's print to PDF: two A4 pages, no step split.
- 2 Nov 2026: merged (#124); released as 1.0.0-b4 (#125) and the kit built from the
  `v1.0.0-b4` tag carries the new page. The user approved it and closed the item.
