# Stops PHD2 when guiding on would do harm: the mount has stopped tracking, or the star stays lost (PHD2 then chases noise).
# Exits when the mount slews or changes pier side, so start it again after every flip or target change. Run in the background.
param([double]$MaxMin = 60, [int]$PollSec = 10)
. "$PSScriptRoot\common.ps1"
$end = (Get-Date).AddMinutes($MaxMin); $lost = 0; $side = $null
while ((Get-Date) -lt $end) {
  $why = $null; $s = Get-PhdState
  try {
    $m = Get-Nina 'equipment/mount/info'
    if (-not $side) { $side = $m.SideOfPier }
    if ($m.Slewing -or $m.SideOfPier -ne $side) { Say "mount is slewing or has flipped (pier=$($m.SideOfPier)): safety net ends"; exit 0 }
    # NINA stops guiding before it stops tracking (flip, park), so this is a fault only while PHD2 still guides
    if ($m.Connected -and -not $m.TrackingEnabled -and $s -in 'Guiding', 'LostLock') { $why = "the mount stopped tracking (pier=$($m.SideOfPier))" }
  } catch { }
  if ($s -eq 'LostLock') { $lost++ } else { $lost = 0 }
  if ($lost -ge 3) { $why = 'the guide star stayed lost for 3 checks' }
  if ($why) {
    # stop_capture and not set_paused: a paused PHD2 keeps looping, NINA then thinks it has nothing to stop, and the next slew can end early
    try { [void](Invoke-Phd 'stop_capture'); Say "SAFETY NET: $why. PHD2 stopped; NINA's next Start Guiding restarts it." } catch { Say "SAFETY NET: $why, but PHD2 could not be stopped: $($_.Exception.Message)" }
    exit 0
  }
  Start-Sleep $PollSec
}
Say "safety net ended after $MaxMin min, nothing happened"
