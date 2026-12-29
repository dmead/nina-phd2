# Shared helpers. Dot-source it: . "$PSScriptRoot\common.ps1"
# Settings come from rig.json (see setup.ps1). Every setting has a default, so the scripts also run without the file.
[Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::InvariantCulture   # decimal points everywhere
$RigFile = if ($env:NINA_PHD2_RIG) { $env:NINA_PHD2_RIG } else { Join-Path $env:USERPROFILE '.nina-phd2\rig.json' }
$Rig = [ordered]@{
  ninaApi        = 'http://localhost:1888/v2/api'
  phdHost        = 'localhost'
  phdPort        = 4400
  phdLogDir      = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'PHD2'
  ninaLogDir     = Join-Path $env:LOCALAPPDATA 'NINA\Logs'
  focusFilter    = ''       # filter for centring and autofocus in imagetarget.ps1; empty = leave the wheel alone
  minAltitude    = 30       # degrees; imagetarget.ps1 stops below this
  goodRmsArcsec  = 0.8      # RA RMS below this counts as good guiding; about half the imaging camera's arcsec/pixel
}
if (Test-Path $RigFile) {
  $j = Get-Content $RigFile -Raw | ConvertFrom-Json
  foreach ($p in $j.PSObject.Properties) { if ($null -ne $p.Value -and "$($p.Value)" -ne '') { $Rig[$p.Name] = $p.Value } }
}

function Say($m) { "{0:HH:mm:ss} {1}" -f (Get-Date), $m }

# --- NINA Advanced API -------------------------------------------------------------------------------------------
# Every endpoint is an HTTP GET. A refusal can come back as HTTP 4xx or as HTTP 200 with Success=false, so check both.
# Returns the whole reply (Response, Error, StatusCode, Success).
function Get-NinaRaw([string]$Path, [int]$TimeoutSec = 20) {
  try { Invoke-RestMethod -UseBasicParsing -TimeoutSec $TimeoutSec "$($Rig.ninaApi)/$Path" }
  catch [Net.WebException] {
    # PowerShell 5.1 has already read the error page: its text is in ErrorDetails
    $body = $null; if ($_.ErrorDetails.Message) { try { $body = $_.ErrorDetails.Message | ConvertFrom-Json } catch { } }
    if ($body -and $body.PSObject.Properties['Success']) { $body } else { throw "NINA does not answer at $($Rig.ninaApi)/$Path : $($_.Exception.Message)" }
  }
}
# Returns .Response, or throws with NINA's own error text.
function Get-Nina([string]$Path, [int]$TimeoutSec = 20) {
  $r = Get-NinaRaw $Path $TimeoutSec
  if (-not $r.Success) { throw "NINA refused '$Path': $($r.Error)" }
  $r.Response
}
function Get-NinaLog { Get-ChildItem $Rig.ninaLogDir -Filter *.log -ErrorAction SilentlyContinue | Sort-Object LastWriteTime | Select-Object -Last 1 }
# Log lines are DATE|LEVEL|SOURCE|MEMBER|LINE|MESSAGE. Opened shared, because NINA is writing to the file.
function Read-Shared([string]$Path) {
  $fs = New-Object IO.FileStream($Path, 'Open', 'Read', 'ReadWrite, Delete')
  try { (New-Object IO.StreamReader($fs)).ReadToEnd() } finally { $fs.Dispose() }
}
function Get-NinaErrors([datetime]$Since = [datetime]::MinValue) {
  $log = Get-NinaLog; if (-not $log) { return }
  foreach ($l in ((Read-Shared $log.FullName) -split "`r?`n")) {
    if ($l -match '^(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)[^|]*\|ERROR\|' -and $l -notmatch 'DeviceUpdateTimer' -and [datetime]$Matches[1] -ge $Since) { $l }
  }
}

# --- PHD2 event server (JSON-RPC, one line per message, events mixed in with replies) ------------------------------
function Open-Phd {
  $c = New-Object Net.Sockets.TcpClient
  try { $c.Connect($Rig.phdHost, [int]$Rig.phdPort) } catch { throw "PHD2 does not answer on $($Rig.phdHost):$($Rig.phdPort). Is it running, with Tools > Enable Server ticked?" }
  [pscustomobject]@{ Client = $c; Stream = $c.GetStream(); Buffer = New-Object Text.StringBuilder; Id = 0 }
}
function Close-Phd($P) { if ($P) { $P.Client.Close() } }
# Next line, or $null after -TimeoutMs. Keeps a half-received line for the next call.
function Read-PhdLine($P, [int]$TimeoutMs = 1000) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  while ($true) {
    $t = $P.Buffer.ToString(); $i = $t.IndexOf("`n")
    if ($i -ge 0) { [void]$P.Buffer.Remove(0, $i + 1); $line = $t.Substring(0, $i).Trim(); if ($line) { return $line } else { continue } }
    if ($P.Stream.DataAvailable) {
      $b = New-Object byte[] 65536; $n = $P.Stream.Read($b, 0, $b.Length); [void]$P.Buffer.Append([Text.Encoding]::UTF8.GetString($b, 0, $n)); continue
    }
    if ($sw.ElapsedMilliseconds -ge $TimeoutMs) { return $null }
    if ($P.Client.Client.Poll(0, 'SelectRead') -and $P.Client.Client.Available -eq 0) { throw 'PHD2 closed the connection' }
    Start-Sleep -Milliseconds 20
  }
}
function Send-Phd($P, [string]$Method, [string]$ParamsJson) {
  $P.Id++
  $req = if ($ParamsJson) { "{`"method`":`"$Method`",`"params`":$ParamsJson,`"id`":$($P.Id)}" } else { "{`"method`":`"$Method`",`"id`":$($P.Id)}" }
  $b = [Text.Encoding]::UTF8.GetBytes($req + "`r`n"); $P.Stream.Write($b, 0, $b.Length); $P.Id
}
# One call on its own connection. Returns the result, or throws PHD2's error message.
function Invoke-Phd([string]$Method, [string]$ParamsJson, [int]$TimeoutMs = 8000) {
  $p = Open-Phd
  try {
    $id = Send-Phd $p $Method $ParamsJson; $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $TimeoutMs) {
      $l = Read-PhdLine $p 500; if (-not $l) { continue }
      $o = $l | ConvertFrom-Json
      if ($o.PSObject.Properties['jsonrpc'] -and $o.id -eq $id) {
        if ($o.PSObject.Properties['error']) { throw "PHD2 refused '$Method': $($o.error.message)" }
        return $o.result
      }
    }
    throw "PHD2 did not answer '$Method' within $($TimeoutMs / 1000) s"
  } finally { Close-Phd $p }
}
# Stopped, Selected, Calibrating, Guiding, LostLock, Paused, Looping, or 'not running'
function Get-PhdState { try { [string](Invoke-Phd 'get_app_state') } catch { 'not running' } }

# --- PHD2 guide logs ---------------------------------------------------------------------------------------------
function Get-GuideLog { Get-ChildItem $Rig.phdLogDir -Filter 'PHD2_GuideLog_*.txt' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime | Select-Object -Last 1 }
# The last guiding section that began at or before -Before: start time, header lines, column index, first data line.
function Get-GuideSection([string]$Path, [datetime]$Before = [datetime]::MaxValue) {
  $L = (Read-Shared $Path) -split "`r?`n"
  for ($i = $L.Count - 1; $i -ge 0; $i--) {
    if ($L[$i] -notlike 'Guiding Begins at *') { continue }
    $t = [datetime]::ParseExact($L[$i].Substring(18).Trim(), 'yyyy-MM-dd HH:mm:ss', $null); if ($t -gt $Before) { continue }
    $h = $i; while ($h -lt $L.Count -and $L[$h] -notlike 'Frame,Time,mount*') { $h++ }
    if ($h -ge $L.Count) { continue }
    $ix = @{}; $k = 0; foreach ($c in ($L[$h] -split ',')) { $ix[$c] = $k; $k++ }
    return [pscustomobject]@{ Start = $t; Header = $L[$i..$h]; Columns = $ix; Lines = $L; First = $h + 1 }
  }
  throw "no guiding section in $Path"
}
