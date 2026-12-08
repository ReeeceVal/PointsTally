# Sharing the app with friends

Research for ROADMAP #042: how to get the glance app onto friends' watches by email or WhatsApp,
with no code and no developer tools, plus a one-page how-to to go with it. Written 12 Oct. Like
[DEVICE_SUPPORT.md](DEVICE_SUPPORT.md), it records options and facts; the choices go into the
#042 spec and [DECISIONS.md](DECISIONS.md) once agreed.

The end state is still the store (#021): it's the only route with no PC, automatic updates and
phone settings. A friends' build is the step before it. It is also the cheapest way to get
what VISION principle 8 asks for, other wrists, and what DEVICE_SUPPORT's recommendation 5
calls "instrumented users".

## What a friend would have to do today

Nothing in the repo is built for someone else's PC. `Deploy-Watch.cmd` builds from source with
the SDK and the developer key, looks for a watch whose name contains `voactive`, and copies one
`.prg` over MTP. What a friend needs is the step after the build: copy a ready-made `.prg` into
`GARMIN\Apps` and unplug. Everything else (finding the watch, MTP not overwriting, checking the
copy) is already solved in `tools/deploy_watch.ps1`.

## Facts that shape every option

| Fact | Source | What it means |
|---|---|---|
| A `.prg` is built for one device (`monkeyc -d vivoactive5`). | docs | One file per watch model. A friend with a Forerunner 255 needs a Forerunner 255 build. |
| The VA5, like most current watches, mounts over **MTP**, with no drive letter. | measured (AGENTS.md) | There's no path for a friend to choose. An installer has to find the watch itself, which `deploy_watch.ps1` already does. |
| Windows Explorer can copy into an MTP device by drag and drop. macOS can't without a third-party MTP app (OpenMTP, Android File Transfer). | docs, forum | Drag and drop is the universal fallback on Windows only. Mac friends need an extra download. |
| There's no supported way to sideload a `.prg` from a phone. | forum | Every option except the store needs a PC. |
| Store **beta** apps can be downloaded only by the account that uploaded them. Developers share betas by emailing the `.prg` to sideload. | forum ([1], [2]) | There's no private store channel for friends. |
| Sideloaded apps get no phone settings. | measured (AGENTS.md) | Friends set the goal and birth date on the watch, from the app's Settings. |
| Gmail and Outlook block `.exe`, `.cmd`, `.bat` and `.ps1` attachments, even inside a zip. Windows marks downloaded files, so SmartScreen warns on unsigned scripts and programs. | docs | An installer can't go as an email attachment. Send a download link, and warn about the SmartScreen prompt in the how-to. |
| An update built with the same app ID and developer key keeps the app's data. | measured (every `Deploy-Watch` run keeps the week) | Friends' builds are signed with the key outside the repo, never a new one, so updates are safe. The key itself is never sent. |

[1]: https://forums.garmin.com/developer/connect-iq/f/discussion/323796/is-it-possible-to-share-a-beta-app-for-testing-to-multiple-accounts-or-people/1570635
[2]: https://forums.garmin.com/developer/connect-iq/f/discussion/3643/beta-testing-uploaded-app/40554

## Options

### A. A drag-and-drop kit (no installer)

A zip with one folder per supported watch (`vivoactive 5\Tally.prg`, …), the how-to as a PDF,
and a short disclaimer. The friend opens the watch in File Explorer and drags the file into
`GARMIN\Apps`.

- **For:** almost no work, nothing executable, so it goes by email and WhatsApp as is. Works on
  a Mac with OpenMTP.
- **Against:** the friend has to find `GARMIN\Apps` and pick the right model folder. Nothing
  checks the copy. A second copy of an uninstalled `.prg` fails silently, because MTP won't
  overwrite.

### B. A Windows one-click installer (recommended)

`Install-Tally.cmd` plus a script cut down from `deploy_watch.ps1`, with the `.prg` files
beside it, in one zip:

1. Waits for a Garmin watch to appear (any name, not just `voactive`) and reads its model from
   the device name.
2. Picks the matching `.prg`, or says plainly "this watch isn't supported yet" and lists the
   ones that are.
3. Moves aside an uninstalled copy, copies, reads it back and compares hashes (all as
   `deploy_watch.ps1` does today, minus the build).
4. Optionally creates the empty log file, so a friend can send a log back for the wear test.
5. Ends with one line: "Done. Unplug the watch now."

A small window with one **Install** button (WinForms, from the same script) suits "click go"
better than a console, at little cost. Signing it or wrapping it as an `.exe` isn't worth it:
the SmartScreen prompt stays either way without a paid certificate.

- **For:** the friend's steps are plug in, double-click, unplug. It catches the wrong-model and
  half-copied cases that option A misses. Option A's zip comes along as the fallback, for Mac.
- **Against:** Windows only. It can't go as an email attachment, so it needs a download link
  (a cloud-drive share now, a GitHub release once the repo is public, #023). SmartScreen
  shows "Windows protected your PC" on first run, and the how-to has to walk through "More
  info → Run anyway".

### C. The Connect IQ store (#021)

Install from the Connect IQ phone app, with updates and phone settings. It's the real answer,
and it's already planned. It needs #023 (licence, disclaimer, README), store review and
screenshots. It is not quick, and neither store beta nor a gated public listing makes a
private channel: a beta is for the uploader only, and a listing with an unlock code is still a
public listing, so it must pass review anyway.

### Not worth pursuing

- **A web page that installs over USB (WebUSB).** Browsers can't talk MTP to a watch reliably;
  far more work than B for less.
- **A shared developer account for testers.** It exposes each friend's device activity to that
  account.

## Recommendation

**Chosen 12 Oct: B first, with A inside it.** One zip: the Windows installer, the `.prg` folder
per model for Mac and anyone else, and a one-page how-to. Every failure must be **friendly
enough for a non-technical friend to describe** (next section). Start with the **watch models
your friends actually own**, not all of tier A: ask them first, then build and look at only
those (#022's per-device work, limited to that list). Keep #021 as the destination; the same
per-model builds and how-to feed the store listing later.

## Friendly failures

The friend can't debug, but they can tell you what they saw. So every failure is designed to be
**read out over WhatsApp**, and the fix is usually something they can try themselves first.

**Every failure screen has the same four parts:**

1. **A plain headline** saying what went wrong in the friend's terms ("I can't see your watch"),
   never in ours (no "MTP", "device", "exception", "path").
2. **One to three things to try**, in order, each one a physical action ("Unplug the watch and
   plug it back in").
3. **A problem number**, large: "Problem 2". Short enough to text, and it tells you which branch
   failed without a screenshot.
4. **"Still stuck? Send me a photo of this window"**, and a report saved to the Desktop as
   `Tally install report.txt` that they can attach. The report holds the problem number, the
   step, the Windows version, the device names Windows could see, the watch model read, the
   kit version, and the raw error. Technical detail goes in the report only, never on screen.

The window never closes by itself on a failure, never shows a PowerShell error, and offers
**Try again** on every screen. Where waiting fixes it (no watch yet), it keeps looking and
carries on by itself once the watch appears.

### The failures it handles

| # | What happened | Headline | What to try |
|---|---|---|---|
| 1 | Run from inside the zip, or files missing beside it | "The files weren't unzipped first" | Right-click the zip → Extract All, then open the new folder and double-click `Install-Tally` there. |
| 2 | No Garmin watch among the PC's devices | "I can't see your watch" | Wake the watch by pressing a button. Plug it straight into the PC, not a hub or screen. Use the cable that came with the watch: some cables only charge. Close Garmin Express if it's open. Also lists what Windows *can* see ("I can see: iPhone"), which tells you if it's the cable. Keeps looking while shown. |
| 3 | More than one Garmin device plugged in | "I can see more than one Garmin" | Unplug everything except the watch. |
| 4 | Watch model not in the kit | "Your watch isn't supported yet" | Shows the model it read ("Forerunner 255"), so the friend can send you exactly that. Nothing is copied. |
| 5 | Watch seen, but its storage or `GARMIN\Apps` can't be opened | "Your watch is plugged in, but I can't open it" | Unplug, wait 10 seconds, plug back in. Close Garmin Express. Restart the watch. |
| 6 | An earlier, uninstalled copy can't be moved aside | "An older copy is stuck on the watch" | Unplug, let the watch install it, plug in and try again. |
| 7 | The copy never arrives (unplugged mid-copy, watch full) | "The copy didn't finish" | Keep the watch plugged in until it says Done. If it happens again, the watch may be full: delete some music, then try again. |
| 8 | The copy arrives but doesn't match | "The copy came out damaged" | Try again; if it repeats, try another cable or USB port. |
| 9 | Windows won't run the installer (PowerShell blocked, often on work laptops) | Shown by `Install-Tally.cmd` itself, in plain text: "Windows won't let this run on this PC" | Use a home PC, or follow the manual steps (option A) in the how-to. |
| 10 | Anything else | "Something unexpected happened" | Try again once, then send the photo and the report. |
| 11 | The PC is locked: PowerShell runs in Constrained Language Mode (a school's or employer's policy, or Smart App Control), so nothing can reach the watch. Found on the first friend's try, 24 Oct | Shown by `Install-Tally.cmd` itself, in plain text: "This PC is locked by whoever looks after it" | Copy by hand: it opens the how-to and the kit's `watches` folder. Or a home PC. How to tell a school or work PC: Settings, Accounts, Access work or school. |

Each row is an acceptance test for the #042 spec: fake the condition, check the screen.

### After the installer, and for the manual route

Some failures happen on the watch or outside the installer, so the how-to ends with a short
**"If something goes wrong"** list in the same style, each with a letter so it can't be
confused with the installer's numbers:

| | What the friend sees | What to try / what to send |
|---|---|---|
| A | Tally isn't on the watch a few minutes after unplugging | Restart the watch. Still missing: send the watch model, from its About screen in Settings. Usually the wrong model's file. |
| B | Tally shows no sessions after a workout | Wait 5 minutes and open it again. Still nothing: send a photo of the Tally screen. |
| C | (Manual route) The Mac doesn't show the watch | Install OpenMTP and open it with the watch plugged in; Finder can't see Garmin watches. |
| D | (Manual route) There's no `GARMIN` or `Apps` folder | Open the watch's *Internal Storage* first; the folders are inside it. Send a screenshot if not. |
| E | (Manual route) "A file with this name already exists" | Delete the `Tally.prg` already in `Apps`, then copy again. |

## Draft how-to (one page, with a screenshot per step)

> **Tally, for your Garmin watch.** Not affiliated with the wellness rewards programme or with
> Garmin. It estimates your weekly points from the programme's published rules; the official
> app is always right. Windows PC needed.
>
> 1. **Download** the zip from the link and unzip it (right-click → Extract All).
> 2. **Plug your watch in** with its charging cable and wait about 10 seconds.
> 3. **Double-click `Install-Tally`.** If Windows says "Windows protected your PC", click
>    *More info*, then *Run anyway*.
> 4. **Click Install.** Wait for "Done. Unplug the watch now." If anything goes wrong, the
>    window says what to try and gives a **problem number**: send me that number, or a photo of
>    the window.
> 5. **Unplug the watch.** It installs the app by itself, which takes up to a minute.
> 6. **Add it to your glances:** swipe up from the watch face, scroll to the end, *Edit* →
>    add *Tally*.
> 7. **Set it up:** open Tally → Settings → set your weekly goal to the one in the official
>    app, and your birth date (it sets your max heart rate).
> 8. **Check it:** after your next workout, open Tally. The session appears within a few
>    minutes. Compare the week with the official app after 2 days, as that one lags.
>
> **Mac:** install OpenMTP, open the watch, and drag the `Tally.prg` from your watch's folder
> into `GARMIN/Apps`, then carry on from step 5.
>
> **Updating:** do the same again with the new zip. Your points so far are kept.
>
> **If something goes wrong:** the A–E list from the section above, one line each.

Step 6 differs by model: the how-to needs one line per supported watch, checked in the
simulator.

## Is the app close?

For a friend with a **Vivoactive 5**, close. The glance app has run on the VA5 since 1 Oct
and matched the official tally exactly for both weeks compared (#008). What's missing is
packaging and a few things a stranger hits that the author never does:

| Gap | Why it matters for a friend | Where it goes |
|---|---|---|
| The installer, its friendly failures, the per-model zip and the how-to | The whole point. | **#042** |
| Silent loss with no log | A friend has no PC check. VISION principle 3 says the app owes them a signal when it isn't watching or isn't sure. | **#032 part B** (the health screen) |
| First-run setup | The goal defaults to 600 but each member's goal differs (#035), and the birth date falls back to the Garmin profile's birth year. The how-to covers it; a first-open prompt would be better. | #042 (the how-to), maybe a small first-run nudge |
| Ages outside 18–64 | Wrong tiers, silently. | #012, or the how-to says 18–64 only for now |
| Other watch models: the Forerunner 165 and the fenix 7X Sapphire Solar (12 Oct) | Builds, but layout, button-only input and HR history are unchecked off the VA5. The FR165 is near the VA5; the fenix 7X's glance is under half the height, on a MIP screen. | #042's supported-watches criteria (#022, limited to those); #041's screenshots make it cheap |
| An unaffiliated, no-warranty note | Sharing is distribution, even privately. | The how-to and the zip; the full version is #023 |
| The log file name | `Deploy-Watch -Project glance` creates `TALLY.TXT`, but the VA5 logs to `ReconSpike.TXT` for an app first installed under that name. A friend's first install is `Tally.prg`, so theirs should be `TALLY.TXT`; still unconfirmed on a friend's watch (the kit is dormant). `docs/CHANNELS.md` has every build's log name. | #032 |
| The data field | Being cut down (#033); not needed for the week. | Leave it out of the friends' kit until #033 is done. |

**Suggested order:** finish **#032** (part A, then part B: the health screen is the one gap
that's about correctness, not convenience), then **#042** for the friends' models, with
**#022** limited to those models. #041 helps with the per-model look. #040 and #033 aren't
needed for friends.
