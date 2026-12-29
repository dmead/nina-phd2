# Watches NINA and PHD2 until -Until (HH:mm) and exits with one line as soon as something needs a look. Reads only.
# Run it in the background: its exit is the alarm. Trouble means one of:
#   camera or mount lost, mount parked or not tracking, no exposure running for -IdleMin, PHD2 not guiding for 90 s,
#   a sub much softer (HFR) or with far fewer stars than the best recent ones of the same filter,
#   guiding worse than -MaxRms in 3 subs in a row, or a new ERROR line in NINA's log.
param([Parameter(Mandatory)][string]$Until, [double]$MaxRms = 0, [double]$HfrFactor = 1.4, [double]$StarFactor = 0.5, [double]$IdleMin = 8, [switch]$NoGuide, [int]$PollSec = 20, [int]$LostSec = 90)
. "$PSScriptRoot\common.ps1"
if ($MaxRms -le 0) { $MaxRms = 1.8 * $Rig.goodRmsArcsec }
$t0 = Get-Date; $end = [datetime]::ParseExact($Until, 'HH:mm', $null); if ($end -lt $t0) { $end = $end.AddDays(1) }
$idle = $null; $unguided = $null; $api = 0; $noTrack = 0; $rough = 0; $seen = $null; $best = @{}
function Stop-Watch($m) { Say $m; exit 0 }
while ((Get-Date) -lt $end) {
  try {
    $c = Get-Nina 'equipment/camera/info'; $m = Get-Nina 'equipment/mount/info'; $h = @((Get-Nina 'image-history?all=true') | Where-Object { $_ }); $api = 0
  } catch { $api++; if ($api -ge 5) { Stop-Watch "NINA NOT ANSWERING: $($_.Exception.Message)" }; Start-Sleep $PollSec; continue }
  if (-not $c.Connected) { Stop-Watch 'CAMERA DISCONNECTED' }
  if (-not $m.Connected) { Stop-Watch 'MOUNT DISCONNECTED' }
  if ($m.AtPark) { Stop-Watch 'MOUNT PARKED' }
  # two polls in a row, because tracking also pauses briefly around a meridian flip
  if (-not $m.TrackingEnabled -and -not $m.Slewing) { $noTrack++; if ($noTrack -ge 2) { Stop-Watch "MOUNT NOT TRACKING (pier=$($m.SideOfPier), flip in $($m.TimeToMeridianFlipString))" } } else { $noTrack = 0 }
  if ($c.IsExposing) { $idle = $null } elseif (-not $idle) { $idle = Get-Date } elseif (((Get-Date) - $idle).TotalMinutes -ge $IdleMin) { Stop-Watch "NOT EXPOSING for $IdleMin min" }
  if ($h.Count -ne $seen) {
    $h = @($h | Sort-Object { [datetime]$_.Date }); $new = if ($null -eq $seen) { @($h | Select-Object -Last 1) } elseif ($h.Count -gt $seen) { @($h | Select-Object -Last ($h.Count - $seen)) } else { @() }
    foreach ($i in $new) {
      if ($i.ImageType -ne 'LIGHT') { continue }
      Say ("sub {0} {1}s HFR={2:N2} stars={3} {4}" -f $i.Filter, $i.ExposureTime, $i.HFR, $i.Stars, $i.RmsText)
      $k = "$($i.Filter)/$($i.ExposureTime)/$($i.TargetName)"; $b = $best[$k]
      if ($b -and $i.HFR -gt 0 -and $b.Hfr -gt 0 -and $i.HFR -gt $HfrFactor * $b.Hfr) { Stop-Watch ("SOFT SUB: HFR {0:N2}, best {1:N2} (focus, wind, or trailing?)" -f $i.HFR, $b.Hfr) }
      if ($b -and $i.Stars -lt $StarFactor * $b.Stars) { Stop-Watch "FEW STARS: $($i.Stars), best $($b.Stars) (cloud, dew, or an obstruction?)" }
      if (-not $b) { $best[$k] = @{ Hfr = $i.HFR; Stars = $i.Stars } } else { if ($i.HFR -gt 0) { $b.Hfr = [math]::Min($b.Hfr, $i.HFR) }; $b.Stars = [math]::Max($b.Stars, $i.Stars) }
      if ($i.RmsText -match '\((\d+(?:\.\d+)?)"\)') { if ([double]$Matches[1] -gt $MaxRms) { $rough++ } else { $rough = 0 }; if ($rough -ge 3) { Stop-Watch "GUIDING ROUGH in 3 subs: $($i.RmsText), limit $MaxRms arcsec" } }
    }
    $seen = $h.Count
  }
  if (-not $NoGuide) {
    $s = Get-PhdState
    if ($s -eq 'Guiding') { $unguided = $null } elseif (-not $unguided) { $unguided = Get-Date } elseif (((Get-Date) - $unguided).TotalSeconds -ge $LostSec) { Stop-Watch "PHD2 NOT GUIDING for $LostSec s: $s" }
  }
  $e = @(Get-NinaErrors $t0); if ($e) { Stop-Watch "NINA ERROR: $($e[-1])" }
  Start-Sleep $PollSec
}
Stop-Watch "TIME ($Until), nothing wrong"
