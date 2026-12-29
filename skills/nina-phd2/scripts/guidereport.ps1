# What is guiding doing, and is there anything to change? Per-minute table from the PHD2 guide log, then a verdict.
#   guidereport.ps1 -LastMin 30            the last half hour
#   guidereport.ps1 -Since 23:40           since a change you made at 23:40
#   guidereport.ps1 -Log <file> -At '2026-01-31 02:00' -LastMin 60     a past night
# Left out of the figures: settling after a dither, frames without a star, and minutes when NINA was autofocusing.
param([int]$LastMin = 30, [string]$Since, [string]$Log, [string]$At, [double]$Good = 0, [switch]$NoTable)
. "$PSScriptRoot\common.ps1"
if ($Good -le 0) { $Good = $Rig.goodRmsArcsec }
$now = if ($At) { [datetime]$At } else { Get-Date }
$from = $now.AddMinutes(-$LastMin); if ($Since) { $from = $now.Date.Add([timespan]::Parse($Since)); if ($from -gt $now) { $from = $from.AddDays(-1) } }
$f = if ($Log) { Get-Item $Log } else { Get-GuideLog }; if (-not $f) { "no guide log in $($Rig.phdLogDir)"; exit 1 }
$s = Get-GuideSection $f.FullName $now; $ix = $s.Columns; $head = $s.Header -join "`n"
$scale = [double][regex]::Match($head, 'Pixel scale = ([\d.]+)').Groups[1].Value; if ($scale -le 0) { 'no pixel scale in the log: set the guide scope focal length in PHD2'; exit 1 }
function Num($x) { if ($x) { [double]$x } else { 0.0 } }
function Rms($a) { $q = 0.0; foreach ($x in $a) { $q += $x * $x }; [math]::Sqrt($q / $a.Count) }
function Lag1($a) { $mu = 0.0; foreach ($x in $a) { $mu += $x }; $mu /= $a.Count; $n = 0.0; $d = 0.0; for ($j = 0; $j -lt $a.Count; $j++) { $d += ($a[$j] - $mu) * ($a[$j] - $mu); if ($j) { $n += ($a[$j] - $mu) * ($a[$j - 1] - $mu) } }; if ($d -gt 0) { $n / $d } else { 0.0 } }

$rows = New-Object Collections.Generic.List[object]; $settling = $false; $lost = 0; $iEC = $ix['ErrorCode']
for ($i = $s.First; $i -lt $s.Lines.Count; $i++) {
  $l = $s.Lines[$i]
  if ($l -like 'Guiding Begins*' -or $l -like 'Calibration Begins*' -or $l -like 'Guiding Ends*') { break }
  if ($l -like '*Settling started*') { $settling = $true; continue }
  if ($l -like '*Settling complete*' -or $l -like '*Settling failed*') { $settling = $false; continue }
  if ($l -notmatch '^\d+,([\d.]+),"(Mount|DROP)"') { continue }
  $t = $s.Start.AddSeconds([double]$Matches[1]); if ($t -lt $from -or $t -gt $now) { continue }
  $v = $l -split ','
  if ($Matches[2] -eq 'DROP' -or ($null -ne $iEC -and $v[$iEC] -notin '', '0', $null)) { $lost++; continue }
  if ($settling) { continue }
  $rows.Add([pscustomobject]@{ t = $t; ra = (Num $v[$ix['RARawDistance']]); de = (Num $v[$ix['DECRawDistance']]); rd = (Num $v[$ix['RADuration']]); dir = $v[$ix['RADirection']]; dd = (Num $v[$ix['DECDuration']]); ddir = $v[$ix['DECDirection']] })
}
if (-not $rows.Count) { "no guide frames between $($from.ToString('HH:mm')) and $($now.ToString('HH:mm')) in the section that began $($s.Start)"; exit 1 }

# autofocus runs, from NINA's log
$af = @(); $b = $null
$nl = Get-ChildItem $Rig.ninaLogDir -Filter *.log -ErrorAction SilentlyContinue | Where-Object { $_.CreationTime -le $now -and $_.LastWriteTime -ge $from } | Sort-Object LastWriteTime
foreach ($x in $nl) { foreach ($m in [regex]::Matches((Read-Shared $x.FullName), '(?m)^(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)[^\n]*(Starting Category[^\n]*Item: RunAutofocus|Finishing Category[^\n]*Item: RunAutofocus|AutoFocus cancelled|AutoFocus did not complete)')) {
  $t = [datetime]$m.Groups[1].Value; if ($t -gt $now) { continue }
  if ($m.Groups[2].Value -like 'Starting*') { $b = $t } elseif ($b) { $af += , @($b, $t); $b = $null } } }
if ($b) { $af += , @($b, $now) }
function In-AF($m) { foreach ($w in $af) { if ($m.AddMinutes(1) -gt $w[0] -and $m -le $w[1].AddSeconds(30)) { return $true } }; $false }

"Section began $($s.Start.ToString('yyyy-MM-dd HH:mm')), guide scale $scale arcsec/pixel, exposure $([regex]::Match($head, 'Exposure = (\d+)').Groups[1].Value) ms"
$s.Header | Where-Object { $_ -match '^[XY] guide algorithm' } | ForEach-Object { "  $_" }
if (-not $NoTable) { 'time    n   RA rms  Dec rms  RA step  lag-1  turns  net E-W   (arcsec)' }
$keep = New-Object Collections.Generic.List[object]; $stats = @(); $jumps = 0
foreach ($g in ($rows | Group-Object { $_.t.ToString('yyyy-MM-dd HH:mm') })) {
  $m = [datetime]$g.Name; $q = @($g.Group); $ra = [double[]]@($q | ForEach-Object { $_.ra }); $de = [double[]]@($q | ForEach-Object { $_.de })
  $d = @(for ($j = 1; $j -lt $ra.Count; $j++) { $ra[$j] - $ra[$j - 1] }); $step = if ($d.Count) { (Rms $d) / [math]::Sqrt(2) } else { 0 }
  $pulse = @($q | Where-Object { $_.rd -gt 0 -and $_.dir }); $turn = 0; for ($j = 1; $j -lt $pulse.Count; $j++) { if ($pulse[$j].dir -ne $pulse[$j - 1].dir) { $turn++ } }
  $ew = 0.0; $tot = 0.0; foreach ($z in $pulse) { $tot += $z.rd; if ($z.dir -eq 'E') { $ew += $z.rd } else { $ew -= $z.rd } }
  $pk = 0.0; foreach ($x in $ra) { $pk = [math]::Max($pk, [math]::Abs($x)) }
  $flag = if (In-AF $m) { 'autofocus' } elseif ($pk -gt 2.5 -and $step -gt 1) { 'JUMP' } else { '' }
  if (-not $NoTable) { "{0:HH:mm} {1,3}  {2,6:N2}  {3,6:N2}  {4,6:N2}  {5,6:N2} {6,5}  {7,6:N0} ms  {8}" -f $m, $q.Count, ((Rms $ra) * $scale), ((Rms $de) * $scale), ($step * $scale), (Lag1 $ra), $turn, $ew, $flag }
  if ($flag -eq 'autofocus') { continue }
  foreach ($z in $q) { $keep.Add($z) }
  if ($q.Count -ge 6) { $stats += [pscustomobject]@{ step = $step; turn = $turn; n = $q.Count; ew = $ew; tot = $tot }; if ($flag -eq 'JUMP') { $jumps++ } }
}
if ($keep.Count -lt 20) { "only $($keep.Count) usable frames: too few for a verdict"; exit 0 }
$ra = [double[]]@($keep | ForEach-Object { $_.ra }); $de = [double[]]@($keep | ForEach-Object { $_.de })
$raR = (Rms $ra) * $scale; $deR = (Rms $de) * $scale; $ratio = $raR / [math]::Max(0.05, $deR); $ac = Lag1 $ra; $acD = Lag1 $de
$n = ($stats | Measure-Object n -Sum).Sum; $step = ($stats | Measure-Object step -Average).Average * $scale; $turns = if ($n) { ($stats | Measure-Object turn -Sum).Sum / $n } else { 0 }
$tot = ($stats | Measure-Object tot -Sum).Sum; $bias = if ($tot) { ($stats | Measure-Object ew -Sum).Sum / $tot } else { 0 }
$dn = @($keep | Where-Object { $_.dd -gt 0 -and $_.ddir -eq 'N' }).Count; $ds = @($keep | Where-Object { $_.dd -gt 0 -and $_.ddir -eq 'S' }).Count
''
"RMS: RA {0:N2}, Dec {1:N2}, total {2:N2} arcsec ({3} frames, {4} without a star, {5:HH:mm}-{6:HH:mm})" -f $raR, $deR, [math]::Sqrt($raR * $raR + $deR * $deR), $keep.Count, $lost, $keep[0].t, $keep[$keep.Count - 1].t
"RA/Dec {0:N2}; RA step noise {1:N2} arcsec; lag-1 RA {2:+0.00;-0.00} Dec {3:+0.00;-0.00}; RA changes direction in {4:P0} of frames; RA pulses {5:P0} to one side; Dec pulses N {6} / S {7}" -f $ratio, $step, $ac, $acD, $turns, [math]::Abs($bias), $dn, $ds
$alt = $null; if (-not $At -and -not $Log) { try { $alt = [double](Get-Nina 'equipment/mount/info' 5).Altitude } catch { } }

$v = @()
if ($jumps) { $v += "JUMPS in $jumps min: RA moved over 2.5 pixels at once. Mechanical (slip, cable snag, wind, a touch), not a setting." }
if ($lost -gt 0.1 * ($lost + $keep.Count)) { $v += "STAR LOST in {0:P0} of frames: cloud, dew, focus or a poor star. See guidestar.ps1." -f ($lost / ($lost + $keep.Count)) }
if ($null -ne $alt -and $alt -lt 25) { $v += "LOW: the target is at {0:N0} degrees, where the air limits guiding. Don't tune here." -f $alt }
elseif ($raR -lt $Good -and $deR -lt $Good) { $v += "GOOD: both axes under $Good arcsec. Leave it." }
else {
  if ($ac -ge 0.5 -and $raR -ge $Good) { $v += 'RA DRIFTS: the error wanders slowly and PHD2 lags behind. Raise the RA aggressiveness a step (about 0.1, or 10 %), or shorten the exposure if it is above 3 s. If it is already high: periodic error, polar alignment, balance or drive grip.' }
  elseif ($ac -lt -0.2) { $v += 'RA OVER-CORRECTS: each correction overshoots. Lower the RA aggressiveness a step (about 0.1, or 10 %).' }
  elseif ($turns -ge 0.35 -and $step -ge 0.7 * $raR) { $v += 'RA CHASES SEEING: the pulses keep changing direction and the error is mostly frame-to-frame noise. Use a longer exposure (2-3 s) and a larger RA minimum move.' }
  if ($acD -ge 0.5 -and $deR -ge $Good) { $v += "DEC DRIFTS: $(if ([math]::Min($dn, $ds) -lt 0.1 * ($dn + $ds)) { 'nearly all Dec pulses go one way, which points to polar alignment. ' })Check polar alignment, Dec minimum move and Dec backlash." }
  if ($ratio -gt 2 -and $raR -ge $Good) { $v += 'RA FAR WORSE THAN DEC: more likely the RA drive (periodic error, balance, loose clutch, a wrong tracking rate) than a PHD2 setting.' }
  if (-not ($v -match '^(RA|DEC) ')) { $v += if ($ratio -ge 0.75 -and $ratio -le 1.3) { 'SEEING: both axes are equally rough, with no pattern to correct. Nothing to tune.' } else { 'MIXED: no clear pattern. Change nothing; look again in 20 min.' } }
}
$v | ForEach-Object { "VERDICT: $_" }
