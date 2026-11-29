# Orbital Logistics

Assignments for space platform hubs in Factorio 2.1. You describe what a
platform should keep, carry or hand out in one window; the mod writes the
hub's request sections itself, switches them as the platform moves and
carries cargo between platforms in its own pods.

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
| Own reserve | From | Keeps a protected stock of the items and refills it from planets, platforms or both. It is never given away — not to the planet, not to a platform. |
| Cargo transport | From, To | Loads at **From** the same way a reserve does, keeps the cargo everywhere else and gives it away at **To**: to the planet below, to a depot or to another platform that asks for it. An empty **To** means everywhere except **From**. |
| Depot | Where | Supplied by platforms: transports deliver into it and the planet below takes by its requests; with **Proxy** the platforms on the orbit are served first. Supplied by the planet: the planet fills it by rockets and, with **Proxy**, platforms take from it. |

An empty place means any planet (or any orbit for a depot). The source
radios of a reserve or a transport choose where the refill comes from:
*Planets*, *Platforms* or *Any source*. A planet listed in both **From** and
**To** of a transport both loads and unloads there: the planet gets only the
surplus above the quota.

## How it works

The planet and the platform are served by the vanilla logistics: rockets
bring what a request asks for over its planet, and the planet's landing pads
take what they request — only where the assignment allows it. Everything a
platform hands to another platform travels in cargo pods sent by the mod: it
reads the assignments, the hub stocks and the cargo in transit and sends a
pod with exactly the missing amount. A filled platform is sent nothing; the
cargo simply stays with the sender. Platforms without assignments are not
served.

Every assignment becomes up to two kinds of request sections in the hub
window, named `⚙ Orbital Logistics — v2 …`: a planet request per source
planet (switched on only over that planet) and a lock that keeps the item
from the planet while the cargo has to stay aboard. Do not edit or rename
them — the mod rewrites them from its own registry. The hub's *Provide to
other platforms* flag is kept off on a hub with assignments: cargo between
platforms goes by the mod's pods.

One item belongs to one assignment of a hub: the hub's inventory is shared
and a stack has no assignment mark. An item that another assignment of the
same platform already keeps is not added — the pane names that assignment
in a red line. If a shared logistic group brings such an item anyway, it
stays with the first assignment and does not act in the other.

The first assignment on a platform hands the hub over to this scheme. Groups
with tags from earlier versions (`[reserve]`, `[cargo→…]`, `[depot:…]`) stay
on the hub as ordinary sections with the tag in their name and are no longer
managed; remove or rename them yourself. On platforms without assignments the
old tags keep working as in 0.1.1 when typed into a group name by hand.

### Limits that stay vanilla

- A rocket brings a batch of up to 1000 items; it is not the amount of the
  quota.
- The planet takes everything it requests: the mod can only keep an item
  from it entirely, never a part.
- A platform in flight takes nothing from platforms, and no planet request
  is on.

## Removing the mod

Turn off *Enable Orbital Logistics* in the map settings first. The mod then
removes its groups from all hubs and restores only the sections it turned
off itself; the assignments stay in the mod's registry, so turning the
setting back on writes them again. After the mod is removed, nothing can
undo them.

## Source

Open source, MIT: https://github.com/Shahimat/factorio-modding. Bugs and
ideas are welcome in the mod discussions.
