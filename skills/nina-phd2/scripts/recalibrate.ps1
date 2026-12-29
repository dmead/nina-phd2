# Forces a PHD2 recalibration at the current position and reports the result. Ruins the sub in progress; takes some minutes.
# With an RA/Dec box (hours / degrees, as NINA shows them) it first waits until the mount is guiding inside the box, for a
# target that comes up later. Exit code 0 = calibrated and guiding, 1 = never got there, 2 = failed.
param([double]$RaMin = 0, [double]$RaMax = 24, [double]$DecMin = -90, [double]$DecMax = 90, [double]$MaxHours = 2, [int]$HoldSec = 20, [int]$CalMin = 15)
. "$PSScriptRoot\common.ps1"
$end = (Get-Date).AddHours($MaxHours); $since = $null; $ready = $false
while ((Get-Date) -lt $end) {
  try { $m = Get-Nina 'equipment/mount/info' } catch { Start-Sleep 5; continue }
  $in = $m.RightAscension -ge $RaMin -and $m.RightAscension -le $RaMax -and $m.Declination -ge $DecMin -and $m.Declination -le $DecMax -and -not $m.Slewing
  if ($in -and (Get-PhdState) -eq 'Guiding') { if (-not $since) { $since = Get-Date } elseif (((Get-Date) - $since).TotalSeconds -ge $HoldSec) { $ready = $true; break } } else { $since = $null }
  Start-Sleep 5
}
if (-not $ready) { Say 'TIMEOUT: never saw PHD2 guiding there'; exit 1 }
Say ("recalibrating at {0} {1}, pier={2}, alt={3:N0}" -f $m.RightAscensionString, $m.DeclinationString, $m.SideOfPier, $m.Altitude)
if ([math]::Abs($m.Declination) -gt 60) { Say 'NOTE: far from the celestial equator RA moves little on the sky, so the calibration is less accurate here (best within about 20 degrees of Dec 0)' }
$p = Open-Phd; $code = 2
try {
  $id = Send-Phd $p 'guide' "{`"settle`":{`"pixels`":1.5,`"time`":10,`"timeout`":$(60 * $CalMin)},`"recalibrate`":true}"
  $end = (Get-Date).AddMinutes($CalMin); $begun = $false
  while ((Get-Date) -lt $end) {
    $l = Read-PhdLine $p 1000; if (-not $l) { continue }
    $o = $l | ConvertFrom-Json
    if ($o.PSObject.Properties['jsonrpc']) { if ($o.id -eq $id) { if ($o.PSObject.Properties['error']) { Say "PHD2 refused: $($o.error.message)"; break }; $begun = $true }; continue }
    if (-not $begun) { continue }   # events replayed on connect
    if ($o.Event -eq 'StartCalibration') { Say 'calibration started' }
    if ($o.Event -eq 'CalibrationFailed') { Say "CALIBRATION FAILED: $($o.Reason)"; break }
    if ($o.Event -eq 'CalibrationComplete') { Say 'calibration complete' }
    if ($o.Event -eq 'SettleDone') { if ($o.Status -eq 0) { Say 'guiding and settled'; $code = 0 } else { Say "not settled: $($o.Error)" }; break }
  }
  if ((Get-Date) -ge $end) { Say "TIMEOUT after $CalMin min" }
} finally { Close-Phd $p }
"calibration: $(Invoke-Phd 'get_calibration_data' '["Mount"]' | ConvertTo-Json -Compress)"
exit $code
