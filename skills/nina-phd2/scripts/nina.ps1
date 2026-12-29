# One NINA Advanced API call; prints the Response as JSON. Path and query as in references/nina-api.md:
#   nina.ps1 'equipment/camera/info'
#   nina.ps1 'equipment/mount/park' -UserSaidYes
# Calls that move hardware, stop a run or change stored settings are refused without -UserSaidYes, so that a careless
# call can't do it. Pass the switch only when the user has asked for that action.
param([Parameter(Mandatory)][string]$Path, [switch]$UserSaidYes, [int]$Depth = 6, [int]$TimeoutSec = 60)
. "$PSScriptRoot\common.ps1"
$Path = $Path.TrimStart('/')
$needsYes = '^(equipment/(mount/(home|park|unpark|flip|slew|sync|set-park-position|tracking)|dome/(open|close|slew|park|home|sync|set-)|flatdevice/set-cover|rotator/(move|reverse|set-)|focuser/(move|auto-focus)|guider/(start|stop|clear)|filterwheel/(change|add|remove)|camera/(cool|warm|abort|capture|set-|usb-|dew-)|switch/set|\w+/(connect|disconnect))|sequence/(start|stop|skip|reset|load|edit|set-)|framing/slew|profile/(change|switch)|flats/)'
if ($Path -match $needsYes -and $Path -notmatch '^(equipment/mount/slew/stop|equipment/camera/capture/statistics|flats/(status|stop))' -and -not $UserSaidYes) {
  "REFUSED: '$Path' moves something or changes a setting. Ask the user, then add -UserSaidYes."; exit 1
}
try { $r = Get-NinaRaw $Path $TimeoutSec } catch { $_.Exception.Message; exit 3 }
if ($r.Success) { if ($r.Response -is [string]) { $r.Response } else { $r.Response | ConvertTo-Json -Depth $Depth } } else { "ERROR $($r.StatusCode): $($r.Error)"; exit 2 }
