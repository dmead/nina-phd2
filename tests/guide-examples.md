# Example commands for the text-only edition

The text in `directory/nina-phd2-guide` says what to read and how to work it out, without commands. These are commands
that follow that text. `test-guide.ps1` runs them against the stand-in rig, to check that the text is right.

## First look

```powershell
$api = 'http://localhost:1888/v2/api'
$e = (Invoke-RestMethod "$api/equipment/info" -TimeoutSec 10).Response
$e.Camera | Format-List Connected, CameraState, IsExposing, Temperature, TemperatureSetPoint, CoolerOn, CoolerPower, BinX
$e.Mount | Format-List Connected, Altitude, SideOfPier, TrackingEnabled, TrackingMode, Slewing, AtPark, TimeToMeridianFlipString
$e.FlatDevice | Format-List Connected, CoverState
(Invoke-RestMethod "$api/image-history?all=true" -TimeoutSec 10).Response | Select-Object -Last 4 | Format-Table Date, Filter, ExposureTime, HFR, Stars, Median, RmsText
```

## One NINA call

```powershell
$api = 'http://localhost:1888/v2/api'
try { $r = Invoke-RestMethod "$api/equipment/mount/info" -TimeoutSec 20; if ($r.Success) { $r.Response } else { "refused: $($r.Error)" } }
catch { "refused or not answering: $($_.ErrorDetails.Message) $($_.Exception.Message)" }
```

## The latest errors in NINA's log

```powershell
$log = Get-ChildItem "$env:LOCALAPPDATA\NINA\Logs\*.log" | Sort-Object LastWriteTime | Select-Object -Last 1
Get-Content $log.FullName -Tail 3000 | Select-String '\|ERROR\|' | Select-Object -Last 5
```

## One PHD2 call

```powershell
$ask = '{"method":"get_app_state","id":1}'
$c = New-Object Net.Sockets.TcpClient 'localhost', 4400
$s = $c.GetStream(); $s.ReadTimeout = 8000
$b = [Text.Encoding]::ASCII.GetBytes($ask + "`r`n"); $s.Write($b, 0, $b.Length)
$r = New-Object IO.StreamReader $s
do { $l = $r.ReadLine() } until (-not $l -or $l -match '"jsonrpc"')
$l; $c.Close()
```

## Reading a mount through its ASCOM driver

```powershell
$t = New-Object -ComObject 'ASCOM.OnStep.Telescope'
$mine = -not $t.Connected; if ($mine) { $t.Connected = $true }
try { $t | Format-List Name, DriverVersion, RightAscension, Declination, Altitude, Azimuth, SideOfPier, Tracking, Slewing, AtPark, AtHome }
finally { if ($mine) { $t.Connected = $false }; [void][Runtime.InteropServices.Marshal]::ReleaseComObject($t) }
```

## Guiding figures from the PHD2 log

```powershell
$log = Get-ChildItem "$([Environment]::GetFolderPath('MyDocuments'))\PHD2\PHD2_GuideLog_*.txt" | Sort-Object LastWriteTime | Select-Object -Last 1
$scale = [double](Select-String $log.FullName -Pattern 'Pixel scale = ([\d.]+)' | Select-Object -Last 1).Matches[0].Groups[1].Value
$rows = @(Get-Content $log.FullName -Tail 800 | Where-Object { $_ -match '^\d+,[\d.]+,"Mount"' } | ForEach-Object { , ($_ -split ',') })
$ra = @($rows | ForEach-Object { [double]$_[5] }); $de = @($rows | ForEach-Object { [double]$_[6] })
$rms = { param($a) [math]::Sqrt(($a | ForEach-Object { $_ * $_ } | Measure-Object -Average).Average) }
$lag = { param($a) $m = ($a | Measure-Object -Average).Average; $n = 0; $d = 0; for ($i = 0; $i -lt $a.Count; $i++) { $d += [math]::Pow($a[$i] - $m, 2); if ($i) { $n += ($a[$i] - $m) * ($a[$i - 1] - $m) } }; $n / $d }
'{0} frames: RA {1:N2} Dec {2:N2} arcsec, lag-1 RA {3:N2} Dec {4:N2}' -f $rows.Count, ((& $rms $ra) * $scale), ((& $rms $de) * $scale), (& $lag $ra), (& $lag $de)
```
