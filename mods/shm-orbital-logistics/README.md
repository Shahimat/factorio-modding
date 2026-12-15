# Orbital Logistics

Assignments for space platform hubs in Factorio 2.1. You describe in one
window what a platform should keep, carry or hand out; the mod writes the
hub's request sections itself, switches them as the platform moves and
carries cargo between platforms in its own cargo pods.

| Assignment | What it does |
|---|---|
| **Own reserve** | Keeps a protected stock and refills it from planets, platforms or both. Never given away. |
| **Cargo transport** | Loads at **From**, holds the cargo elsewhere and gives it away at **To** — to the planet, to platforms or to either. |
| **Depot** | A buffer in its orbits: filled by transports and drained by the planet below, or filled by the planet and serving platforms with **Proxy**. |

## How to use

Open Orbital Logistics with its mod-menu button and expand a platform.
Press **+** to add an assignment, pick its planets with the «+» squares
(empty means any), choose the source and add item groups as in the hub
window. Click a slot to set its minimum, drag a slot to move it, press Q
over a planet or a slot to pipette it. There is no separate save step.

## Good to know

- An item of a given quality can appear once per group. On the same platform,
  minimums from enabled groups add up within an assignment and across assignments
  of the same type with matching logistics settings. The slot shows its group's
  minimum. With one contributing slot, that number is the whole target. If two
  or more slots contribute, even within one assignment, the tooltip also shows
  the total (up to the game's request limit) and each assignment's share.
  Older saves that used only the highest minimum may now request more.
- Planets are served by the vanilla logistics — rockets and landing pads;
  platforms get cargo pods from the mod with exactly the missing amount.
  A platform in flight takes nothing from platforms.
- Updating from 1.0.x: make a copy of your save first. The sections the mod
  writes on the hub are now unnamed («[No group assigned]») with a marker
  signal in their first slot — leave the marker alone, the mod restores it.
  The old named service sections and groups are cleaned up once on the first
  load; going back to 1.0.3 after that is not supported.
- Updating from 0.1–1.0.0: tags in group names are no longer read. On the
  first load the mod switches back on the sections its old controller had
  turned off and removes its own service sections; your tagged groups stay
  as ordinary sections — remove or rename them yourself.
- Before removing the mod, turn off *Enable Orbital Logistics* in the map
  settings.

## Source

Open source, MIT: https://github.com/Shahimat/factorio-modding. Bugs and
ideas are welcome in the mod discussions.
