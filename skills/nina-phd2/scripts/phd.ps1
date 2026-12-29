# Raw PHD2 calls. Parameters go after a bar, as JSON:
#   phd.ps1 -Calls 'get_app_state','get_exposure'
#   phd.ps1 -Calls 'set_exposure|[2000]'
#   phd.ps1 -ListenSec 20            also print the events that arrive in that time
param([string[]]$Calls = @('get_app_state'), [int]$ListenSec = 0)
. "$PSScriptRoot\common.ps1"
try { $p = Open-Phd } catch { "RESULT phd2: $($_.Exception.Message)"; exit 1 }
$names = @{}; $bad = 0
foreach ($c in $Calls) { $m, $a = $c -split '\|', 2; $names[(Send-Phd $p $m $a)] = $m }
$start = Get-Date; $answered = $null
while ($true) {
  $l = Read-PhdLine $p 300
  if ($l) {
    $o = $l | ConvertFrom-Json
    if ($o.PSObject.Properties['jsonrpc']) {
      $n = $names[[int]$o.id]; $names.Remove([int]$o.id)
      if ($o.PSObject.Properties['error']) { "RESULT ${n}: ERROR $($o.error.message)"; $bad = 2 } else { "RESULT ${n}: " + ($o.result | ConvertTo-Json -Compress -Depth 6) }
      if (-not $names.Count) { $answered = Get-Date }
    }
    elseif ($ListenSec -gt 0 -and $answered) { "EVENT $l" }   # skip the state PHD2 replays when a client connects
  }
  $sec = ((Get-Date) - $start).TotalSeconds
  if (-not $names.Count -and $sec -ge $ListenSec) { break }
  if ($names.Count -and $sec -ge 8 + $ListenSec) { $names.Values | ForEach-Object { "RESULT ${_}: NO ANSWER" }; $bad = 3; break }
}
Close-Phd $p; exit $bad
