# PHD2 event server

Checked against PHD2's own EventMonitoring page. TCP port 4400 (4401 for a second instance), switched on under **Tools > Enable Server**. One JSON object per line; replies carry `jsonrpc` and the request's `id`, and events arrive in between. On connecting, PHD2 first replays its present state (Version, CalibrationComplete, AppState and so on): don't mistake that for news.

One call, in PowerShell. Change the text in the `$ask` line:

```powershell
$ask = '{"method":"get_app_state","id":1}'
$c = New-Object Net.Sockets.TcpClient 'localhost', 4400
$s = $c.GetStream(); $s.ReadTimeout = 8000
$b = [Text.Encoding]::ASCII.GetBytes($ask + "`r`n"); $s.Write($b, 0, $b.Length)
$r = New-Object IO.StreamReader $s
do { $l = $r.ReadLine() } until (-not $l -or $l -match '"jsonrpc"')
$l; $c.Close()
```

With parameters, `$ask` looks like `{"method":"set_exposure","params":[2000],"id":1}`. In the table below, the parameters follow a bar.

## States

`Stopped`, `Selected`, `Looping`, `Calibrating`, `Guiding`, `LostLock` (guiding, but this frame had no star), `Paused`.

## Methods worth knowing

Everything except the `get_` methods changes something: ask the user first, unless they asked for it.

| Method and parameters | Notes |
|---|---|
| `get_app_state`, `get_exposure`, `get_pixel_scale`, `get_profile`, `get_current_equipment`, `get_connected` | Reads |
| `get_calibration_data\|["Mount"]` | Angles, rates (pixels/s), parity |
| `get_algo_param_names\|["ra"]`, `get_algo_param\|["ra","minMove"]` | The names depend on the algorithm in use, so list them first. The aggressiveness is called `aggression`, `aggressiveness` or, in Predictive PEC, `reactiveWeight` |
| `set_algo_param\|["ra","minMove",0.25]` | Takes effect at once. Read the value first and note it, so that it can be put back. Keep the same scale: some algorithms use 0-1, others 0-100 |
| `set_exposure\|[2000]` | Milliseconds; only values from `get_exposure_durations` |
| `guide\|{"settle":{"pixels":1.5,"time":10,"timeout":120},"recalibrate":false}` | Starts looping, picks a star and calibrates if needed, then guides. Ends with a `SettleDone` event |
| `dither\|{"amount":3,"raOnly":false,"settle":{...}}` | Refused while a settle is still running |
| `stop_capture` | Stops guiding **and** looping |
| `set_paused\|[true]` | Pauses corrections only: **the camera keeps looping**. `[true,"full"]` pauses both |
| `loop`, `find_star` | Look for a star without guiding |
| `clear_calibration\|["mount"]` | The next guide start calibrates again |
| `set_connected\|[false]` | Releases camera and mount; PHD2 may need a new calibration afterwards |

Maximum pulse lengths, star-mass tolerance and multi-star guiding are not in the server's method list. The user sets them in PHD2's Brain dialog.

## Events

`GuideStep` (`RADistanceRaw`, `DECDistanceRaw` in pixels, `SNR`, `StarMass`), `StarLost` (`Status` says why), `SettleDone` (`Status` 0 = good, else `Error`), `StartCalibration`, `CalibrationComplete`, `CalibrationFailed` (`Reason`), `Alert` (`Msg`), `Paused`, `Resumed`, `AppState`.

## Logs

`Documents\PHD2\PHD2_GuideLog_*.txt`, unless changed in PHD2. Each "Guiding Begins" section starts with the settings in force, then one line per frame. Later changes are written as INFO lines. They can be read while PHD2 is writing them: see [guiding.md](guiding.md).
