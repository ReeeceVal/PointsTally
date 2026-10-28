# 042 — Friends' kit: install without code

**Status:** shipped (merged 23 and 28 Oct 2026, #56, #60; closed 28 Oct with the buttons-only check, a non-technical try and a friend's week against the tally still open)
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

- [x] `Build-Kit.cmd` (`tools/kit/build_kit.ps1`) builds the glance app for every model in
  `tools/kit/models.json` and writes `dist/Tally-kit-<yyyy-mm-dd>-<commit>.zip`. `dist/` is
  gitignored. It refuses to build from a dirty tree or from anything but `main`, so every kit
  matches a merged commit.
- [x] The zip holds: `Install-Tally.cmd`; the installer script beside it in a `kit\` folder; one
  folder per model with its `Tally.prg` (`watches\vivoactive 5\Tally.prg`); `How to install.html`;
  and `kit\version.txt`.
- [x] The build runs the brand-word check over every text file in the zip and fails on a hit.
  Nothing personal goes in: no key, no settings, no logs, no watch data.
- [x] Each model's `.prg` is signed with the same developer key as the author's builds, so
  updates keep a friend's data.

### Supported watches

Set on 12 Oct: the **Vivoactive 5**, the **Forerunner 165** and the **fenix 7X Sapphire Solar** are needed for
the first kit. Each is a product in the glance app's manifest and a folder in the zip; nothing
else is added. Facts from [DEVICE_SUPPORT.md](../DEVICE_SUPPORT.md), appendix A; all three are
tier A and already build.

| Watch | Product IDs | Screen | Glance area | HR history | What it needs beyond the VA5 |
|---|---|---|---|---|---|
| Vivoactive 5 | `vivoactive5` | round 390, AMOLED | 260×141 | 60 s, 48 h | Nothing: the reference. |
| Forerunner 165 (and Music) | `fr165`, `fr165m` | round 390, AMOLED | 261×124 | 60 s, **6 h** | A glance 17 px shorter; five buttons alongside touch; 6 h of HR history. |
| fenix 7X Sapphire Solar | `fenix7x` (shared with the fenix 7X, tactix 7, quatix 7X Solar and Enduro 2) | round 280, **MIP** | **191×63** | 60 s, **6 h** | The most work in this item: a glance **63 px** high, under half the VA5's; a MIP screen with its smaller colour palette; buttons as the main input (it has touch too). |

- [x] Each product is built, launched in the simulator, and every screen looked at (glance, week,
  day, question, menus), with #041's screenshots where they exist. The glance fits its area
  without clipping.
- [ ] Every screen can be reached and used with **buttons only** in the simulator (Up, Down,
  Start, Back), since the fenix is driven by buttons. Any `onTap` path without a button twin is
  fixed.
- [x] On MIP screens, every colour is checked against the MIP palette and stays readable.
- [x] Model detection tells near-identical names apart: the fenix 7X (`fenix7x`) and the fenix 7X
  Pro (`fenix7xpro`) are different builds, so the installer reads the part number, not just the
  name.
- [ ] The 6 h HR history is stated: a session caught up more than 6 h late (a missed wake, or a
  restart) becomes unknown (`+?`), not wrong. Checked by a friend's first log or #032's report.
- [ ] After the first week, each friend's week is compared with their official tally, as #008
  did for the VA5. A divergence gets its own roadmap row.

### Installing (friend's Windows PC)

- [ ] Works on Windows 10 and 11 with only what ships with Windows (PowerShell 5.1 and its
  WinForms), no admin rights, no install of anything.
- [x] Double-clicking `Install-Tally.cmd` opens one small window: the kit version, a status line,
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

- [x] Every failure screen has the four parts: a plain headline, one to three physical things to
  try, a large **Problem N**, and "send me a photo of this window". No technical words on screen
  (no "MTP", "device", "exception", "path", no PowerShell error text).
- [x] Every failure offers **Try again**, never closes the window by itself, and saves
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
  - 11, a locked PC (added 24 Oct, from the first friend's try): PowerShell runs in Constrained
    Language Mode, so the installer can't run at all (see Verification, "The first friend's try").
- [x] **A locked PC** (agreed 24 Oct). The first thing `install.ps1` does is read
  `$ExecutionContext.SessionState.LanguageMode`, which still works when locked. Anything but
  `FullLanguage` exits 11, and `Install-Tally.cmd` shows problem 11 in its own plain text, with
  no PowerShell error on screen:
  - Headline: "This PC is locked by whoever looks after it".
  - To try: copy the app by hand. The `.cmd` opens the kit's `watches` folder and the how-to
    (whose top note links to "Without the installer"), so the friend can drag `Tally.prg` across
    in File Explorer.
  - To try: a home PC, if they have one.
  - How to tell if it's a school or work PC: Settings, Accounts, Access work or school.
  - The report on the Desktop, which the `.cmd` writes for problems 9 and 11, has the kit
    version and the language mode, plus PowerShell's error text with the user name masked.
- [x] No PowerShell error text reaches the screen, even before the window's catch-all. The
  `-ReportDir` default (`[Environment]::GetFolderPath`), which leaked the raw error on 24 Oct, is
  now set after the language-mode check. The `.cmd` sends PowerShell's error output to the
  report, not the console.
- [ ] `Install-Tally.cmd -Show <N>` draws problem N's screen without a watch, for review and the
  how-to's screenshots. Problems 1, 2, 4, 7, 9 and 11 are also caused for real on a Windows PC.
  (11: a constrained session runs `install.ps1` in `test_kit.ps1`. Setting `__PSLockdownPolicy`
  for one process has no effect, and setting it machine-wide is a system setting.)

### The how-to

- [x] `How to install.html` (source in `tools/kit/`), one page, opens in any browser and prints on
  one or two sheets: the unaffiliated, no-warranty note; eight steps with a picture each, as in
  SHARING.md's draft; the Mac route; updating; and the lettered A–E "If something goes wrong" list.
- [x] Watch pictures are simulator images with demo data, never photos of the author's watch.
- [x] Step 6 (adding the glance) has one line per model in the kit.
- [x] Step 3 pictures the warning friends actually see: the "Open File – Security Warning" box
  (Unknown Publisher, **Run**), not "Windows protected your PC", which it names today. Keep
  both lines if a later friend sees the other one.
- [x] "Without the installer" works on its own for a locked Windows PC, which is where
  problem 11 sends people: one picture per step (the watch under This PC, Internal Storage,
  GARMIN, Apps, the drag), and how to turn logging on by hand (an empty `TALLY.TXT` in
  `GARMIN\Apps\LOGS`), or a line saying it's optional. Built as optional: MTP folders in File
  Explorer often can't make a new file, so asking for one would be a step that fails.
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
- **Rejected (24 Oct): a VBScript fallback for locked PCs.** WSH can reach the watch where
  PowerShell is locked, but the same AppLocker or WDAC policy usually locks scripts in WSH too,
  and Windows is removing VBScript. On a locked PC the only route is File Explorer by hand, so
  problem 11 guides people there instead.
- **Distribution** stays manual: the author uploads the zip to a cloud drive and sends the link.
  Mail services block scripts as attachments, even zipped. Once the repo is public (#023), a
  GitHub release can host it instead.

## Open questions

- **Does the VA5 expose `GARMIN\GarminDevice.xml` over MTP, and what does it hold?** Check on
  the first build. If not, the MTP name is the only source, and `models.json` lists its spellings.
- **Which warning does Windows show for a downloaded `.cmd`?** **Answered 24 Oct:** the older
  "Open File – Security Warning" (Unknown Publisher, Run or Cancel), on the first friend's
  Windows PC. The how-to's step 3 still names SmartScreen's, so it changes.
- **What locked the first friend's PC?** A school or work IT policy (AppLocker or WDAC) is the
  usual cause of Constrained Language Mode. Windows 11's Smart App Control can cause it on a home
  PC too, which would hit more friends. Ask the friend to look at Settings → Accounts → Access
  work or school. If it's a home PC with Smart App Control, revisit the installer before more
  kits go out.
- **Removing the app.** How a friend uninstalls a sideloaded app on the watch. Find out and add
  it to the how-to; assumed: from the watch's Connect IQ apps list.
- **Logging on by default?** Assumed yes: an empty log file costs nothing and lets a friend send a
  log later if asked. The friend's own data stays on their watch unless they choose to send it.

## Risks and rollback

- **Fewer HR samples to rebuild from on the FR165 and fenix 7X.** Their 6 h HR history (48 h on the
  VA5) means more `+?` sessions to confirm by hand when a wake is late. Not wrong, but more
  work for the friend. Keeping catch-up wakes frequent while a job is pending is the mitigation.
- **A wrong model's `.prg` installs and silently doesn't run.** Prevented by matching the model
  before copying (problem 4). The manual route can still get it wrong; how-to item A covers it.
- **An update that loses a friend's week.** Only if the app ID or developer key changes. The
  build always signs with the one key, and the update criterion is checked on the VA5.
- **Silent loss on a friend's watch, with no log pull to catch it.** Not this item's to fix:
  #032 part B (the health screen) is wanted first, as SHARING.md's readiness table says.
- **Breaking `Deploy-Watch`** while moving its MTP code into the shared module. Rollback: revert
  the move; the installer can carry its own copy until it's fixed.
- **Locked PCs can't use the installer at all.** Found on the first friend's try (24 Oct).
  Problem 11 and the by-hand route are the answer; there's no way round the lock without the
  PC's owner.

## Verification

Built in two PRs (agreed 23 Oct): the app on the new models first, then the kit, which builds
only from `main`.

### Part 1: the app on the FR165 and fenix 7X (23 Oct)

- The manifest builds `vivoactive5`, `fr165`, `fr165m` and `fenix7x`. `compile_check.py` now
  builds every product in the glance app's manifest, so a kit model can't silently stop
  building. CI's tests and screens stay on the VA5.
- **Screens.** `Sim.cmd screens -Device <id>` runs #041's tour in the Windows simulator and
  reads its window, so other models can be looked at on this PC (no Docker here). All 13
  screens were captured and looked at for the VA5, the FR165 and the fenix 7X. The VA5's
  captures are pixel-identical before and after this part's code changes, so CI's approved
  screens don't change. The Windows simulator shows a screen about 0.2 s after the app prints
  it; without a wait, every capture was the screen before.
- **Glance.** The fenix 7X's 63 px glance keeps the same layout, with the tiles scaled from the
  glance height (9 px instead of 22). Text and tiles fit. In the simulator, which shows the
  glance at the top of the screen, the FR165's last characters ("15:00", the "?" of "+100?")
  touch the round edge: its glance is shorter, so the text sits higher, and its Roboto font is
  wider. The VA5's fit. A focused glance on the watch sits lower with more room, so this is
  left as is: **to check on a real FR165**.
- **Week view.** At the VA5's fixed sizes the fenix 7X's day columns ran past the ring. They
  now scale with the screen width, and the columns lift where the outer day letters would reach
  the ring. Today's underline under an outer day can still touch the ring on every model,
  including the VA5's approved screens.
- **MIP colours.** A MIP screen has four levels per channel. Two colours collapsed: the session
  orange showed as the pending amber, and the track (0x2A2A2A) showed as black, which hid the
  ring's track and the glance's empty tiles. `apps/glance/palette/mip/ScreenColours.mc`, chosen for
  `fenix7x` in `monkey.jungle`, changes those two (0xFF5500, 0x555555). The others stay distinct.
- **Buttons only.** By reading the delegates: every `onTap` has a button twin (`WeekDelegate`,
  `DayDelegate` and `QuestionDelegate` route it to `onSelect`; the question's Yes and No are also
  in the answer list Start opens; Settings is in the day list). Up and Down are `onPreviousPage`
  and `onNextPage`, as the swipes are. **Not yet driven by buttons in the simulator.**
- **Memory.** The glance's peak is 36.6 KB of its 40 KB budget on all three models; the app's
  is 80.6–81.2 KB.
- `Check-Repo.cmd -MonkeyC`: all checks passed, 99 unit tests on the VA5.

### Part 2: the kit (23 Oct, built without a watch plugged in)

- **Shared USB steps.** `tools/kit/Watch.psm1` holds what `deploy_watch.ps1` did (finding a
  file, moving an old copy aside, copying, checking by hash, the empty log) plus finding any
  Garmin and reading `GarminDevice.xml`. Failures carry their problem number (5–8). Deploy-Watch
  keeps its output and exit codes. **Not yet run against the watch.**
- **Installer.** `Kit.psm1` holds the problem words, the model lookup (part number first, then
  the exact name, so the fenix 7X Pro never passes for the fenix 7X), the unzipped check and
  the report; `test_kit.ps1` tests them (23 tests, in Check-Repo and CI's PowerShell job).
  `install.ps1` is the window; its parts grow with their text, so no line is cut off.
- **Build-Kit** refuses uncommitted changes and a commit that isn't on `origin/main`. `-Draft`
  builds anyway and marks the kit DRAFT, for trying it out. The draft kit is 440 KB. The build
  also refuses any file that isn't one of the kit's, and writes `Install-Tally.cmd` with CRLF
  line endings, which `cmd.exe` needs for its labels.
- **Screens.** `-Show` drew all 13 screens (ready, installing, done, problems 1–10); each
  fits, and each problem has its four parts. `capture_screens.py` saves them for the how-to.
- **Caused for real on this PC (Windows 11):** problem 1 (the `.cmd` alone, without the kit:
  its message box), problem 2 (no watch: it kept looking, and saved one report), problem 9
  (PowerShell missing from the PATH: the `.cmd`'s own text, its report, exit code 9). The first
  real run found a bug, a list of no Garmins counted as one, which problem 10 caught as designed
  (no raw error on screen); fixed.
- `-ReportDir` sends the report somewhere other than the Desktop, for trying failures.
- **Still to do, with the VA5 plugged in:** what `GarminDevice.xml` holds; a first install and
  an update that keeps the week; problem 4 (a copy of `models.json` without the VA5) and
  problem 7 (the cable pulled mid-copy); `Deploy-Watch -Project glance` after the move to the
  module. **And by others:** the Windows warning on a fresh PC, Windows 10, and the tryout by
  someone non-technical. The how-to's line on removing the app is still the assumption from
  Open questions.

### The first friend's try (24 Oct, a DRAFT kit, Windows PC)

- **Windows warning:** "Open File – Security Warning", Unknown Publisher; the friend clicked Run.
- **The installer couldn't run.** The `.cmd` showed problem 9, but under a raw PowerShell error:
  "Cannot invoke method. Method invocation is supported only on core types in this language
  mode" (`MethodInvocationNotSupportedInConstrainedLanguage`). PowerShell was in **Constrained
  Language Mode**, which a school or work policy (AppLocker or WDAC), or Smart App Control, turns
  on. `-ExecutionPolicy Bypass` doesn't lift it, and it blocks everything the installer needs:
  `Add-Type` (WinForms), the `Shell.Application` object that reaches the watch, and static
  methods. The raw text came from `install.ps1`'s `-ReportDir` default,
  `[Environment]::GetFolderPath('Desktop')`, which runs before any `try`. Agreed fix: problem 11
  and the no-raw-errors criterion under Friendly failures, the by-hand route in the how-to
  (24 Oct).
- **Past sessions on install.** On first open, the glance app asked about last week's
  sessions near a tier line, because the rebuild reads 8 days back and last week can still
  change until 5 days after it ends. That's the app, not the kit: moved to the roadmap
  as `install-cutoff`.

### The locked-PC fix (24 Oct)

- **Caused for real.** `powershell -Command "$ExecutionContext.SessionState.LanguageMode =
  'ConstrainedLanguage'; & <script>"` reproduces the friend's error word for word on this PC.
  Under it the old `install.ps1` printed the error and exited 0; the new one exits 11 and
  prints nothing. `test_kit.ps1` now checks this (24 tests).
- **The `.cmd`'s paths, run with a stub `install.ps1` in a copy of the kit.** Exit 11: problem
  11's text, then the `watches` folder and the how-to open. An error thrown: problem 9's text.
  In both, nothing from PowerShell reached the console. The Desktop report held the kit version,
  Windows' version, the language mode and the error, with `C:\Users\%USERNAME%\...` masked.
- **Problem 11's window** (`-Show 11`, `installer-11.png`) has its four parts and fits. The
  how-to's by-hand section was looked at in a browser: four steps with a picture each, and the
  top note links to it.
- `Check-Repo.cmd`: all checks passed. **Not yet:** CI's Linux run of the new test (no `pwsh`
  here), and the friend trying the by-hand route.
