# Orbital Logistics

Filters for space platform hubs in Factorio 2.1, on top of the vanilla
platform-to-platform transfers. You describe what a platform should keep,
carry or hand out in one window; the mod writes the hub's request sections
itself and turns them on and off as the platform moves.

## How to use

Open Orbital Logistics with its mod-menu button and expand a platform row.

- **+ Filter** adds a named filter and selects it at once. Click the pencil
  (or the type square) to rename it right in the list and to pick its kind
  from the strip under the name; Enter or the pencil again finishes the edit.
- **Items** is a board like the hub's request grid: click an empty slot to
  pick an item, click the number in the slot corner to set its minimum. To
  move an item, left-click its slot and left-click the target slot; a
  right-click removes the item or cancels the move.
- **State** is one line under the board: what the filter does where the
  platform is now, and how much is in transit.

Every click and every letter apply at once.

The player's own request groups are never shown in the list and never
changed.

### Kinds of filters

| Kind | Places | What it does |
|---|---|---|
| Own reserve | From | Keeps a protected stock of the items and refills it from planets, platforms or both. |
| Cargo transport | From, To | Takes the items at **From**; holds them everywhere else and gives them away at **To**. An empty **To** means everywhere except **From**. |
| Depot | Where | Supplies platforms or the planet below. **Proxy** lets other platforms take from it; it needs the hub's *Provide to other platforms* flag. |

An empty place means any planet (or any orbit for a depot). The source
segment of a reserve or a transport chooses where the refill comes from:
*Planet*, *Platforms* or *Any source*.

## What the mod writes

Every filter becomes up to three request sections in the hub window, named
`⚙ Orbital Logistics — v2 …`: a request from planets, a request from
platforms and a lock that keeps the item from being given away. Do not edit
or rename them — the mod rewrites them from its own registry.

The first filter on a platform hands the hub over to this scheme. Groups
with tags from earlier versions (`[reserve]`, `[cargo→…]`, `[depot:…]`) stay
on the hub as ordinary sections with the tag in their name and are no longer
managed; remove or rename them yourself. On platforms without filters the
old tags keep working as in 0.1.1 when typed into a group name by hand.

### Rules that stay vanilla

- A request with the source *Platforms* or *All* never gives that item to
  other platforms. Depot filters therefore request from platforms only when
  they are meant to take cargo in.
- *Provide to other platforms* off: nothing is given to platforms; dropping
  to the planet is not affected.
- A platform in flight takes nothing from platforms; requests from planets
  are served by rockets only in orbit.
- One vanilla delivery can dip below a protected stock; the hub chooses the
  size of each delivery.

## Removing the mod

Turn off *Enable Orbital Logistics* in the map settings first. The mod then
removes its groups from all hubs and restores only the sections it turned
off itself. After the mod is removed, nothing can undo them.

## Source

Open source, MIT: https://github.com/Shahimat/factorio-modding. Bugs and
ideas are welcome in the mod discussions.
