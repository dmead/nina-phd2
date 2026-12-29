# Guiding: reading it and changing it

## What is good enough?

Compare the guiding RMS with the **imaging** camera's scale, not with somebody else's number. Under half an imaging pixel per axis, guiding no longer decides how sharp the stars are. The imaging scale in arcsec per pixel is 206.265 x pixel size in microns / focal length in mm; NINA's profile has both. RA and Dec being about equal matters as well: unequal errors make oval stars.

If the subs are round and sharp, leave guiding alone, whatever the graph looks like.

## Measuring it

PHD2's newest guide log has one line per frame, with the raw error in pixels. This takes about the last half hour at 2-second exposures:

```powershell
$log = Get-ChildItem "$([Environment]::GetFolderPath('MyDocuments'))\PHD2\PHD2_GuideLog_*.txt" | Sort-Object LastWriteTime | Select-Object -Last 1
$scale = [double](Select-String $log.FullName -Pattern 'Pixel scale = ([\d.]+)' | Select-Object -Last 1).Matches[0].Groups[1].Value
$rows = @(Get-Content $log.FullName -Tail 800 | Where-Object { $_ -match '^\d+,[\d.]+,"Mount"' } | ForEach-Object { , ($_ -split ',') })
$ra = @($rows | ForEach-Object { [double]$_[5] }); $de = @($rows | ForEach-Object { [double]$_[6] })
$rms = { param($a) [math]::Sqrt(($a | ForEach-Object { $_ * $_ } | Measure-Object -Average).Average) }
$lag = { param($a) $m = ($a | Measure-Object -Average).Average; $n = 0; $d = 0; for ($i = 0; $i -lt $a.Count; $i++) { $d += [math]::Pow($a[$i] - $m, 2); if ($i) { $n += ($a[$i] - $m) * ($a[$i - 1] - $m) } }; $n / $d }
'{0} frames: RA {1:N2} Dec {2:N2} arcsec, lag-1 RA {3:N2} Dec {4:N2}' -f $rows.Count, ((& $rms $ra) * $scale), ((& $rms $de) * $scale), (& $lag $ra), (& $lag $de)
```

Before you trust the figures, look at the lines themselves. "Guiding Begins" within them means that two targets are mixed. Leave out the time between "Settling started" and "Settling complete" after a dither, and minutes with an autofocus. Lines with `"DROP"` are frames without a star: count them. Columns 10 to 13 hold the pulses: RA length and direction, Dec length and direction.

| Figure | Meaning |
|---|---|
| RMS RA / Dec | Size of the error, in arcseconds |
| RA divided by Dec | About 1: the air. Well above 1: something in the RA axis |
| lag-1 | How much one error predicts the next. Near 0: noise. Above 0.5: slow drift that PHD2 isn't catching. Below -0.2: over-correcting |
| Direction changes | How often the RA pulses reverse. More than a third of all frames: PHD2 is probably chasing the air |
| Pulses to one side | A steady bias is normal when the axis is slightly out of balance |

## From figures to action

Make one change, note the old value, wait ten minutes and measure again from the time of the change. If it didn't help, put the old value back. Below about 25 degrees altitude the air sets the limit: don't tune there.

| What you see | Do this |
|---|---|
| Both axes under half an imaging pixel | Nothing. Say so |
| RA about equal to Dec, both rough, lag-1 near 0 | Seeing. Nothing to tune |
| RA lag-1 above 0.5 | RA drifts. Raise RA aggressiveness by about a tenth. If it is already near its top, stop: the cause is mechanical or alignment |
| RA lag-1 below -0.2 | RA over-corrects. Lower RA aggressiveness by about a tenth |
| RA pulses keep reversing, lag-1 near 0 | PHD2 chases the seeing. Exposure to 2-3 s, then a larger RA minimum move |
| Dec lag-1 above 0.5 | Dec drifts. Look at polar alignment first (PHD2's Drift Align or Guiding Assistant, NINA's Three Point Polar Alignment), then Dec minimum move, then Dec backlash |
| RA more than twice Dec | Check the tracking rate (NINA must say sidereal), balance, clutches and cables. Then see the mount type below |
| Single jumps of more than 2.5 pixels | Mechanical. Ask about wind, cables, or something touching the mount |
| More than one frame in ten without a star | Look at star mass over time (third column from the end is `StarMass`): sudden = cloud or obstruction, slow = dew or a sinking target |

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
