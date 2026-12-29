---
name: nina-phd2
description: Run, watch and troubleshoot a deep-sky imaging night with N.I.N.A. (Nighttime Imaging 'N' Astronomy) and PHD2 on Windows, optionally talking to the mount through ASCOM or OnStep. Use it whenever the user mentions NINA, PHD2, autoguiding, guiding RMS, a lost guide star, a meridian flip, dithering, calibration, plate-solve centring, soft or trailed subs, OnStep, or asks things like "how is the night going", "why is my guiding bad", "watch the rig while I sleep", "which subs should I delete", "image M31 until 4" or "shut down the telescope", even if they don't name the programs.
---

# NINA and PHD2

Two local interfaces do the work, and the scripts here wrap both:

- **NINA**: the Advanced API plugin, HTTP on port 1888. Endpoints: [references/nina-api.md](references/nina-api.md).
- **PHD2**: its event server, TCP port 4400. Methods and events: [references/phd2-api.md](references/phd2-api.md).
- **ASCOM / OnStep** (optional): only for what NINA can't show. Read [references/ascom-onstep.md](references/ascom-onstep.md) before using it.

The scripts are for Windows PowerShell 5.1. Run them with their full path: `& "<this skill's folder>\scripts\status.ps1"`. If scripts are blocked by policy, use `powershell -NoProfile -ExecutionPolicy Bypass -File <path>` for that one call instead of changing the computer's setting.

## First use on a computer

Run `setup.ps1`. It reads the equipment, filters, image scale and folders and lists what is missing. Show the user the result, then run `setup.ps1 -Write` to save it to `%USERPROFILE%\.nina-phd2\rig.json`. Then ask the user what software can't see, and keep the answers in your notes for this rig:

- What drives the mount: worm gear, strain wave (harmonic) or friction? Any encoders? This decides what a guiding pattern means.
- Trees or buildings, and how high in each direction?
- Is there a roof, dome or lens cap that must be opened by hand?
- Do they use the Advanced Sequencer or the simple one? Only the Advanced one can be started or stopped through the API.

## Rules, and why

A telescope is a heavy machine that moves in the dark, often with nobody next to it. A wrong slew can wrap cables or hit the pier, and a mistake at 2 am costs the whole night.

- **Moving hardware needs the user's yes**: slew, park, unpark, home, sync, cover, roof, dome, rotator. A yes covers the thing they agreed to, not the next one. "Shut down when M31 is done" is a yes for that shutdown. `nina.ps1` refuses such calls without `-UserSaidYes`; pass that switch only when it is true.
- **Exception: stopping.** If the mount is moving and something is wrong, `nina.ps1 'equipment/mount/slew/stop'` needs no permission. Say afterwards what you stopped.
- **Never unpark, slew or open anything if you can't tell whether the roof or cover is out of the way.** NINA doesn't know about a roof you roll off by hand.
- **Don't disturb a running sequence without a reason.** Autofocus, recalibrating and centring all ruin the sub in progress. Reading is always fine.
- **Change one thing at a time** and measure before and after. The sky changes by itself, so two changes at once teach nothing.
- **Say what you read, with numbers**, in local time. "RA 0.52 arcsec over 30 min" helps; "guiding looks good" does not. If a check failed, say so.
- These scripts are helpers, **not a safety system**. Rain, power cuts and collisions need their own protection.

## Scripts

| Script | What it does | Changes anything? |
|---|---|---|
| `setup.ps1 [-Write]` | Finds NINA, PHD2 and folders; lists what is missing | Only its own settings file |
| `status.ps1` | Everything at a glance. **Start every check with this** | No |
| `nightwatch.ps1 -Until 05:30` | Runs until something is wrong, then exits with one line saying what | No |
| `safetynet.ps1` | Stops PHD2 if the mount stops tracking or the star stays lost | Stops PHD2 |
| `flipwatch.ps1` | Waits for the meridian flip to finish, or reports what NINA logged | No |
| `guidereport.ps1 -LastMin 30` | Guiding figures and a verdict: what to change, or nothing | No |
| `guidestar.ps1` | Guide-star brightness over time: cloud, dew, obstruction | No |
| `waitstar.ps1` | Exits when a lost guide star is back | No |
| `recalibrate.ps1` | Forces a PHD2 calibration, now or once a target comes up | Guiding, current sub |
| `imagetarget.ps1 ... -CheckOnly` | Images one target without a sequencer. Drop `-CheckOnly` to run it | Moves the mount |
| `contactsheet.ps1 -Dir D -Out X.png` | Labelled thumbnails of a folder of FITS subs | No |
| `endnight.ps1` | Stop guiding, park, close cover, warm camera | Moves the mount |
| `warmcamera.ps1` | Warms the camera and checks that it stays warm | Camera cooler |
| `nina.ps1 'path?query'` | Any other NINA call | Depends; risky ones need `-UserSaidYes` |
| `phd.ps1 -Calls 'method\|[params]'` | Any other PHD2 call | Depends |
| `ascom.ps1` | Reads the mount through its ASCOM driver | No |

Watching scripts and long jobs (`nightwatch`, `safetynet`, `flipwatch`, `imagetarget`, `endnight`, `warmcamera`) belong in the background: their exit is the signal. Each script's header explains its options and exit codes.

## Watching a night

1. `status.ps1`. Check that the camera is cold, the cover open, tracking sidereal, PHD2 guiding, and subs arriving with a steady HFR and star count.
2. Start `nightwatch.ps1 -Until <time>` in the background. Start `safetynet.ps1` as well while PHD2 guides.
3. Every 20 to 30 minutes, or when a watcher exits: `status.ps1`, then `guidereport.ps1 -LastMin 30`.
4. About 10 minutes before `flipIn` reaches zero, start `flipwatch.ps1`. After the flip, start `safetynet.ps1` again, because it ends at every slew.
5. Keep a list of bad subs as you go (time, filter, reason): clouds, trailing, slews, autofocus, the target behind a tree. Offer it at the end. Never delete images yourself unless the user asks for those files.
6. In the summary give targets, subs per filter, guiding RMS, the best and worst HFR, what went wrong, and the bad subs.

Two things to expect: autofocus shakes guiding for a minute or two, and NINA stops guiding by itself before slews and flips. Neither is a fault.

## When something is wrong

Read [references/troubleshooting.md](references/troubleshooting.md) for: star lost, bad guiding, soft or trailed subs, a flip that failed, centring that never converges, a device that dropped out, autofocus failures, a park that stops short, a cooler that misbehaves.

For anything about guiding settings, read [references/guiding.md](references/guiding.md) first. The short version: run `guidereport.ps1`, follow the verdict, change one setting by one step, and run it again with `-Since <time of the change>` after ten minutes. "Nothing to tune" is a common and correct answer.

## Imaging one target without a sequencer

NINA's sequencer is the better tool: it handles flips, refocusing and safety. Use `imagetarget.ps1` when the sequencer can't be reached, or for a short extra target.

1. Be sure no sequence is running or queued; it would take the mount back.
2. Look up the target's J2000 coordinates in **degrees** (hours x 15). Check that it stays above the trees and doesn't cross the meridian before the stop time: the script does not flip.
3. Run it with `-CheckOnly`, show the user the plan, and get a yes.
4. Run it in the background. It stops by itself at `-StopAt`, at the altitude limit, or on trouble. It leaves the mount tracking, so agree beforehand on what happens afterwards.

## Shutting down

Once the user has said to shut down: `endnight.ps1`, with `-StopSequence` if the Advanced Sequencer is still running. The order matters, and the script keeps it: PHD2 fully stopped, park, cover, then warm the camera. It leaves the cover open if the park failed. Afterwards report whether the mount says it is parked, and remind the user of what they must do by hand, such as the roof.

NINA's sequencer can do its own end-of-night steps (park, warm). Look at what it has done before you repeat it.
