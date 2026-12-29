# One look at everything: equipment, camera, mount, last subs, NINA errors, PHD2. Reads only.
param([int]$Subs = 4, [int]$ListenSec = 8)
. "$PSScriptRoot\common.ps1"
"=== $(Get-Date -f 'yyyy-MM-dd HH:mm:ss')"
try {
  $e = Get-Nina 'equipment/info'
  "Connected: " + ((@('Camera', 'Mount', 'Focuser', 'FilterWheel', 'Guider', 'FlatDevice', 'Rotator', 'Dome', 'SafetyMonitor') | Where-Object { $e.$_ } | ForEach-Object { "$_=$(if ($e.$_.Connected) { 'on' } else { 'OFF' })" }) -join ' ')
  $c = $e.Camera; $m = $e.Mount
  if ($c.Connected) {
    $cool = if ($c.CanSetTemperature) { "T={0:N1} set={1:N0} cooler={2} {3:N0}%" -f $c.Temperature, $c.TemperatureSetPoint, $(if ($c.CoolerOn) { 'on' } else { 'OFF' }), $c.CoolerPower } else { 'no cooler' }
    "Camera: $($c.CameraState) exposing=$($c.IsExposing) ends=$($c.ExposureEndTime) $cool bin=$($c.BinX)x$($c.BinY) filter=$($e.FilterWheel.SelectedFilter.Name)"
  }
  if ($m.Connected) { "Mount: $($m.RightAscensionString) $($m.DeclinationString) alt={0:N1} pier=$($m.SideOfPier) tracking=$($m.TrackingEnabled)/$($m.TrackingMode) flipIn=$($m.TimeToMeridianFlipString) slewing=$($m.Slewing) parked=$($m.AtPark)" -f $m.Altitude }
  if ($e.FlatDevice.Connected) { "Flat panel: cover=$($e.FlatDevice.CoverState) light=$($e.FlatDevice.LightOn)" }
  if ($e.SafetyMonitor.Connected) { "Safety monitor: safe=$($e.SafetyMonitor.IsSafe)" }
  "Last subs:"
  $h = @((Get-Nina 'image-history?all=true') | Where-Object { $_ } | Sort-Object { [datetime]$_.Date } | Select-Object -Last $Subs)
  if (-not $h) { '  none this session' }
  foreach ($i in $h) { "  {0:MM-dd HH:mm} {1,-6} {2,-8} {3,5}s HFR={4:N2} stars={5,5} median={6,6:N0} {7}" -f [datetime]$i.Date, $i.ImageType, $i.Filter, $i.ExposureTime, $i.HFR, $i.Stars, $i.Median, $i.RmsText }
} catch { "NINA: $($_.Exception.Message)" }
$er = @(Get-NinaErrors (Get-Date).AddHours(-2) | Select-Object -Last 4)
"NINA errors, last 2 h: $(if (-not $er) { 'none' })"; $er | ForEach-Object { '  ' + $_.Substring(0, [math]::Min(220, $_.Length)) }
$st = Get-PhdState; "PHD2: $st"
if ($st -ne 'not running' -and $ListenSec -gt 0) {
  & "$PSScriptRoot\phd.ps1" -Calls 'get_exposure' -ListenSec $ListenSec | ForEach-Object {
    if ($_ -match '^EVENT (\{.*"Event":"(GuideStep|StarLost|Alert|SettleDone|CalibrationFailed)".*)$') {
      $o = $Matches[1] | ConvertFrom-Json
      switch ($o.Event) {
        'GuideStep' { "  step {0}: RA {1:N2} Dec {2:N2} px  SNR {3:N0}" -f $o.Frame, $o.RADistanceRaw, $o.DECDistanceRaw, $o.SNR }
        'StarLost' { "  star lost: $($o.Status)" }
        'Alert' { "  alert: $($o.Msg)" }
        default { "  $($o.Event) $($o.Status) $($o.Error) $($o.Reason)" }
      }
    }
  }
}
