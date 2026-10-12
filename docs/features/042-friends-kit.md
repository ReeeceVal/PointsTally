# 042 — Friends' kit: install without code

**Status:** draft (12 Oct 2026)
**Roadmap:** ROADMAP.md #042 · **Area:** tooling
**Branch:** `feat-friends-kit`

## Goal

Friends in the programme install the glance app from a link sent by email or WhatsApp, with no
code, SDK or developer key: unzip, plug in the watch, double-click, click **Install**, unplug.
Anyone not on Windows uses the same zip by hand. When something goes wrong, the friend can tell
the author **what** went wrong in a text message, because every failure says it in plain words
with a problem number.

It is the step before the store (#021), and the first time the app runs on wrists other than the
author's (VISION principle 8). The options and why this one won are in
[SHARING.md](../SHARING.md); the user chose the installer first, with the manual route in the
same zip, on 12 Oct.

## Not in scope

- The store listing (#021), store beta, or any gated public listing.
- A Mac or Linux installer. The Mac route is the manual one, with OpenMTP.
- The data field. The kit holds the glance app only until #033 is done.
- Automatic updates or update checks. An update is a new link and the same steps.
- Getting logs back from friends automatically. The kit turns logging on; pulling a log stays a
  separate, manual ask.
- A code-signing certificate or an `.exe` wrapper: neither removes the Windows warning without a
  paid certificate.
- Watch models nobody asked for. #022's per-device work, limited to the kit's model list.
- Any change to the app itself, except what a model on the list needs to run (#022).

## Acceptance criteria

### Building the kit (author's PC)

- [ ] `Build-Kit.cmd` (`tools/kit/build_kit.ps1`) builds the glance app for every model in
  `tools/kit/models.json` and writes `dist/Tally-kit-<yyyy-mm-dd>-<commit>.zip`. `dist/` is
  gitignored. It refuses to build from a dirty tree or from anything but `main`, so every kit
  matches a merged commit.
- [ ] The zip holds: `Install-Tally.cmd`; the installer script beside it in a `kit\` folder; one
  folder per model with its `Tally.prg` (`watches\vivoactive 5\Tally.prg`); `How to install.html`;
  and `kit\version.txt`.
- [ ] The build runs the brand-word check over every text file in the zip and fails on a hit.
  Nothing personal goes in: no key, no settings, no logs, no watch data.
- [ ] Each model's `.prg` is signed with the same developer key as the author's builds, so
  updates keep a friend's data.

### Installing (friend's Windows PC)

- [ ] Works on Windows 10 and 11 with only what ships with Windows (PowerShell 5.1 and its
  WinForms), no admin rights, no install of anything.
- [ ] Double-clicking `Install-Tally.cmd` opens one small window: the kit version, a status line,
  and **Install**. No console stays visible.
- [ ] It finds a Garmin watch itself, by the watch's own model information, not by its name
  containing `voactive`. No path is asked for: the watch has no drive letter.
- [ ] On **Install**: picks the `.prg` for that model, moves aside an earlier uninstalled copy,
  copies, reads it back and compares hashes, creates the empty log file if it's missing (logging
  on), then shows **"Done. Unplug the watch now."** in large text.
- [ ] Running it again over an installed app (an update) succeeds the same way, and the week's
  points are still there after unplugging. Checked on the VA5.

### Friendly failures

Wording and steps to try are in SHARING.md's [Friendly failures](../SHARING.md#friendly-failures)
tables, which this spec adopts.

- [ ] Every failure screen has the four parts: a plain headline, one to three physical things to
  try, a large **Problem N**, and "send me a photo of this window". No technical words on screen
  (no "MTP", "device", "exception", "path", no PowerShell error text).
- [ ] Every failure offers **Try again**, never closes the window by itself, and saves
  `Tally install report.txt` to the Desktop: problem number, step, kit version, Windows version,
  the device names Windows could see, the model read, and the raw error. The friend's user name is
  replaced with `%USERNAME%` in any path.
- [ ] Each of problems 1–10 is reached and its screen checked:
  - 1, files not unzipped: run from inside the zip (Windows' temporary folder, or `watches\`
    missing beside the script).
  - 2, no watch: nothing plugged in; then a phone only, where the screen lists "I can see: …".
    While problem 2 is shown it keeps looking, and carries on by itself when the watch appears.
  - 3, two Garmin devices.
  - 4, a model not in the kit: the screen names the model it read.
  - 5, the watch is seen but its storage or `GARMIN\Apps` can't be opened.
  - 6, an older uninstalled copy can't be moved aside.
  - 7, the copy never arrives: the cable pulled mid-copy.
  - 8, the copy doesn't match.
  - 9, PowerShell blocked: `Install-Tally.cmd` prints its own plain message and waits for a key.
  - 10, anything else: any error not mapped to 1–9 lands here, never as a raw error.
- [ ] `Install-Tally.cmd -Show <N>` draws problem N's screen without a watch, for review and the
  how-to's screenshots. Problems 1, 2, 4, 7 and 9 are also caused for real on a Windows PC.

### The how-to

- [ ] `How to install.html` (source in `tools/kit/`), one page, opens in any browser and prints on
  one or two sheets: the unaffiliated, no-warranty note; eight steps with a picture each, as in
  SHARING.md's draft; the Mac route; updating; and the lettered A–E "If something goes wrong" list.
- [ ] Watch pictures are simulator images with demo data, never photos of the author's watch.
- [ ] Step 6 (adding the glance) has one line per model in the kit.
- [ ] Tried once by someone non-technical, start to finish, without help. Whatever they asked
  about is fixed in the how-to or the installer before the first kit goes out.

## Approach

- **Reuse, don't fork, the MTP code.** Move the finding, moving-aside, copying and hash checking
  out of `tools/deploy_watch.ps1` into `tools/kit/Watch.psm1`, used by both `Deploy-Watch` and the
  installer, so a fix reaches both. `Deploy-Watch` keeps its behaviour.
- **Model detection.** Read `GARMIN\GarminDevice.xml` from the watch (its model description and
  part number) and look it up in `models.json`, which maps each product ID to its part numbers,
  its MTP names, the folder name in the zip, and its step-6 line. Fall back to the MTP device name
  if the file is missing. Accept any device that has a `GARMIN` folder as a Garmin, so an
  unsupported watch is problem 4, not problem 2.
- **One error type, ten codes.** Every step throws a `KitProblem` with its number; the window maps
  numbers to screens. The catch-all at the top turns anything else into problem 10 with the raw
  text in the report. That's what keeps raw errors off the screen.
- **The `.cmd` is a thin launcher**: `powershell -NoProfile -ExecutionPolicy Bypass
  -WindowStyle Hidden -File kit\install.ps1`. If PowerShell fails to start or exits with its own
  error code, the `.cmd` prints problem 9 in plain text and pauses.
- **Rejected:** a `.exe` (PS2EXE or similar) looks friendlier, but antivirus flags such wrappers
  more often than scripts, and it removes no warning. A console-only installer is simpler, but a
  console full of text is what scares non-technical people; one window with one button doesn't.
- **Distribution** stays manual: the author uploads the zip to a cloud drive and sends the link.
  Mail services block scripts as attachments, even zipped. Once the repo is public (#023), a
  GitHub release can host it instead.

## Open questions

- **Which models?** The user asks the friends first. Assumed until then: **Vivoactive 5 only**.
- **Does the VA5 expose `GARMIN\GarminDevice.xml` over MTP, and what does it hold?** Check on
  the first build. If not, the MTP name is the only source, and `models.json` lists its spellings.
- **Which warning does Windows show for a downloaded `.cmd`?** SmartScreen's "Windows protected
  your PC" or the older "Open File – Security Warning". Check on a fresh Windows PC; the how-to
  pictures the one that appears.
- **Removing the app.** How a friend uninstalls a sideloaded app on the watch. Find out and add
  it to the how-to; assumed: from the watch's Connect IQ apps list.
- **Logging on by default?** Assumed yes: an empty log file costs nothing and lets a friend send a
  log later if asked. The friend's own data stays on their watch unless they choose to send it.

## Risks and rollback

- **A wrong model's `.prg` installs and silently doesn't run.** Prevented by matching the model
  before copying (problem 4). The manual route can still get it wrong; how-to item A covers it.
- **An update that loses a friend's week.** Only if the app ID or developer key changes. The
  build always signs with the one key, and the update criterion is checked on the VA5.
- **Silent loss on a friend's watch, with no log pull to catch it.** Not this item's to fix:
  #032 part B (the health screen) is wanted first, as SHARING.md's readiness table says.
- **Breaking `Deploy-Watch`** while moving its MTP code into the shared module. Rollback: revert
  the move; the installer can carry its own copy until it's fixed.

## Verification

<!-- Filled in as the work happens. -->
