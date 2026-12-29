# NINA + PHD2 imaging guide

Working knowledge for Claude about running a deep-sky imaging night with [N.I.N.A.](https://nighttime-imaging.eu/) and [PHD2](https://openphdguiding.org/) on Windows. Ask how the night is going, why the guiding got worse, which subs are bad, or what to do about a failed meridian flip.

This plugin contains only text: one skill with five reference pages. It has no scripts, programs, hooks, servers or ready-made commands. No connection with N.I.N.A., PHD2, ASCOM, OnStep or Anthropic.

## What you need

- Claude Code on the Windows computer that runs NINA and PHD2
- NINA 3 with the **Advanced API** plugin (written for version 2.2.15)
- PHD2 with **Tools > Enable Server** ticked

## What Claude does with it

- Reads the state of the camera, mount, filters, last subs and guiding, and explains it
- Works out the guiding error from the PHD2 log and says what to change, if anything
- Helps with lost guide stars, soft or trailed subs, meridian flips, centring, autofocus, coolers and dropped devices
- Goes through a shutdown in the right order: stop guiding, park, close the cover, warm the camera

For this, Claude writes short commands of its own and runs them on your computer. You can read each one before you allow it. They talk to NINA (port 1888) and PHD2 (port 4400) on the same computer and read their log files. Some commands move the telescope or change a setting. The skill tells Claude to ask you before each of those.

## What it sends

The commands use only addresses on your own computer. What Claude reads becomes part of your conversation with Claude, and NINA's profile and mount data can include your site's coordinates.

## Limits

This is an early version. It comes from months of nights on one telescope. What it says about NINA, PHD2 and the guide log was checked against a simulated NINA and PHD2. It is not a safety system: rain, power cuts and collisions need their own protection.

## Licence

MIT
