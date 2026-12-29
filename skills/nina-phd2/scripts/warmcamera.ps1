# Warms the camera, then watches that it stays warm. Moves nothing. About 25 min, so run it in the background.
# Why watch: one camera went back to -20 C by itself after NINA had switched its cooler off, and then ignored a second
# warm-up; only cooling to +15 C (which switches the cooler back on) brought it up. The fallback here does that.
# Exit code: 0 warm, 1 warm but the cooler is still on, 2 still cold, 3 camera not readable, 4 the camera has no cooler
param([int]$RampMin = 10, [int]$WatchMin = 10, [double]$Speed = 1)   # -Speed is for tests only
. "$PSScriptRoot\common.ps1"
$script:note = [datetime]::MinValue
function Pause-Poll { Start-Sleep -Milliseconds ([int](15000 / $Speed)) }
function Get-Age($t) { ((Get-Date) - $t).TotalMinutes * $Speed }
function Read-Cam {
  $c = $null; foreach ($k in 1..3) { try { $c = Get-Nina 'equipment/camera/info'; if ($c.Connected) { break } } catch { }; $c = $null; Pause-Poll }
  if (-not $c) { Say 'CAMERA NOT READABLE: disconnected, or NINA is not answering. Its temperature is unknown.'; exit 3 }
  if ((Get-Date) -ge $script:note) { Say ("  {0:N1} C, cooler {1} at {2:N0}%" -f $c.Temperature, $(if ($c.CoolerOn) { 'on' } else { 'off' }), $c.CoolerPower) | Out-Host; $script:note = (Get-Date).AddMinutes(3 / $Speed) }
  $c
}
function Test-StaysWarm([double]$Min) {
  $t = Get-Date; $top = -999; $cold = 0
  while ((Get-Age $t) -lt $Min) {
    $c = Read-Cam; $top = [math]::Max($top, $c.Temperature)
    if ($c.CoolerPower -gt 0 -and $c.Temperature -lt $top - 8) { $cold++ } else { $cold = 0 }
    if ($cold -ge 2) { Say ("going cold again: {0:N1} C, was {1:N1} C" -f $c.Temperature, $top) | Out-Host; return $false }
    Pause-Poll
  }
  $true
}
$c = Read-Cam; if (-not $c.CanSetTemperature) { Say 'this camera has no cooler: nothing to warm'; exit 4 }
$t0 = $c.Temperature; $ok = $false
$r = Get-NinaRaw "equipment/camera/warm?minutes=$RampMin"; Say "warming over $RampMin min: $($r.Response)$($r.Error)"
$t = Get-Date; $stuck = $false
do { Pause-Poll; $c = Read-Cam; $stuck = $t0 -lt -5 -and $c.CoolerPower -gt 0 -and (Get-Age $t) -gt 0.7 * $RampMin -and $c.Temperature -lt $t0 + 3 } while ($c.CoolerOn -and -not $stuck -and (Get-Age $t) -lt $RampMin + 20)
if ($stuck) { Say 'the warm-up is not working'; [void](Get-NinaRaw 'equipment/camera/warm?cancel=true') } else { Say "watching for $WatchMin min"; $ok = Test-StaysWarm $WatchMin }
$c = Read-Cam
if ($ok -and -not $c.CoolerOn) { Say ("CAMERA WARM: {0:N1} C, cooler off" -f $c.Temperature); exit 0 }
if ($ok) { Say ("CAMERA WARM, BUT THE COOLER IS STILL ON: {0:N1} C. Switch off its power." -f $c.Temperature); exit 1 }
$r = Get-NinaRaw "equipment/camera/cool?temperature=15&minutes=$RampMin"; Say "fallback, holding at +15 C: $($r.Response)$($r.Error)"
$t = Get-Date; do { Pause-Poll; $c = Read-Cam } while ((Get-Age $t) -lt $RampMin + 3)
$ok = Test-StaysWarm 5; $c = Read-Cam
if ($ok -and $c.Temperature -gt 5) { Say ("CAMERA WARM, BUT THE COOLER IS STILL ON: {0:N1} C. Switch off its power." -f $c.Temperature); exit 1 }
Say ("CAMERA STILL COLD: {0:N1} C. Switch off its power." -f $c.Temperature); exit 2
