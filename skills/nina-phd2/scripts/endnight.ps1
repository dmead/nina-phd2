# Shutdown: stop guiding, park, close the cover (if there is one), warm the camera (if it is cooled).
# Parking moves the telescope: run this only when the user has asked for it. About 25 min, so run it in the background.
# -StopSequence also stops a running Advanced Sequencer. NINA's simple sequencer can't be stopped from outside.
# Exit code: 0-3 from warmcamera.ps1, 10 camera still exposing, 11 park failed, 12 cover not closed (camera still warmed)
param([switch]$StopSequence, [switch]$NoCover, [switch]$NoWarm, [int]$RampMin = 10, [int]$CoverSec = 90, [double]$Speed = 1)
. "$PSScriptRoot\common.ps1"
trap { Say "FAIL $($_.Exception.Message)"; exit 11 }
$c = Get-Nina 'equipment/camera/info'
if ($StopSequence) {
  $r = Get-NinaRaw 'sequence/stop'; Say "stopping the sequence: $($r.Response)$($r.Error)"
  $t = Get-Date; do { Start-Sleep 2; $c = Get-Nina 'equipment/camera/info' } while ($c.IsExposing -and ((Get-Date) - $t).TotalSeconds -lt 60)
}
if ($c.IsExposing) { Say 'STOP: the camera is still exposing, so a sequence is probably running. Stop it in NINA first, or use -StopSequence for the Advanced Sequencer.'; exit 10 }

# A paused PHD2 still loops, and its activity can end a park early without any error: stop it fully.
$s = Get-PhdState; if ($s -notin 'not running', 'Stopped') { [void](Invoke-Phd 'stop_capture'); Start-Sleep 3; Say "PHD2: was $s, now $(Get-PhdState)" }

$m = Get-Nina 'equipment/mount/info'
if ($m.Connected) {
  foreach ($k in 1, 2) {
    if ($m.AtPark) { break }
    $r = Get-NinaRaw 'equipment/mount/park' 60; Say "park: $($r.Response)$($r.Error)"; $t = Get-Date; $still = 0
    do { Start-Sleep 3; $m = Get-Nina 'equipment/mount/info'; if ($m.Slewing) { $still = 0 } else { $still++ } } while (-not $m.AtPark -and $still -lt 6 -and ((Get-Date) - $t).TotalSeconds -lt 300)
  }
  Say ("mount: parked={0} tracking={1} alt={2:N1} az={3:N1}" -f $m.AtPark, $m.TrackingEnabled, $m.Altitude, $m.Azimuth)
  if (-not $m.AtPark) { Say 'PARK FAILED: the mount is not at its park position. Cover left open, camera left cold. Look at it before doing anything else.'; exit 11 }
} else { Say 'mount not connected: NOT PARKED' }

$cover = $true; $f = try { Get-Nina 'equipment/flatdevice/info' } catch { $null }
if (-not $NoCover -and $f.Connected -and $f.SupportsOpenClose -and $f.CoverState -ne 'Closed') {
  $r = Get-NinaRaw 'equipment/flatdevice/set-cover?closed=true' 90; $t = Get-Date
  do { Start-Sleep 2; $f = Get-Nina 'equipment/flatdevice/info' } while ($f.CoverState -ne 'Closed' -and ((Get-Date) - $t).TotalSeconds -lt $CoverSec)
  $cover = $f.CoverState -eq 'Closed'; Say "cover: $($f.CoverState) $($r.Error)"
}
$code = 0
if (-not $NoWarm -and $c.Connected -and $c.CanSetTemperature) { & "$PSScriptRoot\warmcamera.ps1" -RampMin $RampMin -Speed $Speed; $code = $LASTEXITCODE }
if (-not $cover) { Say 'THE COVER DID NOT CLOSE: check it.'; exit 12 }
exit $code
