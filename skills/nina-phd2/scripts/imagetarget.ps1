# Images one target through the NINA API alone: slew and centre, guide, autofocus, then the subs in -Plan, dithered.
# For when the sequencer can't be used. NINA's own sequencer is the better tool for a whole night.
#   imagetarget.ps1 -Name 'M 96' -RaDeg 161.69 -DecDeg 11.82 -StopAt 05:30 -ExpSec 300 -Plan L,L,R,G,B -CheckOnly
# Coordinates are J2000 DEGREES (hours x 15). -Plan takes filter names as in NINA; without a filter wheel use -Count.
# It never parks, unparks, opens a cover, cools the camera or handles a meridian flip: it stops if the pier side changes,
# the target sinks below -MinAlt, or -StopAt is reached. PHD2 is left guiding. Run it in the background.
# Exit codes: 0 done, 1 blocked, 2 slew or centring, 3 guiding, 4 filter wheel, 5 mount, 6 capture, 7 no file, 8 binning, 9 other
param(
  [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][double]$RaDeg, [Parameter(Mandatory)][double]$DecDeg,
  [Parameter(Mandatory)][string]$StopAt, [Parameter(Mandatory)][double]$ExpSec,
  [string[]]$Plan = @(), [int]$Count = 1, [int]$Gain = -1, [double]$MinAlt = -1, [int]$RefocusEvery = 0, [double]$DitherPixels = 3,
  [switch]$NoGuide, [switch]$NoFocus,
  [switch]$InPlace,     # already centred, guiding and focused: only take the subs
  [switch]$CheckOnly    # say what would block a run and change nothing
)
. "$PSScriptRoot\common.ps1"
trap { Say "FAIL $($_.Exception.Message)"; exit 9 }
if ($MinAlt -lt 0) { $MinAlt = $Rig.minAltitude }
$stop = [datetime]::Today.Add([timespan]::Parse($StopAt)); if ($stop -lt (Get-Date).AddHours(-12)) { $stop = $stop.AddDays(1) }
if (-not $Plan) { $Plan = @('') * $Count } elseif ($Count -gt 1) { $Plan = @(1..$Count | ForEach-Object { $Plan }) }
function Wait-Guiding([int]$Sec) { $t = Get-Date; $ok = 0; while (((Get-Date) - $t).TotalSeconds -lt $Sec) { if ((Get-PhdState) -eq 'Guiding') { $ok++ } else { $ok = 0 }; if ($ok -ge 3) { return $true }; Start-Sleep 2 }; $false }
function Set-Filter([string]$f) {
  if (-not $f) { return }
  $w = Get-Nina 'equipment/filterwheel/info'; if ($w.SelectedFilter.Name -eq $f) { return }
  [void](Get-Nina "equipment/filterwheel/change-filter?filterId=$(($w.AvailableFilters | Where-Object { $_.Name -eq $f }).Id)" 90); $t = Get-Date
  do { Start-Sleep 1; $w = Get-Nina 'equipment/filterwheel/info' } while (($w.IsMoving -or $w.SelectedFilter.Name -ne $f) -and ((Get-Date) - $t).TotalSeconds -lt 60)
  if ($w.SelectedFilter.Name -ne $f) { Say "FAIL the filter wheel did not reach $f (now $($w.SelectedFilter.Name))"; exit 4 }
}
function Invoke-Focus {
  $before = try { (Get-Nina 'equipment/focuser/last-af').Timestamp } catch { '' }
  [void](Get-Nina 'equipment/focuser/auto-focus'); Say 'autofocus started'; $t = Get-Date; $a = $null
  do { Start-Sleep 4; $a = try { Get-Nina 'equipment/focuser/last-af' } catch { $null } } while ((-not $a -or $a.Timestamp -eq $before) -and ((Get-Date) - $t).TotalSeconds -lt 600)
  if (-not $a -or $a.Timestamp -eq $before) { Say 'WARN no autofocus result after 10 min; keeping the present focus'; [void](Get-NinaRaw 'equipment/focuser/auto-focus?cancel=true') }
  else { Say ("focused: position {0}, HFR {1:N2}" -f $a.CalculatedFocusPoint.Position, $a.CalculatedFocusPoint.Value) }
}

# --- what would block a run
$c = Get-Nina 'equipment/camera/info'; $m = Get-Nina 'equipment/mount/info'; $w = try { Get-Nina 'equipment/filterwheel/info' } catch { $null }; $fd = try { Get-Nina 'equipment/flatdevice/info' } catch { $null }
$bin0 = "$($c.BinX)x$($c.BinY)"; $phd = if ($NoGuide) { 'not used' } else { Get-PhdState }
Say "camera: connected=$($c.Connected) exposing=$($c.IsExposing) T=$($c.Temperature) cooler=$($c.CoolerOn) bin=$bin0; mount: connected=$($m.Connected) pier=$($m.SideOfPier) tracking=$($m.TrackingEnabled)/$($m.TrackingMode) parked=$($m.AtPark); PHD2: $phd"
$block = @()
if ($RaDeg -lt 0 -or $RaDeg -ge 360 -or [math]::Abs($DecDeg) -gt 90) { $block += 'RA or Dec is out of range (RA is in degrees)' }
if (-not $c.Connected) { $block += 'the camera is not connected' } elseif ($c.IsExposing) { $block += 'the camera is exposing: a sequence is still running' }
if (-not $m.Connected) { $block += 'the mount is not connected' } elseif ($m.AtPark -or -not $m.TrackingEnabled) { $block += 'the mount is parked or not tracking (unparking needs the user)' }
if ($fd.Connected -and $fd.SupportsOpenClose -and $fd.CoverState -ne 'Open') { $block += "the cover is $($fd.CoverState)" }
$need = @(@($Plan) + $(if (-not $InPlace) { $Rig.focusFilter }) | Where-Object { $_ } | Select-Object -Unique)
if ($need -and -not $w.Connected) { $block += 'the filter wheel is not connected' } else { foreach ($f in $need) { if ($w.AvailableFilters.Name -notcontains $f) { $block += "NINA has no filter '$f' (it has $($w.AvailableFilters.Name -join ', '))" } } }
if (-not $NoGuide -and $phd -eq 'not running') { $block += 'PHD2 does not answer' }
if ((Get-Date).AddSeconds($ExpSec + 10) -gt $stop) { $block += "there is no time for a sub before $StopAt" }
if ($c.CanSetTemperature -and -not $c.CoolerOn) { Say 'NOTE the camera cooler is off' }
if ($m.TrackingMode -and "$($m.TrackingMode)" -notmatch '^Sid') { Say "NOTE the mount tracks at the $($m.TrackingMode) rate, not sidereal: set equipment/mount/tracking?mode=0 first" }
$block | ForEach-Object { Say "BLOCKED: $_" }
if ($CheckOnly) { if ($block) { exit 1 }; Say ("ready: {0} x {1} s of {2}, until {3:MM-dd HH:mm}" -f $Plan.Count, $ExpSec, $Name, $stop); exit 0 }
if ($block) { exit 1 }

if (-not $InPlace) {
  if (-not $NoGuide) { [void](Invoke-Phd 'stop_capture'); Start-Sleep 3 }   # guiding pulses during a slew can end it early
  Set-Filter $Rig.focusFilter
  [void](Get-Nina "equipment/mount/slew?ra=$RaDeg&dec=$DecDeg&center=true&waitForResult=false" 60); Say 'slewing and centring'; $t = Get-Date; $calm = 0
  do { Start-Sleep 4; $m = Get-Nina 'equipment/mount/info'; $c = Get-Nina 'equipment/camera/info'; if ($m.Slewing -or $c.IsExposing) { $calm = 0 } else { $calm++ } } while (($calm -lt 5 -or ((Get-Date) - $t).TotalSeconds -lt 30) -and ((Get-Date) - $t).TotalSeconds -lt 480)
  $dr = [math]::Abs($m.RightAscension * 15 - $RaDeg); if ($dr -gt 180) { $dr = 360 - $dr }
  $off = [math]::Max($dr * [math]::Cos($DecDeg * [math]::PI / 180), [math]::Abs($m.Declination - $DecDeg))
  Say ("mount at {0} {1}, alt {2:N1}, pier {3}, {4:N1} deg from the target" -f $m.RightAscensionString, $m.DeclinationString, $m.Altitude, $m.SideOfPier, $off)
  if ($off -gt 1) { Say 'FAIL not on the target'; exit 2 }   # up to about 0.4 deg is only J2000 against the mount's current epoch
  $e = @(Get-NinaErrors $t | Where-Object { $_ -match 'Center|Platesolv|Plate solv' }); if ($e) { Say "WARN centring may have failed: $($e[-1])" }
  if (-not $NoGuide) {
    $ge = [int](Invoke-Phd 'get_exposure'); if ($ge -lt 1000) { Say "NOTE the guide exposure is only $ge ms, which chases seeing; 2000-3000 is usual" }
    [void](Invoke-Phd 'guide' '{"settle":{"pixels":1.5,"time":10,"timeout":120},"recalibrate":false}')
    if (-not (Wait-Guiding 600)) { Say "FAIL PHD2 is not guiding (state $(Get-PhdState))"; exit 3 }; Say 'guiding'
  }
  if (-not $NoFocus) { Invoke-Focus }
}
$dir = [string](Get-Nina 'profile/show?active=true').ImageFileSettings.FilePath
$n = 0; $bad = 0; $atFocus = 0; $pier = (Get-Nina 'equipment/mount/info').SideOfPier
foreach ($f in $Plan) {
  if ((Get-Date).AddSeconds($ExpSec + 10) -gt $stop) { Say "time is up ($StopAt)"; break }
  $m = Get-Nina 'equipment/mount/info'
  if ($m.AtPark -or -not $m.TrackingEnabled) { Say 'FAIL the mount stopped tracking'; exit 5 }
  if ($m.SideOfPier -ne $pier) { Say "FAIL the pier side changed ($pier to $($m.SideOfPier))"; exit 5 }
  if ($m.Altitude -lt $MinAlt) { Say ("the target is down to {0:N1} deg (limit {1})" -f $m.Altitude, $MinAlt); break }
  if ($RefocusEvery -gt 0 -and $n - $atFocus -ge $RefocusEvery) { Set-Filter $Rig.focusFilter; Invoke-Focus; $atFocus = $n }
  Set-Filter $f
  if (-not $NoGuide) {
    if ($n -gt 0 -and $DitherPixels -gt 0) { try { [void](Invoke-Phd 'dither' "{`"amount`":$DitherPixels,`"raOnly`":false,`"settle`":{`"pixels`":1.5,`"time`":8,`"timeout`":60}}"); Start-Sleep 12 } catch { Say "WARN no dither: $($_.Exception.Message)" } }
    if (-not (Wait-Guiding 300)) { Say "FAIL guiding was lost before sub $($n + 1) (PHD2 $(Get-PhdState))"; exit 3 }
  }
  # an autofocus started through the API can leave the camera at its own binning, so set it before every sub
  $c = Get-Nina 'equipment/camera/info'
  if ("$($c.BinX)x$($c.BinY)" -ne $bin0) { [void](Get-NinaRaw "equipment/camera/set-binning?binning=$bin0"); Start-Sleep 1; $c = Get-Nina 'equipment/camera/info'; if ("$($c.BinX)x$($c.BinY)" -ne $bin0) { Say "FAIL binning is $($c.BinX)x$($c.BinY), wanted $bin0"; exit 8 } }
  $saved = [int](Get-Nina 'image-history?count=true'); $t = Get-Date
  $r = Get-NinaRaw "equipment/camera/capture?duration=$ExpSec$(if ($Gain -ge 0) { "&gain=$Gain" })&save=true&imageType=LIGHT&omitImage=true&targetName=$([uri]::EscapeDataString($Name))" 60
  $on = $false; while (((Get-Date) - $t).TotalSeconds -lt 10) { $c = Get-Nina 'equipment/camera/info'; if ($c.IsExposing) { $on = $true; break }; Start-Sleep -Milliseconds 300 }
  if (-not $on -and $ExpSec -gt 3) { $bad++; Say "WARN the capture did not start: $($r.Error) $($r.Response)"; if ($bad -ge 3) { Say 'FAIL three captures in a row did not start'; exit 6 }; continue }
  $bad = 0
  do { Start-Sleep 1; $c = Get-Nina 'equipment/camera/info' } while ($c.IsExposing -and ((Get-Date) - $t).TotalSeconds -lt $ExpSec + 90)
  # saved? NINA's image list grows, or a new file appears in the image folder
  $file = $null; $t2 = Get-Date
  do {
    Start-Sleep 2
    if ([int](Get-Nina 'image-history?count=true') -gt $saved) { $file = @(Get-Nina 'image-history?all=true' | Sort-Object { [datetime]$_.Date })[-1].Filename; if (-not $file) { $file = 'saved' } }
    elseif (((Get-Date) - $t2).TotalSeconds -gt 8 -and $dir -and (Test-Path $dir)) { $file = (Get-ChildItem $dir -Recurse -File -Include *.fits, *.fit, *.fz, *.xisf, *.tif, *.tiff -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt $t } | Sort-Object LastWriteTime | Select-Object -Last 1).Name }
  } while (-not $file -and ((Get-Date) - $t2).TotalSeconds -lt 45)
  $n++; Say ("sub {0} {1} {2} s T={3:N1} alt={4:N1} {5}" -f $n, $f, $ExpSec, $c.Temperature, $m.Altitude, $file)
  if (-not $file) { Say 'FAIL no file was saved'; exit 7 }
}
Say "DONE: $n subs of $Name"; exit 0
