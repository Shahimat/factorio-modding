# Orbital Logistics

Depots and cargo with a destination for space platforms in Factorio 2.1, on
top of the vanilla platform-to-platform transfers. Directed depots let the
mod choose the destination and amount; real vanilla cargo pods carry the
original items. Rocket supply stays vanilla. Existing depot tags without
a direction keep their previous behavior.

## A route with and without the mod

**Without the mod (vanilla):** requesting from *Platforms* or *All* blocks
giving that item to other platforms. A depot cannot independently control
its planet and platform deliveries with those requests alone. Every
platform requests its own cargo from the planet under it: rockets on every
planet, rocket parts and fuel on every shuttle.

**With the mod:** a depot over Nauvis marked `[depot:nauvis]` is filled by
Nauvis rockets, as before, and gives plates to every shuttle in its orbit.
A directed down depot over Aquilo takes arriving cargo and supplies the
planet without requesting the same cargo back by rocket.

Also in the mod:

- `[reserve]` fuel and ammo stays on the platform; `[cargo→aquilo]` is not
  handed out on the way.
- Leave *Import from* empty with a large amount: the platform collects in
  every orbit and delivers only at its destination.
- Supply lines: one item list for a whole chain — depots, shuttles, a
  landing pad — each participant with its own factor.

## Tags

Set tags in the Orbital Logistics overview, or type them into a group
name yourself:

| Tag | Purpose |
|---|---|
| `[reserve]` | own supply, never given away |
| `[cargo→aquilo]` | cargo for Aquilo, held everywhere else and in flight |
| `[cargo→vulcanus,aquilo]` | several planets: the first one on the route takes what it asks for |
| `[depot:nauvis]`, `[depot:nauvis,vulcanus]` | a depot over these planets, held elsewhere |
| `[depot]` | a depot wherever the platform stops |
| `[depot:nauvis;up]` | planet → hub, no normal delivery to the planet's requests; Proxy off |
| `[depot:*;down]` | platforms → hub → planet, no rocket backfill; Proxy off |
| `[depot:*;down;proxy]` | down depot also serving platforms before the planet |

Use internal names: `nauvis`, `vulcanus`, `gleba`, `fulgora`, `aquilo`.
Tags are case-insensitive, `->` works as well as `→`. Sections of all kinds
mix on one hub; a group without a tag works as usual.

## Direction and Proxy

Open Orbital Logistics with its mod button, then expand a platform card.
Pick a section's purpose and places; the changes apply immediately. A new depot starts
as **up, Proxy on**. Its two switches apply to the **entire request section**
on every hub sharing that group, not to individual items.

- **Up:** fills by vanilla rockets from the current planet; does not supply
  that planet's landing-pad requests. Incoming platform transfers remain
  vanilla, including transfers from a legacy depot allowed to provide.
- **Down:** takes cargo from platforms and supplies the planet, without
  creating its own rocket replenishment request.
- **Proxy:** allows outgoing platform deliveries, requiring the hub's
  *Provide to other platforms* flag. Platform demand is covered by stock
  plus incoming deliveries before down depots supply the planet.

For an import warehouse that must supply the planet but not other
platforms, select **down, Proxy off**. The original filters, slot positions,
quality and multiplier are preserved. Their vanilla checkbox is off
locally while the mod controls the block; it is not a player-disabled group.
Surplus above `max` still drops by vanilla, in either direction.

Old depot tags do not migrate just by opening the overview or changing
their locations. Their first direction click selects down with Proxy on;
their first Proxy click selects up with Proxy off. Tooltips explain this.
Conflicting item requests are shown rather than silently rewritten or disabled.

*Giving in this orbit* shows each tagged section's policy. *Supply lines…*
opens the existing supply-lines window, also `/shm-orbital-lines`; its
sections remain read-only in the overview. *Tips and tricks* has a page on the mod.

## Troubleshooting: a legacy depot does not give

The source rules below apply to depots **without a direction**. For a
directed depot, check its policy, conflicts and the hub's providing flag.

| Depot request source | Consequence |
|---|---|
| *Planet* | Fills from the planet below; does not block giving to platforms. Importing from the planet the depot is over blocks dropping onto it — to supply that planet, use *Platforms* or import from another planet. |
| *Platforms* | Never gives such items to platforms in the orbit, even with the request filled. Use it when the depot supplies the planet below. |
| *All* | Both effects: never gives to platforms; when importing from the planet below, never drops onto it. |

Other causes:

- *Provide to other platforms* is off: nothing is given to platforms;
  dropping to the planet is not affected.
- The item is also `[reserve]` on this hub: the reserve part is never
  given away.
- The platform is in flight: cargo and depots are closed while flying.

The panel warns about the source traps and marks affected items in *Giving
in this orbit*; the supply lines window shows the same warnings for the
depot role.

## Good to know

- The mod keeps its own group *⚙ Orbital Logistics — auto #N* on hubs where
  it holds something. Its zero filters are how it blocks giving. Do not
  edit it: it is rewritten every second and removed when there is nothing
  to hold.
- In a legacy depot, if an item is both reserve and depot on one hub, the depot part is given
  while the hub holds more than the reserve. One large delivery can still
  take some of the reserve: vanilla chooses the size of each delivery.
- Directed depots also keep private *⚙ Orbital Logistics — depot #…*
  sections. Do not edit those service sections. The dispatcher excludes
  other depots from its chosen transfers, but native up inputs still follow
  vanilla donor rules, as noted above.
- The legacy controller goes over platforms in small slices: about 1 ms every 10
  ticks for 40 platforms with 160 filters each in one orbit.

## Removing the mod

Turn off *Enable Orbital Logistics* in the map settings first. The mod then
removes its groups from all hubs and restores the cargo/depot sections it
turned off, leaving initially disabled sections alone. After
the mod is removed, nothing can undo them.

## Source

Open source, MIT: https://github.com/Shahimat/factorio-modding. Bugs and
ideas are welcome in the mod discussions.
