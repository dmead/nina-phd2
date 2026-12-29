# ASCOM and OnStep (optional)

NINA already shows position, pier side, tracking, park state and flip time. Go to the driver only for what NINA lacks, such as a controller's own error code.

## Before connecting

The user can see the driver's name in NINA's mount settings. Whether a second program may connect depends on the driver:

- **Drivers that run as their own program** (a local server: OnStep, EQMOD, Device Hub, most recent ones) can be shared with NINA and PHD2.
- **Drivers loaded inside the program** can't. A second connection fails, or takes the serial port away. Disconnect the mount in NINA first, and only when nothing is being imaged.

Unsure? Ask the user, or use Device Hub, which exists for sharing. Never connect during a slew. Afterwards, check that NINA still reads sensible values.

To read the mount, create the driver's COM object by its name, such as `ASCOM.OnStep.Telescope`. A 32-bit-only driver loads only into a 32-bit process. Look at `Connected` first. If it is false, set it to true for the reading and back to false afterwards; if it was already true, leave it alone. Read `Name`, `DriverVersion`, `RightAscension`, `Declination`, `Altitude`, `Azimuth`, `SideOfPier`, `Tracking`, `Slewing`, `AtPark` and `AtHome`, and change nothing else. Release the object at the end, also after an error.

## OnStep and OnStepX

Queries go through the driver's `CommandString` method: the query as text, and true for the second argument (raw). Use only the queries in this table.

| Query | Answer |
|---|---|
| `:GU#` | Status flags: `n` not tracking, `N` no goto running, `p` not parked, `P` parked, `I` parking, `F` park failed, `H` at home, `a` automatic meridian flip on. A last-error code is in there too; how it is written depends on the firmware version |
| `:Gh#`, `:Go#` | Horizon limit and overhead limit, degrees |
| `:GXE9#`, `:GXEA#` | Minutes allowed past the meridian, east and west |
| `:GT#` | Tracking rate in Hz: 60.164 sidereal, 57.9 lunar, 0 stopped |
| `:GVP#`, `:GVN#` | Product name, firmware version |

**Never send set commands through the ASCOM driver.** Most answer with a bare `0` or `1` without the closing `#`. The driver waits for a `#`, and from then on every program sharing it gets each reply one step late. NINA's log then complains about received sequences. If it happens: `equipment/mount/disconnect`, then `connect`. So send only commands that begin with `:G` and end with `#`. Limits and rates are better changed in OnStep's own app or web page, by the user.

Things that surprise people:

- **OnStep counts motor steps.** Without encoders it can't notice a slipped clutch or a locked axis. Gotos then "succeed" while the picture doesn't change.
- **`:hF#` ("reset at home") does not move anything.** It declares the present position to be home. Sent while the telescope points anywhere else, it makes every later slew wrong, and the limits with it. Only the user can say that the scope is truly at home.
- **The limits check the target, not always the path.** A low slew that needs a pier flip can swing the tube far below the target's altitude. Go up first, change azimuth high, then come down.
- OnStep's automatic meridian flip and NINA's flip can both be on. Decide on one: normally NINA's, with OnStep's limit set later than NINA's flip time.
- Its serial port serves one program at a time. If NINA can't connect, something else has the port, often a planetarium program.
