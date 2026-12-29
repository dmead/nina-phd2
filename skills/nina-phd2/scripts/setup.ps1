# First run on a new computer: finds NINA, PHD2 and their folders, reads the names and scales it needs, says what is missing.
# Reads only. -Write saves the settings to rig.json (existing values are kept).
param([switch]$Write)
. "$PSScriptRoot\common.ps1"
"Settings file: $RigFile $(if (Test-Path $RigFile) { '(found)' } else { '(none yet)' })"
$todo = @(); $scale = $null
try {
  $ver = Get-Nina 'version'; "NINA Advanced API: version $ver at $($Rig.ninaApi)"
  $e = Get-Nina 'equipment/info'
  foreach ($d in 'Camera', 'Mount', 'Focuser', 'FilterWheel', 'Guider', 'FlatDevice', 'Rotator', 'Dome', 'SafetyMonitor', 'Weather') {
    if ($e.$d) { "  {0,-14}{1}" -f $d, $(if ($e.$d.Connected) { $e.$d.Name } else { 'not connected' }) }
  }
  $p = Get-Nina 'profile/show?active=true'
  $fl = [double]$p.TelescopeSettings.FocalLength; $px = [double]$p.CameraSettings.PixelSize
  if ($fl -gt 0 -and $px -gt 0) { $scale = 206.265 * $px / $fl; "Imaging scale: {0:N2} arcsec/pixel ({1} mm, {2} um)" -f $scale, $fl, $px } else { $todo += 'Focal length or pixel size is missing in the NINA profile (Options > Equipment).' }
  "Images are saved under: $($p.ImageFileSettings.FilePath)"
  $f = @($p.FilterWheelSettings.FilterWheelFilters | ForEach-Object { $_.Name } | Where-Object { $_ })
  if ($f) { "Filters: $($f -join ', ')" }
  if (-not $p.MeridianFlipSettings) { } else { "Meridian flip: $($p.MeridianFlipSettings.MinutesAfterMeridian) min after the meridian, pause before $($p.MeridianFlipSettings.PauseTimeBeforeMeridian) min" }
} catch { $todo += "NINA: $($_.Exception.Message) Start NINA; install 'Advanced API' under Plugins > Available, then enable it on the plugin's page and check the port." }
try {
  "PHD2: profile '$((Invoke-Phd 'get_profile').name)', state $(Invoke-Phd 'get_app_state'), guide scale $(Invoke-Phd 'get_pixel_scale') arcsec/pixel, exposure $(Invoke-Phd 'get_exposure') ms"
  foreach ($ax in 'ra', 'dec') {
    $v = foreach ($n in @(Invoke-Phd 'get_algo_param_names' ('["{0}"]' -f $ax))) { if ($n -ne 'algorithmName') { $x = Invoke-Phd 'get_algo_param' ('["{0}","{1}"]' -f $ax, $n); "$n=$x" } }
    "  $($ax.ToUpper()) settings: $($v -join ', ')"
  }
} catch { $todo += "PHD2: $($_.Exception.Message)" }
if (-not (Get-GuideLog)) { $todo += "No PHD2 guide logs in $($Rig.phdLogDir): set phdLogDir in rig.json (PHD2: Brain > Global > Log File Location)." }
if (-not (Get-NinaLog)) { $todo += "No NINA logs in $($Rig.ninaLogDir): set ninaLogDir in rig.json." }
if ($scale -and -not (Test-Path $RigFile)) { $Rig.goodRmsArcsec = [math]::Round([math]::Max(0.4, [math]::Min(1.5, $scale / 2)), 2); "Good guiding for this camera: RA RMS under $($Rig.goodRmsArcsec) arcsec (half a pixel)" }
if ($Write) {
  New-Item -ItemType Directory -Force (Split-Path $RigFile) | Out-Null
  [IO.File]::WriteAllText($RigFile, ($Rig | ConvertTo-Json), (New-Object Text.UTF8Encoding($false))); "Saved $RigFile"
} else { ''; 'Settings now in use:'; $Rig | ConvertTo-Json }
if ($todo) { ''; 'TO FIX:'; $todo | ForEach-Object { "  - $_" }; exit 1 } else { ''; 'READY' }
