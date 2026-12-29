# Waits for a meridian flip to finish: pier side changed and PHD2 guiding for 60 s. Start it a few minutes before the flip,
# in the background. Exit code 0 = done, 1 = NINA logged an error, 2 = timeout.
param([double]$MaxMin = 40, [int]$SettleSec = 60, [int]$PollSec = 10, [switch]$NoGuide)
. "$PSScriptRoot\common.ps1"
$t0 = Get-Date; $end = $t0.AddMinutes($MaxMin); $from = (Get-Nina 'equipment/mount/info').SideOfPier; $since = $null
if ($from -notin 'pierEast', 'pierWest') { Say "the mount does not report its pier side ($from), so a flip can't be seen this way"; exit 2 }
Say "pier side now $from; waiting for the flip"
while ((Get-Date) -lt $end) {
  Start-Sleep $PollSec
  try { $m = Get-Nina 'equipment/mount/info' } catch { continue }
  $e = @(Get-NinaErrors $t0); if ($e) { Say 'FLIP PROBLEM, NINA logged:'; $e | Select-Object -First 3 | ForEach-Object { "  $_" }; exit 1 }
  $s = if ($NoGuide) { 'Guiding' } else { Get-PhdState }
  if ($m.SideOfPier -ne $from -and $m.TrackingEnabled -and -not $m.Slewing -and $s -eq 'Guiding') {
    if (-not $since) { $since = Get-Date } elseif (((Get-Date) - $since).TotalSeconds -ge $SettleSec) { Say "FLIP DONE: pier=$($m.SideOfPier), $(if ($NoGuide) { 'tracking' } else { 'guiding' }) for $SettleSec s"; exit 0 }
  } else { $since = $null }
}
Say "TIMEOUT after $MaxMin min: pier=$($m.SideOfPier) tracking=$($m.TrackingEnabled) PHD2=$s flip in $($m.TimeToMeridianFlipString)"; exit 2
