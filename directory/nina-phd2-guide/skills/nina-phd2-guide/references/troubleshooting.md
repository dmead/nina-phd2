# Troubleshooting

Start with the first look from the skill and the last errors in NINA's log ([nina-api.md](nina-api.md)). Ask the user before any step that moves something or changes a setting. Collected over months of nights on one rig, so check a cause before acting on it.

## Contents
Star lost - Bad guiding - Soft or trailed subs - Meridian flip - Centring - Slew refused - A device dropped out - Autofocus - Park stops short - Cooler - The sequence runs on

## The guide star is lost
1. Look at `StarMass` in the guide log over the last hour. Sudden collapse: cloud, tree or roof edge. Slow fall over an hour: dew, haze or a sinking target.
2. Cloud: stop PHD2 (`stop_capture`) if the star stays lost, since guiding on nothing pushes the mount around on noise. Start guiding again when a star has been steady for 30 s with PHD2 looping.
3. Never recalibrate through cloud.
4. A frame of pure noise with no stars at all: lens cap, flip mirror in the wrong position, or the guide scope far out of focus. Ask the user to look.

## Guiding got worse
Measure it as in [guiding.md](guiding.md). Before touching settings, rule out:
- **The wrong tracking rate.** After the Moon or planets, a mount can stay on the lunar or solar rate. The signs come all at once: a steady RA offset, pulses in one direction only, centring that lands and then drifts off, settling that times out. Fix with `equipment/mount/tracking?mode=0`.
- **A guide exposure left at a few milliseconds** after planetary work. PHD2 then chases the air and the subs trail, though its own graph may look calm.
- A recent autofocus: wait two minutes.

## Subs are soft or trailed
- HFR rising slowly over hours, round stars: focus drift with temperature. Refocus, and set a temperature or HFR trigger.
- HFR jumped at one sub, stars all stretched the same way: wind, a cable, or guiding stopped. Compare the time with the guide log.
- Fewer stars and a brighter background, HFR about the same: cloud, haze, or a low target.
- Stars stretched although guiding was good: the guide scope moves against the main scope (flexure), or exposures are too long for it. Tilt or spacing if only the corners suffer.
- After an autofocus started through the API, check the image size: the camera can be left at 2x2 binning.

## The meridian flip failed or never came
- `equipment/mount/info`: pier side, tracking, time to flip. `application/logs` with `lineCount=100`, `level=WARNING` shows NINA's side.
- Never came: the flip is switched off in the active profile, or the sequence has no flip trigger, or the profile was switched after the sequence was loaded.
- The mount stopped before the flip: its own meridian limit is earlier than NINA's flip time. The mount's limit must lie beyond NINA's "minutes after meridian".
- Flipped, but guiding ran away: PHD2's Dec output needs reversing after a flip on some mounts (Brain > Guiding > "Reverse Dec output after meridian flip"), or the mount doesn't report its pier side.
- If the mount stands still past the meridian, the target is lost for now but nothing is broken. Tell the user before moving it.

## Centring fails or never converges
- Every solve fails: cap or cover closed, cloud, far out of focus, too short an exposure, or a wrong focal length or pixel size in the profile.
- Solves succeed but the position doesn't improve: the mount isn't really moving. Ask about clutches or a drive lock. A mount without encoders counts motor steps and reports success either way.
- Solves succeed within an arcminute or so and drift off again: wrong tracking rate.
- After power loss or a slipped clutch the mount no longer knows where it points. Solve and sync, or home it, before any long slew. **Until then its altitude and limits mean nothing**, so moves are not safe. Get the user to look.

## The mount refuses a slew ("outside limits")
The target is below the horizon limit, too near the zenith, or past the meridian limit. Some controllers keep refusing everything until the error is cleared. For OnStep see [ascom-onstep.md](ascom-onstep.md).

## A device dropped out
- One device: `equipment/<device>/disconnect`, then `connect`. Settings can reset on reconnecting: check that the cooler is on, and the binning.
- Several at once: a USB hub or its power supply. Software can't fix that. Ask the user to check the hub, then reconnect.
- It comes back after replugging only: suspect the cable, or Windows USB power saving.
- Check which COM port each driver expects before trying ports at random; a wrong guess stays saved.

## Autofocus fails or gives a poor result
- Too few stars: a longer autofocus exposure or a broadband filter. Narrowband filters need far longer.
- A curve with one arm only: the starting point was too far off. Run it again from the new position.
- A flat or jagged curve: cloud, wind, or steps that are too small. The outer points should show stars two to three times larger than the best one.
- Positions that keep landing on one side of the true focus: focuser backlash. Set the compensation in NINA (overshoot is the usual method).

## Park stops short
PHD2 was still looping or guiding. Pulses during a slew can end it early on some mounts, with no error. `stop_capture`, **not** `set_paused`, then park again.

## The cooler
- At 100 % power and not reaching the target: pick a set point the camera can hold at 60-80 % and take new darks for it.
- Off after a reconnect, or after another program used the camera: switch it on again and list the subs taken warm.
- One camera went back to its old temperature by itself after NINA had switched the cooler off. Look again ten minutes after the warm-up. If it is cold again, `equipment/camera/cool` with `temperature=15`, `minutes=10` switches the cooler back on at a warm set point; after that, only the camera's 12 V switch turns it off.

## The sequence runs on into daylight
The simple sequencer can't be stopped through the API; the user must press stop in NINA. The Advanced Sequencer: `sequence/stop`. Prevent it with an altitude or time condition on the target.
