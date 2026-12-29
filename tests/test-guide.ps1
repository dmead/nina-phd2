# Runs the example commands of the text-only edition, taken from its Markdown files, against the stand-in rig.
#   test-guide.ps1 -Python C:\path\to\python.exe [-AscomSimulator]     (the simulator needs the ASCOM Platform)
param([string]$Python = 'python', [switch]$AscomSimulator)
$here = $PSScriptRoot; $g = "$here\..\directory\nina-phd2-guide\skills\nina-phd2-guide"; $bad = 0
$d = Join-Path ([IO.Path]::GetTempPath()) "nina-phd2-guide-$PID"; [void](New-Item -ItemType Directory -Force "$d\PHD2", "$d\NINA\Logs")
function Get-Block($File, $Has) { $m = @([regex]::Matches([IO.File]::ReadAllText("$g\$File"), '(?s)```powershell\r?\n(.*?)```') | Where-Object { $_.Groups[1].Value.Contains($Has) }); if ($m.Count -ne 1) { throw "$File : $($m.Count) blocks with $Has" }; $m[0].Groups[1].Value }
function Free { $l = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), 0; $l.Start(); $l.LocalEndpoint.Port; $l.Stop() }
function Run($Code) { ([scriptblock]::Create($Code.Replace('localhost:1888', "127.0.0.1:$h").Replace("'localhost', 4400", "'127.0.0.1', $p").Replace("`$([Environment]::GetFolderPath('MyDocuments'))", $d).Replace('$env:LOCALAPPDATA', $d)).Invoke() | Out-String -Width 200) }
function Check($Name, $Out, [string[]]$Want) { $miss = @($Want | Where-Object { $Out -notmatch $_ }); if ($miss) { $script:bad++; "FAIL $Name, missing: $($miss -join ' | ')"; $Out } else { "ok   $Name" } }
$h = Free; $p = Free; $rig = Start-Process $Python "`"$here\fake_rig.py`" $h $p exposing=true" -PassThru -WindowStyle Hidden
try {
  $t = Get-Date; while ($true) { try { [void](Invoke-RestMethod "http://127.0.0.1:$h/log" -TimeoutSec 2); break } catch { if (((Get-Date) - $t).TotalSeconds -gt 15) { throw 'the stand-in rig did not start' }; Start-Sleep -Milliseconds 200 } }
  Check 'first look' (Run (Get-Block 'SKILL.md' 'equipment/info')) 'IsExposing +: True', 'TrackingMode +: Sidereal', 'CoverState +: Open', '800 +1900'
  $call = Get-Block 'references/nina-api.md' 'refused'
  Check 'NINA call' (Run $call) 'SideOfPier +: pierWest'
  Check 'NINA refusal is shown' (Run $call.Replace('equipment/mount/info', 'equipment/nonsense')) 'refused', 'Unknown endpoint'
  $phd = Get-Block 'references/phd2-api.md' 'TcpClient'
  Check 'PHD2 state' (Run $phd) '"result":"Guiding"'
  Check 'PHD2 call with parameters' (Run $phd.Replace('{"method":"get_app_state","id":1}', '{"method":"set_exposure","params":[2000],"id":1}')) '"result":0'
  # the shutdown list, in its order, with the paths and methods the text names
  $sk = [IO.File]::ReadAllText("$g\SKILL.md"); $steps = 'sequence/stop', 'equipment/mount/park', 'equipment/flatdevice/set-cover?closed=true', 'equipment/camera/warm?minutes=10'
  foreach ($s in $steps) { if (-not $sk.Contains("``$s``")) { throw "SKILL.md no longer names $s" }; if ($s -like '*park') { [void](Run $phd.Replace('get_app_state', 'stop_capture')) }; [void](Run $call.Replace('equipment/mount/info', $s)) }
  Check 'shutdown order' ((Invoke-RestMethod "http://127.0.0.1:$h/log") -join "`n") '(?s)sequence/stop.*phd stop_capture.*mount/park.*set-cover\?closed=true.*camera/warm\?minutes=10'
  Check 'state after shutdown' ((Run $phd) + (Run $call) + (Run $call.Replace('mount/info', 'flatdevice/info'))) '"result":"Stopped"', 'AtPark +: True', 'CoverState +: Closed'
  [IO.File]::WriteAllText("$d\NINA\Logs\a.log", "2026-01-01T01:00:00.0|INFO|a|b|1|fine`r`n2026-01-01T01:01:00.0|ERROR|a|b|1|Solve failed`r`n")
  $o = Run (Get-Block 'references/nina-api.md' 'ERROR'); Check 'NINA errors' $o 'Solve failed'; Check 'NINA errors, nothing else' ([string]($o -match 'fine')) 'False'

  # guiding figures against guidereport.ps1 on the same frames, while another program holds the log open for writing
  $env:NINA_PHD2_RIG = "$d\rig.json"; [IO.File]::WriteAllText("$d\rig.json", '{"ninaLogDir":"' + $d.Replace('\', '\\') + '"}'); $code = Get-Block 'references/guiding.md' 'Pixel scale'
  foreach ($k in 'good', 'drift', 'over', 'polar', 'lost') {
    $f = "$d\PHD2\PHD2_GuideLog_x.txt"; & $Python "$here\make_guide_log.py" $k $f
    $last = [double]((Get-Content $f | Where-Object { $_ -match '^\d+,' } | Select-Object -Last 1) -split ',')[1]
    $lock = New-Object IO.FileStream $f, 'Open', 'Write', 'ReadWrite'; $o = Run $code; $lock.Close()
    $r = & "$here\..\skills\nina-phd2\scripts\guidereport.ps1" -Log $f -At ([datetime]'2026-01-01').AddSeconds($last + 1).ToString('yyyy-MM-dd HH:mm:ss') -LastMin 29 -NoTable | Out-String
    $a = [regex]::Match($o, 'RA ([\d.]+) Dec ([\d.]+) arcsec, lag-1 RA (-?[\d.]+) Dec (-?[\d.]+)').Groups; $x = [regex]::Match($r, 'RMS: RA ([\d.]+), Dec ([\d.]+)').Groups; $y = [regex]::Match($r, 'lag-1 RA ([+-][\d.]+) Dec ([+-][\d.]+)').Groups
    $diff = @(([double]$a[1].Value - $x[1].Value), ([double]$a[2].Value - $x[2].Value), ([double]$a[3].Value - $y[1].Value), ([double]$a[4].Value - $y[2].Value) | ForEach-Object { [math]::Abs($_) } | Measure-Object -Maximum).Maximum
    Check "guiding figures, $k" "largest difference $diff  $o $r" "largest difference 0(\.0[0-4]\d*)? "
  }
  if ($AscomSimulator) { Check 'ASCOM read (simulator)' (Run (Get-Block 'references/ascom-onstep.md' 'ComObject').Replace('ASCOM.OnStep.Telescope', 'ASCOM.Simulator.Telescope')) 'Name +: Simulator', 'Declination +: ', 'AtPark +: ' }
} finally { if (-not $rig.HasExited) { $rig.Kill() }; Remove-Item $d -Recurse -Force -ErrorAction SilentlyContinue }
if ($bad) { "$bad FAILED"; exit 1 } else { 'all passed' }
