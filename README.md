# nina-phd2: a Claude skill for imaging nights

Ask Claude how the night is going, why the guiding got worse, or to keep watch until dawn. The skill gives Claude tested scripts and working knowledge for [N.I.N.A.](https://nighttime-imaging.eu/) and [PHD2](https://openphdguiding.org/), and can read the mount through ASCOM or OnStep.

> "How's the night going?" - "Guiding is at 1.4 arcsec, fix it" - "Watch the rig until 5 and tell me if something breaks" - "Shut everything down when M 31 is done"

**Early version.** The methods come from months of nights on one rig. The scripts in this general form have been tested against a simulated NINA and PHD2, not yet under the sky. Try it in daylight first. It is not a safety system and does not replace one. No connection with N.I.N.A., PHD2, ASCOM, OnStep or Anthropic.

## What you need

- Windows 10 or 11, on the computer that runs NINA and PHD2
- NINA 3 with the **Advanced API** plugin (written for version 2.2.15)
- PHD2 with **Tools > Enable Server** ticked
- Claude Code on that computer

## Install

In Claude Code 2.1.275 or later:

```
/plugin install nina-phd2 --marketplace dmead/nina-phd2
```

In older versions, in two steps:

```
/plugin marketplace add dmead/nina-phd2
/plugin install nina-phd2@nina-phd2-skill
```

Then ask Claude to set up the nina-phd2 skill. The first run only reads your equipment and shows what is missing.

## What it does

- Status of camera, mount, filters, last subs, errors and guiding in one look
- Watches the night and reports the first thing that goes wrong: clouds, soft subs, lost guiding, a mount that stopped, NINA errors
- Reads the PHD2 guide log and says what to change, if anything
- Follows meridian flips, forces a recalibration, waits out passing clouds
- Images a single target without a sequencer
- Makes a labelled contact sheet of a night's subs
- Shuts down in the right order: stop guiding, park, close the cover, warm the camera

Claude is told to ask before anything moves, and the general command script refuses moving commands unless Claude confirms that you said yes.

## What it runs, reads and sends

Only PowerShell scripts, on your computer. They talk to NINA (port 1888) and PHD2 (port 4400) on that same computer, read the NINA and PHD2 logs and your image files, and store their settings in `%USERPROFILE%\.nina-phd2\rig.json`. They send nothing to the internet and install nothing. What Claude reads becomes part of your conversation with Claude; NINA's own profile and mount data can include your site's coordinates.

## Testing without a telescope

`tests\run-tests.ps1` starts a stand-in for NINA and PHD2 and runs every script against it, in about a minute. It needs Python 3.

```powershell
.\tests\run-tests.ps1 -Python C:\path\to\python.exe
```

The folder `directory/nina-phd2-guide` holds a smaller, text-only edition for Anthropic's plugin directory: the same advice, without scripts or commands. `tests\test-guide.ps1` checks that commands written from it work. Install one or the other, not both.

## Licence

MIT
