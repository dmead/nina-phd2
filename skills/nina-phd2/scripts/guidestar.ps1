# Guide-star brightness and SNR over the current guiding section. A slow fall = dew, haze or a sinking target;
# a sudden collapse = cloud or an obstruction. Works from the log, so PHD2 need not be running.
param([int]$BinMin = 20, [string]$Log)
. "$PSScriptRoot\common.ps1"
$f = if ($Log) { Get-Item $Log } else { Get-GuideLog }; if (-not $f) { "no guide log in $($Rig.phdLogDir)"; exit 1 }
$s = Get-GuideSection $f.FullName; $im = $s.Columns['StarMass']; $is = $s.Columns['SNR']; $bins = [ordered]@{}
for ($i = $s.First; $i -lt $s.Lines.Count; $i++) {
  if ($s.Lines[$i] -like 'Guiding Ends*') { break }
  if ($s.Lines[$i] -notmatch '^\d+,[\d.]+,"Mount"') { continue }
  $v = $s.Lines[$i] -split ','; $t = $s.Start.AddSeconds([double]$v[1]); $k = $t.Date.AddMinutes([math]::Floor($t.TimeOfDay.TotalMinutes / $BinMin) * $BinMin).ToString('HH:mm')
  if (-not $bins.Contains($k)) { $bins[$k] = @{ m = New-Object Collections.Generic.List[double]; s = New-Object Collections.Generic.List[double] } }
  if ($v[$im]) { $bins[$k].m.Add([double]$v[$im]) }; if ($v[$is]) { $bins[$k].s.Add([double]$v[$is]) }
}
"Guide star since $($s.Start.ToString('yyyy-MM-dd HH:mm')) (median per $BinMin min)"
foreach ($k in $bins.Keys) { $a = $bins[$k].m; $b = $bins[$k].s; if ($a.Count -and $b.Count) { $a.Sort(); $b.Sort(); "  {0}  mass {1,10:N0}  SNR {2,4:N0}  frames {3}" -f $k, $a[[int][math]::Floor($a.Count / 2)], $b[[int][math]::Floor($b.Count / 2)], $a.Count } }
