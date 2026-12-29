# Guiding: reading it and changing it

## What is good enough?

Compare the guiding RMS with the **imaging** camera's scale, not with somebody else's number. Under half an imaging pixel per axis, guiding no longer decides how sharp the stars are. `setup.ps1` works that out and stores it as `goodRmsArcsec`. RA and Dec being about equal matters as well: unequal errors make oval stars.

If the subs are round and sharp, leave guiding alone, whatever the graph looks like.

## Reading guidereport.ps1

| Figure | Meaning |
|---|---|
| RMS RA / Dec | Size of the error, in arcseconds |
| RA/Dec | About 1: the air. Well above 1: something in the RA axis |
| step noise | Frame-to-frame jitter: mostly seeing. Guiding can't remove it |
| lag-1 | How much one error predicts the next. Near 0: noise. Above 0.5: slow drift that PHD2 isn't catching. Below -0.2: over-correcting |
| changes direction | How often the RA pulses reverse. A high share together with step noise close to the RMS: PHD2 is chasing the air |
| to one side | Share of RA pulses in one direction. A steady bias is normal when the axis is slightly out of balance |

## Verdict to action

Make one change, note the old value, wait ten minutes, then run `guidereport.ps1 -Since HH:mm`. If it didn't help, put the old value back.

| Verdict | Do this |
|---|---|
| GOOD, SEEING, LOW, MIXED | Nothing. Say so |
| RA DRIFTS | Raise RA aggressiveness by about a tenth. If it is already near its top, stop: the cause is mechanical or alignment |
| RA OVER-CORRECTS | Lower RA aggressiveness by about a tenth |
| RA CHASES SEEING | Exposure to 2-3 s (`set_exposure`), then a larger RA minimum move |
| DEC DRIFTS | Look at polar alignment first (PHD2's Drift Align or Guiding Assistant, NINA's Three Point Polar Alignment), then Dec minimum move, then Dec backlash |
| RA FAR WORSE THAN DEC | Check the tracking rate (`status.ps1` must say sidereal), balance, clutches and cables. Then see the mount type below |
| JUMPS | Mechanical. Ask about wind, cables, or something touching the mount |
| STAR LOST | `guidestar.ps1`: sudden = cloud or obstruction, slow = dew or a sinking target |

**PHD2's own Guiding Assistant** (Tools menu, 5-10 minutes on the present target, no corrections during that time) suggests minimum moves and measures Dec backlash and polar alignment error. It is the better answer for a new setup. Only the user can run it, in PHD2's window.

## Mount type changes the diagnosis

- **Worm gear**: expect periodic error, a repeating RA wave of some minutes. Predictive PEC, or the mount's own PEC, handles it better than more aggressiveness. Backlash shows in Dec. Balancing slightly east-heavy keeps the RA gears in contact.
- **Strain wave (harmonic)**: large, fast periodic error and no backlash. Needs short exposures, about 0.5-1.5 s, and firm guiding, so the advice of 2-3 s exposures does not apply.
- **Friction drive**: no gears, so no backlash and no worm period. Jumps mean slip. Look at grip, balance and cable drag. On one friction-drive mount, tightening the RA drive took RA from 1.2 to 0.5 arcsec after a night of changing PHD2 settings had done nothing measurable.
- **Encoders on the axis**: guide gently, with long exposures, or not at all.

## Calibration

- Calibrate within about 20 degrees of the celestial equator, near the meridian and well up. PHD2 then adjusts for other declinations by itself, except very near the pole.
- With a mount that reports its position through ASCOM, one good calibration serves both pier sides and all targets. A new one is needed when the guide camera has been turned or refitted, or after a poor one. **Recalibrating at every target is not needed**, and doing it near the pole makes things worse.
- A calibration can take longer than NINA waits for guiding to start. If NINA gives up at the first target, calibrate before starting the sequence.
- Usual reasons for failure: a star near the edge, cloud, a clutch that is loose, Dec backlash, or a wrong focal length in PHD2.

## Showing that a change helped

Conditions drift by more than most settings are worth. For anything finer than an obvious fix, alternate the two settings in 15-20 minute blocks on **the same target**, at least twice each, and compare. A before/after across a target change or a flip shows nothing.
