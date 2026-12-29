# Runs every script against fake_rig.py, all cases at the same time, each with its own fake rig. About a minute.
#   run-tests.ps1 -Python C:\path\to\python.exe [-Only imagetarget*]
param([string]$Python = 'python', [string]$Only = '*', [int]$BasePort = 21000, [int]$Parallel = 14, [switch]$ShowOutput)
$ErrorActionPreference = 'Stop'; $here = $PSScriptRoot; $scripts = Join-Path (Split-Path $here) 'skills\nina-phd2\scripts'
$tmp = Join-Path ([IO.Path]::GetTempPath()) "nina-phd2-tests-$PID"; New-Item -ItemType Directory -Force $tmp | Out-Null
$late = (Get-Date).AddMinutes(30).ToString('HH:mm')
$target = "-Name 'M 96' -RaDeg 161.69 -DecDeg 11.82 -StopAt $late -ExpSec 4"
# name; settings at the start; changes later (second: setting); script and arguments; exit code; text wanted; text not wanted; commands wanted in this order; commands not wanted
$cases = @(
  @{ n = 'setup'; run = 'setup.ps1 -Write'; code = 0; want = 'Imaging scale: 0\.97', 'READY', 'Filters: L, R' }
  @{ n = 'status'; run = 'status.ps1 -ListenSec 2'; code = 0; want = 'Camera: Idle', 'PHD2: Guiding', 'step \d+: RA 0\.10', 'NINA errors, last 2 h: none' }
  @{ n = 'status-nothing-running'; dead = $true; run = 'status.ps1'; code = 0; want = 'NINA does not answer', 'PHD2: not running' }
  @{ n = 'nina-refuses-park'; run = "nina.ps1 'equipment/mount/park'"; code = 1; want = 'REFUSED'; nolog = 'park' }
  @{ n = 'nina-park-with-yes'; run = "nina.ps1 'equipment/mount/park' -UserSaidYes"; code = 0; want = 'Parking'; log = 'nina equipment/mount/park' }
  @{ n = 'nina-shows-refusal'; run = "nina.ps1 'equipment/nothing'"; code = 2; want = 'ERROR 409: Unknown endpoint' }
  @{ n = 'phd-calls'; run = "phd.ps1 -Calls 'get_app_state','set_exposure|[2500]','nonsense'"; code = 2; want = 'get_app_state: "Guiding"', 'set_exposure: 0', 'nonsense: ERROR method not found'; log = 'phd set_exposure \[2500\]' }
  @{ n = 'night-ok-until'; run = 'nightwatch.ps1 -PollSec 1 -Until {soon}'; code = 0; want = 'nothing wrong'; set = 'exposing=true' }
  @{ n = 'night-cloud'; run = "nightwatch.ps1 -PollSec 1 -Until $late"; code = 0; want = 'FEW STARS: 200, best 800'; set = 'exposing=true'; later = '6:stars=200', '7:sub=1' }
  @{ n = 'night-soft'; run = "nightwatch.ps1 -PollSec 1 -Until $late"; code = 0; want = 'SOFT SUB: HFR 3\.50'; set = 'exposing=true'; later = '6:hfr=3.5', '7:sub=1' }
  @{ n = 'night-rough'; run = "nightwatch.ps1 -PollSec 1 -Until $late"; code = 0; want = 'GUIDING ROUGH'; set = 'exposing=true', 'rms=2.1'; later = '6:sub=1', '9:sub=1' }
  @{ n = 'night-lost'; run = "nightwatch.ps1 -PollSec 1 -LostSec 4 -Until $late"; code = 0; want = 'PHD2 NOT GUIDING.*LostLock'; set = 'exposing=true', 'phd=LostLock' }
  @{ n = 'night-notrack'; run = "nightwatch.ps1 -PollSec 1 -Until $late"; code = 0; want = 'MOUNT NOT TRACKING'; set = 'exposing=true', 'tracking=false' }
  @{ n = 'night-idle'; run = "nightwatch.ps1 -PollSec 1 -IdleMin 0.05 -Until $late"; code = 0; want = 'NOT EXPOSING' }
  @{ n = 'night-error'; run = "nightwatch.ps1 -PollSec 1 -Until $late"; code = 0; want = 'NINA ERROR: .*boom'; set = 'exposing=true'; ninalog = 6 }
  @{ n = 'net-tracking-stops'; run = 'safetynet.ps1 -PollSec 1'; code = 0; want = 'SAFETY NET: the mount stopped tracking'; later = @('6:tracking=false'); log = 'phd stop_capture' }
  @{ n = 'net-star-lost'; run = 'safetynet.ps1 -PollSec 1'; code = 0; want = 'stayed lost'; set = 'phd=LostLock'; log = 'phd stop_capture' }
  @{ n = 'net-leaves-park-alone'; run = 'safetynet.ps1 -PollSec 1 -MaxMin 0.15'; min = 8; code = 0; want = 'nothing happened'; set = 'phd=Stopped', 'tracking=false'; nolog = 'stop_capture' }
  @{ n = 'net-flip'; run = 'safetynet.ps1 -PollSec 1'; code = 0; want = 'has flipped'; later = @('6:pier=pierEast'); nolog = 'stop_capture' }
  @{ n = 'flip-done'; run = 'flipwatch.ps1 -PollSec 1 -SettleSec 3'; code = 0; want = 'FLIP DONE: pier=pierEast'; later = @('6:pier=pierEast') }
  @{ n = 'flip-error'; run = 'flipwatch.ps1 -PollSec 1 -SettleSec 3'; code = 1; want = 'FLIP PROBLEM', 'boom'; ninalog = 6 }
  @{ n = 'recalibrate-ok'; run = 'recalibrate.ps1 -HoldSec 1'; code = 0; want = 'calibration started', 'calibration complete', 'guiding and settled'; log = 'phd guide .*"recalibrate": true' }
  @{ n = 'recalibrate-fails'; run = 'recalibrate.ps1 -HoldSec 1'; code = 2; want = 'CALIBRATION FAILED: RA'; set = 'calFails=true' }
  @{ n = 'waitstar-back'; run = 'waitstar.ps1 -QuietSec 4'; code = 0; want = 'STAR BACK'; set = 'star=false'; later = @('7:star=true') }
  @{ n = 'waitstar-timeout'; run = 'waitstar.ps1 -QuietSec 4 -MaxMin 0.2'; min = 11; code = 2; want = 'TIMEOUT'; set = 'star=false' }
  @{ n = 'imagetarget-check'; run = "imagetarget.ps1 $target -Plan L,R -CheckOnly"; code = 0; want = 'ready: 2 x 4 s'; nolog = '.' }
  @{ n = 'imagetarget-blocked'; run = "imagetarget.ps1 $target -Plan L,Oiii"; code = 1; want = 'the cover is Closed', 'parked or not tracking', "no filter 'Oiii'"; set = 'cover=Closed', 'parked=true', 'tracking=false'; nolog = '.' }
  @{ n = 'imagetarget-run'; run = "imagetarget.ps1 $target -Plan L,Ha -Gain 100"; code = 0; want = 'guiding', 'focused: position 5000', 'sub 2 Ha', 'DONE: 2 subs'; set = @('afBin=true')
     log = 'phd stop_capture', 'mount/slew\?ra=161.69&dec=11.82&center=true', 'phd guide', 'auto-focus', 'set-binning\?binning=1x1', 'capture\?duration=4&gain=100', 'change-filter\?filterId=4', 'phd dither', 'capture\?duration=4'; nolog = 'park' }
  @{ n = 'imagetarget-off-target'; run = "imagetarget.ps1 $target"; code = 2; want = 'not on the target'; set = 'offTarget=true'; nolog = 'capture\?' }
  @{ n = 'imagetarget-refused'; run = "imagetarget.ps1 $target -Count 4 -InPlace"; code = 6; want = 'Camera busy', 'three captures'; set = 'noStart=true' }
  @{ n = 'endnight-ok'; run = 'endnight.ps1 -Speed 60'; code = 0; want = 'parked=True', 'cover: Closed', 'CAMERA WARM: 15'; log = 'phd stop_capture', 'mount/park', 'set-cover\?closed=true', 'camera/warm' }
  @{ n = 'endnight-exposing'; run = 'endnight.ps1'; code = 10; want = 'still exposing'; set = 'exposing=true'; nolog = 'park|stop_capture' }
  @{ n = 'endnight-stop-sequence'; run = 'endnight.ps1 -StopSequence -NoWarm'; code = 0; want = 'Sequence stopped', 'parked=True'; set = 'exposing=true'; log = 'sequence/stop', 'mount/park' }
  @{ n = 'endnight-park-retry'; run = 'endnight.ps1 -NoWarm'; code = 0; want = 'parked=True'; set = 'parkFails=1'; log = 'mount/park', 'mount/park' }
  @{ n = 'endnight-park-fails'; run = 'endnight.ps1'; code = 11; want = 'PARK FAILED'; set = 'parkFails=9'; nolog = 'set-cover|camera/warm' }
  @{ n = 'endnight-cover-stuck'; run = 'endnight.ps1 -NoWarm -CoverSec 6'; code = 12; want = 'DID NOT CLOSE'; set = 'coverStuck=true' }
  @{ n = 'warm-recools'; run = 'warmcamera.ps1 -Speed 60'; code = 1; want = 'going cold again', 'COOLER IS STILL ON'; set = 'recool=true'; log = 'camera/warm', 'camera/cool\?temperature=15' }
  @{ n = 'warm-ignored'; run = 'warmcamera.ps1 -Speed 60'; code = 1; want = 'warm-up is not working', 'COOLER IS STILL ON'; set = 'warmIgnored=true' }
  @{ n = 'warm-no-cooler'; run = 'warmcamera.ps1'; code = 4; want = 'no cooler'; set = 'hasCooler=false' }
  @{ n = 'guide-good'; dead = $true; glog = 'good'; run = "guidereport.ps1 -NoTable -Log '{glog}' -At '2026-01-01 01:00' -LastMin 60"; code = 0; want = 'VERDICT: GOOD' }
  @{ n = 'guide-drift'; dead = $true; glog = 'drift'; run = "guidereport.ps1 -NoTable -Log '{glog}' -At '2026-01-01 01:00' -LastMin 60"; code = 0; want = 'VERDICT: RA DRIFTS' }
  @{ n = 'guide-over'; dead = $true; glog = 'over'; run = "guidereport.ps1 -NoTable -Log '{glog}' -At '2026-01-01 01:00' -LastMin 60"; code = 0; want = 'VERDICT: RA OVER-CORRECTS' }
  @{ n = 'guide-chase'; dead = $true; glog = 'chase'; run = "guidereport.ps1 -NoTable -Log '{glog}' -At '2026-01-01 01:00' -LastMin 60"; code = 0; want = 'VERDICT: RA CHASES SEEING' }
  @{ n = 'guide-seeing'; dead = $true; glog = 'seeing'; run = "guidereport.ps1 -NoTable -Log '{glog}' -At '2026-01-01 01:00' -LastMin 60"; code = 0; want = 'VERDICT: SEEING' }
  @{ n = 'guide-jump'; dead = $true; glog = 'jump'; run = "guidereport.ps1 -NoTable -Log '{glog}' -At '2026-01-01 01:00' -LastMin 60"; code = 0; want = 'VERDICT: JUMPS in 1 min' }
  @{ n = 'guide-lost'; dead = $true; glog = 'lost'; run = "guidereport.ps1 -NoTable -Log '{glog}' -At '2026-01-01 01:00' -LastMin 60"; code = 0; want = 'VERDICT: STAR LOST in 2\d ?%' }
  @{ n = 'guide-polar'; dead = $true; glog = 'polar'; run = "guidereport.ps1 -NoTable -Log '{glog}' -At '2026-01-01 01:00' -LastMin 60"; code = 0; want = 'VERDICT: DEC DRIFTS: nearly all Dec pulses go one way' }
  @{ n = 'guidestar'; dead = $true; glog = 'lost'; run = "guidestar.ps1 -Log '{glog}'"; code = 0; want = '00:20  mass +20,000  SNR +50' }
  @{ n = 'contactsheet'; fits = $true; run = "contactsheet.ps1 -Dir '{dir}' -Out '{dir}\sheet.png' -Title Test"; code = 0; want = 'sub|01:05', 'hfr=2\.00', 'saved .*sheet\.png'; file = 'sheet.png' }
  @{ n = 'ascom-refuses-set'; run = "ascom.ps1 -ProgId Nothing.Telescope -OnStep ':hF#'"; code = 1; want = 'REFUSED' }
  @{ n = 'ascom-no-driver'; run = 'ascom.ps1 -ProgId Nothing.Telescope'; code = 3; want = "Can't load" }
)
$slow = 'imagetarget-*', 'endnight-*', 'night-ok*', 'warm-*'
$cases = @($cases | Where-Object { $_.n -like $Only } | Sort-Object { $n = $_.n; -not ($slow | Where-Object { $n -like $_ }) }); $running = @(); $queue = [Collections.Queue]@($cases); $k = 0; $fail = 0; $t0 = Get-Date
function Read-File($p) { $f = New-Object IO.FileStream($p, 'Open', 'Read', 'ReadWrite, Delete'); try { (New-Object IO.StreamReader($f)).ReadToEnd() } finally { $f.Dispose() } }
function Quote($s) { '"' + $s + '"' }
function Finish($r) {
  $r.p.WaitForExit(); $out = (Read-File $r.out) + (Read-File $r.err); $c = $r.case; $bad = @(); $log = $null
  $code = $r.p.ExitCode; if ($code -ne $c.code) { $bad += "exit code $code, wanted $($c.code)" }
  foreach ($w in $c.want) { if ($out -notmatch $w) { $bad += "no '$w' in the output" } }
  if (-not $c.dead) {
    $log = @((Invoke-RestMethod "http://127.0.0.1:$($r.port)/log") | ForEach-Object { $_ }); $at = 0
    foreach ($w in $c.log) { while ($at -lt $log.Count -and $log[$at] -notmatch $w) { $at++ }; if ($at -ge $log.Count) { $bad += "command '$w' not sent, or in the wrong order"; break }; $at++ }
    if ($c.nolog) { $x = @($log | Where-Object { $_ -match $c.nolog }); if ($x) { $bad += "sent '$($x[0])'" } }
    Stop-Process -Id $r.rig.Id -Force
  }
  if ($c.file -and -not (Test-Path "$($r.dir)\$($c.file)")) { $bad += "no $($c.file)" }
  if ($c.min -and ((Get-Date) - $r.t).TotalSeconds -lt $c.min) { $bad += 'ended too soon' }
  if ($out -match 'ParserError|CommandNotFound|PropertyNotFound|InvalidOperation|Exception calling') { $bad += 'a PowerShell error was printed' }
  "{0} {1} ({2:N0} s){3}" -f $(if ($bad) { 'FAIL' } else { 'ok  ' }), $c.n, ((Get-Date) - $r.t).TotalSeconds, $(if ($bad) { ': ' + ($bad -join '; ') })
  if ($bad -or $ShowOutput) { ($out.TrimEnd() -split "`r?`n") | Select-Object -First 25 | ForEach-Object { "       | $_" }; if ($log) { "       log: $($log -join ' ; ')" } }
  if ($bad) { $script:fail++ }
}
while ($queue.Count -or $running) {
  while ($queue.Count -and $running.Count -lt $Parallel) {
    $c = $queue.Dequeue(); $k++; $port = $BasePort + 2 * $k; $d = Join-Path $tmp $c.n; New-Item -ItemType Directory -Force "$d\ninalog", "$d\phdlog" | Out-Null
    [IO.File]::WriteAllText("$d\ninalog\a.log", "DATE|LEVEL|SOURCE|MEMBER|LINE|MESSAGE`r`n"); [IO.File]::WriteAllText("$d\phdlog\PHD2_GuideLog_x.txt", '')
    $rf = "$d\rig.json"; $cfg = @{ ninaApi = "http://127.0.0.1:$port/v2/api"; phdPort = $port + 1; phdHost = '127.0.0.1'; ninaLogDir = "$d\ninalog"; phdLogDir = "$d\phdlog"; goodRmsArcsec = 0.8; focusFilter = 'L' }
    [IO.File]::WriteAllText($rf, ($cfg | ConvertTo-Json)); $rig = $null
    if (-not $c.dead) {
      $rig = Start-Process $Python -ArgumentList (@((Quote "$here\fake_rig.py"), $port, ($port + 1)) + @($c.set | Where-Object { $_ })) -PassThru -WindowStyle Hidden
      foreach ($q in 1..60) { try { [void](Invoke-RestMethod "http://127.0.0.1:$port/log" -TimeoutSec 2); break } catch { Start-Sleep -Milliseconds 150 } }
    }
    $run = $c.run -replace '\{soon\}', (Get-Date).AddSeconds(65).ToString('HH:mm')
    if ($c.glog) { & $Python "$here\make_guide_log.py" $c.glog "$d\guide.txt"; $run = $run -replace '\{glog\}', "$d\guide.txt" }
    if ($c.fits) { & $Python "$here\make_fits.py" $d; $run = $run -replace '\{dir\}', $d }
    $env:NINA_PHD2_RIG = $rf
    $p = Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Command `"& '$scripts\$(($run -split ' ', 2)[0])' $(($run -split ' ', 2)[1]); exit `$LASTEXITCODE`"" -PassThru -WindowStyle Hidden -RedirectStandardOutput "$d\out.txt" -RedirectStandardError "$d\err.txt"
    [void]$p.Handle
    $running += @{ case = $c; p = $p; rig = $rig; port = $port; t = Get-Date; out = "$d\out.txt"; err = "$d\err.txt"; todo = [Collections.ArrayList]@($c.later | Where-Object { $_ }); nl = $c.ninalog; dir = $d }
  }
  foreach ($r in @($running)) {
    $s = ((Get-Date) - $r.t).TotalSeconds
    foreach ($x in @($r.todo)) { $a, $b = $x -split ':', 2; if ($s -ge [double]$a) { [void](Invoke-RestMethod "http://127.0.0.1:$($r.port)/ctl?$b"); $r.todo.Remove($x) } }
    if ($r.nl -and $s -ge $r.nl) { [IO.File]::AppendAllText("$($r.dir)\ninalog\a.log", "$((Get-Date).ToString('yyyy-MM-ddTHH:mm:ss.ffff'))|ERROR|X.cs|Run|1|boom`r`n"); $r.nl = $null }
    if ($r.p.HasExited) { Finish $r; $running = @($running | Where-Object { $_ -ne $r }) }
    elseif ($s -gt 110) { Stop-Process -Id $r.p.Id -Force; Start-Sleep 1; "TIMEOUT $($r.case.n)"; Finish $r; $running = @($running | Where-Object { $_ -ne $r }) }
  }
  Start-Sleep -Milliseconds 200
}
Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
"{0} of {1} passed in {2:N0} s" -f ($cases.Count - $fail), $cases.Count, ((Get-Date) - $t0).TotalSeconds
exit $fail
