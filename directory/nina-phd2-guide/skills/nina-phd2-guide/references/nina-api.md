# NINA Advanced API

Checked against the plugin's published specification for version 2.2.15. Base address `http://localhost:1888/v2/api`. Every call is an HTTP GET, including those that move things.

Replies look like `{Response, Error, StatusCode, Success, Type}`. A refusal can arrive as HTTP 4xx or with `Success: false`. **`Success: true` means the command was accepted, not that it finished**: read the matching `info` endpoint afterwards.

**Y** = ask the user first: it moves something, disturbs imaging or changes a setting.

```powershell
$api = 'http://localhost:1888/v2/api'
try { $r = Invoke-RestMethod "$api/equipment/mount/info" -TimeoutSec 20; if ($r.Success) { $r.Response } else { "refused: $($r.Error)" } }
catch { "refused or not answering: $($_.ErrorDetails.Message) $($_.Exception.Message)" }
```

## Reading

| Path | Gives |
|---|---|
| `equipment/info` | All devices in one reply |
| `equipment/camera/info` | `CameraState`, `IsExposing`, `ExposureEndTime`, `Temperature`, `TemperatureSetPoint`, `CoolerOn`, `CoolerPower`, `BinX`, `BinY` |
| `equipment/mount/info` | `RightAscension` (hours), `Declination`, `Altitude`, `Azimuth`, `SideOfPier`, `TrackingEnabled`, `TrackingMode`, `Slewing`, `AtPark`, `AtHome`, `TimeToMeridianFlipString` |
| `equipment/filterwheel/info` | `SelectedFilter`, `AvailableFilters` (`Name`, `Id`) |
| `equipment/focuser/info`, `equipment/focuser/last-af` | Position, temperature; the last autofocus run (`Timestamp`, `CalculatedFocusPoint`) |
| `equipment/guider/info`, `equipment/flatdevice/info`, `equipment/safetymonitor/info`, `equipment/weather/info`, `equipment/dome/info` | State of each |
| `image-history?all=true`, `?count=true`, add `&imageType=LIGHT` | Subs of this NINA session: `Date`, `Filter`, `ExposureTime`, `HFR`, `Stars`, `Median`, `RmsText`, `TargetName`, `Filename` |
| `sequence/json` | The Advanced Sequencer's tree and what is running |
| `profile/show?active=true` | The whole active profile: focal length, folders, flip settings, filters |
| `application/logs?lineCount=50&level=ERROR` | Recent log lines |

`image/{index}` and `prepared-image` return a picture. Add `?resize=true&scale=0.3&quality=80&stream=true` and save it with `Invoke-WebRequest -OutFile`; without `stream` it comes as base64 text.

## Acting

| Path | Notes |
|---|---|
| `equipment/mount/slew?ra=DEG&dec=DEG&center=true&waitForResult=false` | **Y** RA in **degrees**, J2000. `center=true` plate-solves until it is on target |
| `equipment/mount/slew/stop` | Emergency stop for a slew |
| `equipment/mount/park`, `unpark`, `home` | **Y** Stop PHD2 before parking |
| `equipment/mount/flip` | **Y** Flips only if a flip is due |
| `equipment/mount/tracking?mode=N` | **Y** 0 sidereal, 1 lunar, 2 solar, 3 King, 4 stopped. Has been seen to answer `Success: false` although it worked: check `mount/info` |
| `equipment/mount/sync` | **Y** Without coordinates it plate-solves and syncs |
| `equipment/camera/cool?temperature=-10&minutes=10`, `warm?minutes=10` | **Y** `minutes=-1` uses the profile's value; add `&cancel=true` to stop |
| `equipment/camera/capture?duration=300&gain=100&save=true&imageType=LIGHT&omitImage=true&targetName=X` | **Y** One exposure. Returns at once; poll `IsExposing` |
| `equipment/camera/abort-exposure` | **Y** |
| `equipment/camera/set-binning?binning=1x1` | **Y** An autofocus run through the API can leave the camera at the autofocus binning |
| `equipment/focuser/auto-focus` (`?cancel=true`) | **Y** Finished when `last-af` has a new `Timestamp` |
| `equipment/filterwheel/change-filter?filterId=N` | **Y** `Id` from `AvailableFilters` |
| `equipment/guider/start?calibrate=false`, `stop` | **Y** |
| `equipment/flatdevice/set-cover?closed=true`, `set-light?on=true`, `set-brightness?brightness=N` | set-cover: **Y** |
| `equipment/<device>/disconnect`, then `connect` | **Y** Brings back a device whose USB or serial link dropped |
| `sequence/start`, `stop`, `reset`, `skip`, `load?sequenceName=X` | **Y** **Advanced Sequencer only.** They do nothing to a running simple sequence, and `start` can start an unrelated advanced one next to it |
| `profile/change-value`, `profile/switch` | **Y** Change stored settings |

## Known traps

- **Switching the NINA profile does not update a sequence that is already loaded.** It keeps the old one's flip and other settings. Reload the target or sequence after a switch.
- **NINA's meridian flip must be set up in the profile and, in the Advanced Sequencer, as a trigger in the sequence.** Check before the night, not at the meridian.
- Starting NINA a second time gives a second NINA that fights over the equipment. Look for the running one first.
- With several profiles NINA may wait at its profile chooser after starting, and the API doesn't answer until it is past that.
- The latest errors from NINA's own log:

```powershell
$log = Get-ChildItem "$env:LOCALAPPDATA\NINA\Logs\*.log" | Sort-Object LastWriteTime | Select-Object -Last 1
Get-Content $log.FullName -Tail 3000 | Select-String '\|ERROR\|' | Select-Object -Last 5
```

- Log files: `%LOCALAPPDATA%\NINA\Logs`, one per start. Lines are `DATE|LEVEL|SOURCE|MEMBER|LINE|MESSAGE`.
