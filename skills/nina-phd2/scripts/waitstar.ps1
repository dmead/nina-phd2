# Waits for a passing cloud: ends when PHD2 has gone -QuietSec without losing the star. Exit code 0 = star back, 2 = timeout.
# PHD2 must be guiding or looping with a star selected. Reads only.
param([double]$MaxMin = 25, [int]$QuietSec = 30)
. "$PSScriptRoot\common.ps1"
$end = (Get-Date).AddMinutes($MaxMin)
while ((Get-Date) -lt $end) {
  $p = $null
  try {
    $p = Open-Phd; $good = $null; $first = Get-Date
    while ((Get-Date) -lt $end) {
      $l = Read-PhdLine $p 1000
      if ($l -and ((Get-Date) - $first).TotalSeconds -gt 2) {   # the first burst is PHD2 replaying its state
        if ($l -match '"Event":"(StarLost|LoopingExposuresStopped|GuidingStopped)"') { $good = $null }
        elseif ($l -match '"Event":"(GuideStep|LoopingExposures)"' -and -not $good) { $good = Get-Date }
      }
      if ($good -and ((Get-Date) - $good).TotalSeconds -ge $QuietSec) { Say "STAR BACK: seen for $QuietSec s"; exit 0 }
    }
  } catch { Start-Sleep 5 } finally { Close-Phd $p }
}
Say "TIMEOUT after $MaxMin min: star still lost"; exit 2
