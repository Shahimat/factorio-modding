# Orbital Logistics

Assignments for space platform hubs in Factorio 2.1, on top of the vanilla
platform-to-platform transfers. You describe what a platform should keep,
carry or hand out in one window; the mod writes the hub's request sections
itself and turns them on and off as the platform moves.

## How to use

Open Orbital Logistics with its mod-menu button and expand a platform row.

- **Assignments**: the **+** icon button in the header adds an assignment
  and selects it at once; the red trash in a row removes it. Click the
  pencil (or the type square) to rename the assignment right in the list and
  to pick its kind from the strip under the name; Enter or the pencil again
  finishes the edit.
- **Places** are slot-sized squares: a «+» square opens the planet chooser,
  a click on a planet removes it. An empty place means any.
- **Source** is three radio buttons — planets, platforms or any source —
  like «Import from» in the hub window.
- **Items** are groups laid out like the hub's sections: a checkbox, the
  group name («[Group not assigned]» until it has one), a pencil and a red
  trash. The pencil opens *Change logistic group*: type a name — an unknown
  name creates a new group with these items, a known one links the group to
  yours — or pick one of your logistic groups from the list. Hold Ctrl while
  submitting to rename the whole group. The red trash removes the group from
  the assignment; **Add group** under the list adds another one, and empty
  groups stay until you remove them. A linked group is a vanilla logistic
  group shared with every section that uses it; it does not have to be
  attached to the hub.
- **Amount**: click a filled slot to open the amount window right under it
  — a slider of whole stacks (0 to 9), the value and a check mark. Enter
  confirms it whatever has the focus; a click outside closes it.
- **Moving items**: press and hold the left button on a slot and release
  over another slot; a right-click removes the item. The board is a grid of
  ten slots per row; a new row appears as soon as the last slot of a row is
  taken.
- **State** is one line under the groups: what the assignment does where the
  platform is now, and how much is in transit.

Every click and every letter apply at once.

The player's own request groups are never shown in the list of assignments
and never changed.

### Kinds of assignments

| Kind | Places | What it does |
|---|---|---|
| Own reserve | From | Keeps a protected stock of the items and refills it from planets, platforms or both. |
| Cargo transport | From, To | Takes the items at **From**; holds them everywhere else and gives them away at **To**. An empty **To** means everywhere except **From**. |
| Depot | Where | Supplies platforms or the planet below. **Proxy** lets other platforms take from it; it needs the hub's *Provide to other platforms* flag. |

An empty place means any planet (or any orbit for a depot). The source
radios of a reserve or a transport choose where the refill comes from:
*Planets*, *Platforms* or *Any source*. A depot has radios of its own: what
it supplies, platforms or the planet.

## What the mod writes

Every assignment becomes up to three request sections in the hub window,
named `⚙ Orbital Logistics — v2 …`: a request from planets, a request from
platforms and a lock that keeps the item from being given away. Do not edit
or rename them — the mod rewrites them from its own registry.

The first assignment on a platform hands the hub over to this scheme. Groups
with tags from earlier versions (`[reserve]`, `[cargo→…]`, `[depot:…]`) stay
on the hub as ordinary sections with the tag in their name and are no longer
managed; remove or rename them yourself. On platforms without assignments the
old tags keep working as in 0.1.1 when typed into a group name by hand.

### Rules that stay vanilla

- A request with the source *Platforms* or *All* never gives that item to
  other platforms. Depot assignments therefore request from platforms only
  when they are meant to take cargo in.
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
