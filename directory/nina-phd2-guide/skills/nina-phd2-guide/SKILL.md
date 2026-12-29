---
name: nina-phd2-guide
description: Check, troubleshoot and tune a deep-sky imaging night with N.I.N.A. (Nighttime Imaging 'N' Astronomy) and PHD2 on Windows, optionally reading the mount through ASCOM or OnStep. Use it whenever the user mentions NINA, PHD2, autoguiding, guiding RMS, a lost guide star, a meridian flip, dithering, calibration, plate-solve centring, soft or trailed subs, or OnStep, or asks things like "how is the night going", "why is my guiding bad", "which subs should I delete" or "shut down the telescope", even if they don't name the programs.
---

# NINA and PHD2

Two local interfaces do the work:

- **NINA**: the Advanced API plugin, HTTP on port 1888. Endpoints: [references/nina-api.md](references/nina-api.md).
- **PHD2**: its event server, TCP port 4400. Methods and events: [references/phd2-api.md](references/phd2-api.md).
- **ASCOM / OnStep** (optional): only for what NINA can't show. Read [references/ascom-onstep.md](references/ascom-onstep.md) before using it.

This skill holds no ready-made commands. It says what to read and what the answer means. Write the calls yourself, keep them short enough for the user to check, and use only these local interfaces.

## Rules, and why

A telescope is a heavy machine that moves in the dark, often with nobody next to it. A wrong slew can wrap cables or hit the pier, and a mistake at 2 am costs the whole night.

- **Moving hardware needs the user's yes**: slew, park, unpark, home, sync, cover, roof, dome, rotator. So does anything that disturbs imaging or changes a setting. A yes covers the thing they agreed to, not the next one. NINA's API moves things on a plain GET request, so look up every path before you call it.
- **Exception: stopping.** If the mount is moving and something is wrong, call `equipment/mount/slew/stop` at once and say afterwards what you stopped.
- **Never unpark, slew or open anything if you can't tell whether the roof or cover is out of the way.** NINA doesn't know about a roof that is rolled off by hand.
- **Don't disturb a running sequence without a reason.** Autofocus, recalibrating and centring all ruin the sub in progress. Reading is always fine.
- **Change one thing at a time** and measure before and after. The sky changes by itself, so two changes at once teach nothing.
- **Say what you read, with numbers**, in local time. "RA 0.52 arcsec over 30 min" helps; "guiding looks good" does not. If a check failed, say so.

## First time on a computer

Read `equipment/info` and `profile/show?active=true` from NINA, and `get_app_state` and `get_pixel_scale` from PHD2. Tell the user what is connected and what is missing. Then ask what software can't see:

- What drives the mount: worm gear, strain wave (harmonic) or friction? Any encoders? This decides what a guiding pattern means.
- Trees or buildings, and how high in each direction?
- Is there a roof, dome or lens cap that must be opened by hand?
- Do they use the Advanced Sequencer or the simple one? Only the Advanced one can be started or stopped through the API.

## The first look, every time

Read these from NINA. The data is under `Response` in each reply. Allow about 10 seconds per call.

| Read | Values to report |
|---|---|
| `equipment/info`, the `Camera` part | `Connected`, `CameraState`, `IsExposing`, `Temperature`, `TemperatureSetPoint`, `CoolerOn`, `CoolerPower`, `BinX` |
| `equipment/info`, the `Mount` part | `Connected`, `Altitude`, `SideOfPier`, `TrackingEnabled`, `TrackingMode`, `Slewing`, `AtPark`, `TimeToMeridianFlipString` |
| `equipment/info`, the `FlatDevice` part | `Connected`, `CoverState` |
| `image-history?all=true`, the last four entries | `Date`, `Filter`, `ExposureTime`, `HFR`, `Stars`, `Median`, `RmsText` |

Then ask PHD2 for its state, as described in [references/phd2-api.md](references/phd2-api.md).

What you want to see: camera at its set point with cooler power below about 80 %, cover open, tracking on and sidereal, PHD2 `Guiding`, and new subs with a steady HFR and star count.

## Following a night

Do the first look every 15 to 30 minutes, and measure guiding over the same time ([references/guiding.md](references/guiding.md)). Tell the user when you see one of these:

| Sign | Likely cause |
|---|---|
| HFR more than 1.4 times the best recent sub of the same filter and exposure | Focus, wind, trailing |
| Fewer than half the stars of the best recent sub of the same filter and exposure | Cloud, dew, an obstruction |
| Guiding RMS well above normal in three subs in a row | See [references/guiding.md](references/guiding.md) |
| No exposure running for 8 minutes | The sequence stopped, or it is waiting for something |
| Mount not tracking in two checks in a row | A limit, a flip that failed, a park |
| PHD2 not `Guiding` for 90 seconds | Lost star, or NINA stopped it for a slew |
| A new ERROR line in NINA's log | Read the line, then [references/troubleshooting.md](references/troubleshooting.md) |

Around the meridian flip, look a few minutes before `TimeToMeridianFlipString` reaches zero and again about ten minutes after. The pier side should have changed, with PHD2 guiding again and a new sub running.

Autofocus shakes guiding for a minute or two, and NINA stops guiding by itself before slews and flips. Neither is a fault.

You see only the moment you look, so say when you will look again, and don't promise to catch things in between. If the user will be asleep, tell them that this doesn't replace a safety monitor.

Keep a list of bad subs as you go (time, filter, reason). Never delete images unless the user asks for those files. In the summary give targets, subs per filter, guiding RMS, best and worst HFR, what went wrong, and the bad subs.

## When something is wrong

Read [references/troubleshooting.md](references/troubleshooting.md) for: star lost, bad guiding, soft or trailed subs, a flip that failed, centring that never converges, a device that dropped out, autofocus failures, a park that stops short, a cooler that misbehaves.

For guiding settings, read [references/guiding.md](references/guiding.md) first. "Nothing to tune" is a common and correct answer.

## Shutting down

Only when the user has said so. The order matters. After each step, read the state and go on only when it is right.

1. **No exposure running.** `IsExposing` must be false. If the Advanced Sequencer is running, `sequence/stop`. The simple sequencer can't be stopped through the API; the user presses stop in NINA.
2. **PHD2 fully stopped**: `stop_capture`, then `get_app_state` says `Stopped`. A paused PHD2 keeps looping, and on some mounts that can end a park early without any error.
3. **Park**: `equipment/mount/park`, then read `equipment/mount/info` until `Slewing` is false and `AtPark` is true. If it stopped short, try once more. If it still isn't parked, leave the cover open and tell the user.
4. **Cover**, if there is one: `equipment/flatdevice/set-cover?closed=true`, then check that `CoverState` is `Closed`.
5. **Camera**: `equipment/camera/warm?minutes=10`. Look again when it should be warm, and ten minutes later, to see that it stayed warm with the cooler off.

Afterwards say what the mount and camera report, and remind the user of what they must do by hand, such as the roof. NINA's sequencer can do its own end-of-night steps, so look at what it has done before you repeat it.
