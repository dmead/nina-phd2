# OPTIONAL. Reads a mount through its ASCOM driver, past NINA. Nothing here moves the mount or changes a setting.
#   ascom.ps1 -List                                          telescope drivers on this computer
#   ascom.ps1 -ProgId ASCOM.OnStep.Telescope                 the driver's readings
#   ascom.ps1 -ProgId ASCOM.OnStep.Telescope -OnStep ':GU#',':Gh#',':Go#'      OnStep / OnStepX queries as well
# Connecting is safe only if the driver can be shared (a separate .exe server, like OnStep's, EQMOD or Device Hub). Another
# driver may take the port away from NINA: then disconnect the mount in NINA first. NINA must not be slewing.
# -OnStep accepts only ':G...#' (get) commands. Never send OnStep set commands this way: they answer with a bare 0 or 1,
# which the driver can't read, and every program sharing it then reads replies one step late.
param([switch]$List, [string]$ProgId, [string[]]$OnStep = @())
. "$PSScriptRoot\common.ps1"
if ($List -or -not $ProgId) {
  foreach ($k in 'HKLM:\SOFTWARE\ASCOM\Telescope Drivers', 'HKLM:\SOFTWARE\WOW6432Node\ASCOM\Telescope Drivers') { Get-ChildItem $k -ErrorAction SilentlyContinue | ForEach-Object { "{0,-42} {1}" -f $_.PSChildName, $_.GetValue('') } }
  exit 0
}
foreach ($q in $OnStep) { if ($q -cnotmatch '^:G[^#;:]*#$') { "REFUSED: '$q' is not an OnStep get command (they look like :GU#)"; exit 1 } }
try { $t = New-Object -ComObject $ProgId -ErrorAction Stop } catch { "Can't load $ProgId : $($_.Exception.Message)"; "If it is a 32-bit driver, run this script with $env:windir\SysWOW64\WindowsPowerShell\v1.0\powershell.exe"; exit 3 }
$mine = $false
try {
  if (-not $t.Connected) { $t.Connected = $true; $mine = $true; Start-Sleep 1 }
  foreach ($n in 'Name', 'DriverVersion', 'DriverInfo', 'RightAscension', 'Declination', 'Altitude', 'Azimuth', 'SiderealTime', 'SideOfPier', 'Tracking', 'TrackingRate', 'Slewing', 'AtPark', 'AtHome', 'CanPark', 'CanFindHome', 'CanSetPark', 'GuideRateRightAscension', 'GuideRateDeclination') {
    try { $v = $t.$n; if ($v -is [double]) { $v = [math]::Round($v, 5) }; "{0,-24} {1}" -f $n, $v } catch { "{0,-24} (not available)" -f $n }
  }
  foreach ($q in $OnStep) {
    try { $a = [string]$t.CommandString($q, $true) } catch { "{0,-24} no answer: {1}" -f $q, $_.Exception.Message; continue }
    "{0,-24} {1}" -f $q, $a
    if ($q -ceq ':GU#') {
      $u = $a.TrimEnd('#'); $w = @($(if ($u -cmatch 'n') { 'not tracking' } else { 'tracking' }), $(if ($u -cmatch 'N') { 'no goto running' } else { 'GOTO RUNNING' }))
      foreach ($x in @(@('p', 'not parked'), @('P', 'parked'), @('I', 'parking'), @('F', 'PARK FAILED'), @('H', 'at home'), @('a', 'automatic meridian flip on'))) { if ($u -cmatch $x[0]) { $w += $x[1] } }
      "{0,-24} = {1}" -f '', ($w -join ', ')
    }
  }
} finally { if ($mine) { try { $t.Connected = $false } catch { } }; [void][Runtime.InteropServices.Marshal]::ReleaseComObject($t) }
