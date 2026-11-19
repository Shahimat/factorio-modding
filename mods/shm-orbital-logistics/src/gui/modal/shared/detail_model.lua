-- Domain computation for the platform detail area: turns a controller
-- snapshot plus storage facts into plain display data for the components.
-- Game data reads (prototypes, storage.orbit) happen here, never in render.

local tags = require('logic.tags')
local controller = require('runtime.controller')
local own_section = require('logic.own_section')
local resolver = require('logic.resolver')
local constants = require('src.gui.modal.shared.constants')

local detail_model = {}

local PURPOSES = { 'none', 'reserve', 'cargo', 'depot' }

local STATUS_ICONS = {
  giving = 'utility/status_working',
  held = 'utility/status_yellow',
  -- Colored status dots like the game's machines: the "pause" and "import"
  -- icons are dark and invisible on the dark background.
  released = 'utility/status_blue',
  transit = 'utility/status_inactive',
  -- Depot request source trap: it will not give to platforms or drop onto
  -- the planet under the hub. The game has no red status dot — the "!"
  -- triangle is used.
  warn = 'utility/warning_icon',
  -- A player-disabled section uses the same gray "not working" icon as
  -- transit; the caption tells them apart. An empty group promises nothing
  -- — a question mark.
  inactive = 'utility/status_inactive',
  empty = 'utility/questionmark',
}

local function icon(kind)
  local path = STATUS_ICONS[kind]
  if path and helpers.is_valid_sprite_path(path) then
    return '[img=' .. path .. '] '
  end
  return ''
end

local function quality_of(value)
  return value.quality and (type(value.quality) == 'string' and value.quality or value.quality.name) or nil
end

local function name_of(value)
  if value == nil then
    return nil
  end
  if type(value) == 'string' then
    return value
  end
  return value.name
end

--- Items of a tagged section from the snapshot: logical active accounts for
--- mod disables.
local function snap_items(section)
  local list = {}
  for _, filter in ipairs(section.filters) do
    local name, quality = own_section.split(filter.key)
    list[#list + 1] = {
      name = name,
      quality = quality,
      request_from = filter.request_from,
      import_from = filter.import_from,
    }
  end
  return list
end

local function managed_depot(tag)
  return tag and tag.kind == 'depot' and tag.direction ~= nil
end

local function depot_output(tag, location, providing)
  return tags.depot_active_at(tag, location)
    and (tag.direction == 'down' or (tag.proxy == true and providing))
end

local function depot_caption(tag)
  return { '', { constants.PREFIX .. '.depot-' .. tag.direction }, '\n', { constants.PREFIX .. (tag.proxy and 'depot-proxy-on' or 'depot-proxy-off') } }
end

local function conflict_caption(reason)
  -- Reasons come from the controller; an unknown code must not become an
  -- Unknown key.
  return { '?', { constants.PREFIX .. '.depot-conflict-' .. reason }, { constants.PREFIX .. '.depot-conflict-unknown' } }
end

--- The mod's own section: which items are locked and which are in transit.
local function own_state(saved)
  local state = { locks = {}, transit = {} }
  for _, filter in ipairs(saved and saved.written or {}) do
    if filter.request_from == 'platforms' then
      state.transit[filter.key] = true
    else
      state.locks[filter.key] = true
    end
  end
  return state
end

--- The line a group belongs to. [FROZEN 2026-11-19] Supply lines are frozen:
--- no section is line-owned anymore, so no section row is locked and all
--- depot controls stay editable.

--- Tag places as icons with game names: "[Aquilo], [Gleba]".
local function places_caption(set)
  local caption = { '' }
  local first = true
  local names = {}
  for name in pairs(set or {}) do
    names[#names + 1] = name
  end
  table.sort(names)
  for _, name in ipairs(names) do
    local prototype = prototypes.space_location[name]
    if not first then
      caption[#caption + 1] = ', '
    end
    first = false
    caption[#caption + 1] = prototype and { '', '[img=space-location/' .. name .. '] ', prototype.localised_name } or name
  end
  return caption
end

--- Place link as [planet=…] rich text: the game draws an icon with the name
--- and opens Factoriopedia on click. LuaPrototypes has no `planet`
--- category, so a planet here is any space-location place.
local function place_link(name)
  if prototypes.space_location[name] then
    return { '', '[planet=' .. name .. ']' }
  end
  return { '', name }
end

--- A set of places as links — for phrases in item details.
local function places_rich(set)
  local caption = { '' }
  local names = {}
  for name in pairs(set or {}) do
    names[#names + 1] = name
  end
  table.sort(names)
  for i, name in ipairs(names) do
    if i > 1 then
      caption[#caption + 1] = ', '
    end
    caption[#caption + 1] = place_link(name)
  end
  return caption
end

--- Item behavior phrase in a section: a short mechanical wording from its
--- filter, the section tag and the current orbit. Place names are links.
-- Exported for the unapplied-choice preview computed in component actions.
function detail_model.item_phrase(tag, location, filter, multiplier)
  local n = resolver.amount(filter, multiplier)
  if tag == nil then
    local source = filter.request_from or 'planet'
    if filter.import_from and source == 'planet' then
      return { constants.PREFIX .. '.details-cargo-vanilla', places_rich({ [filter.import_from] = true }) }
    end
    return { constants.PREFIX .. '.details-none' }
  end
  if tag.kind == 'reserve' then
    return { constants.PREFIX .. '.details-reserve', n }
  end
  if tag.kind == 'cargo' then
    local from = filter.import_from and places_rich({ [filter.import_from] = true }) or { constants.PREFIX .. '.details-everywhere' }
    if tag.dests == nil then
      if filter.import_from then
        return { constants.PREFIX .. '.details-cargo-vanilla', from }
      end
      return { constants.PREFIX .. '.details-cargo-anywhere' }
    end
    if tags.cargo_open_at(tag, location) then
      return { constants.PREFIX .. '.details-cargo-dest', from, places_rich(tag.dests) }
    end
    return { constants.PREFIX .. '.details-cargo-held', from }
  end
  if tag.kind == 'depot' then
    if managed_depot(tag) then
      return { '', { constants.PREFIX .. '.details-depot-managed', n }, ' · ', depot_caption(tag) }
    end
    if location ~= nil and tags.depot_active_at(tag, location) then
      return { constants.PREFIX .. '.details-depot-here', n }
    end
    if location == nil then
      return { constants.PREFIX .. '.details-depot-flight' }
    end
    return { constants.PREFIX .. '.details-depot-away', n, places_rich(tag.orbits) }
  end
  return { constants.PREFIX .. '.details-none' }
end

--- The tag a purpose choice produces, carrying direction/proxy of the
--- current depot and defaulting a legacy depot to up/proxy=true.
function detail_model.chosen_tag(kind, places, current)
  local direction, proxy
  if kind == 'depot' then
    if current and current.kind == 'depot' then
      direction, proxy = current.direction, current.proxy
    else
      direction, proxy = 'up', true
    end
  end
  return tags.from_choice(kind, places, direction, proxy)
end

local function purpose_index_of(tag)
  local kind = tag and tag.kind or 'none'
  for index, purpose in ipairs(PURPOSES) do
    if purpose == kind then
      return index
    end
  end
  return 1
end

--- State of a tagged group at the current orbit: icon kind and caption. For
--- depots there is a third result: true when the group caption already said
--- "cannot give to platforms" and items do not need to repeat it.
local function group_state(tag, location, released, items, providing)
  local count = #items
  if count == 0 then
    -- A group without item filters does nothing: it is not "distributing".
    return 'empty', { constants.PREFIX .. '.now-empty-group' }
  end
  if tag.kind == 'reserve' then
    return 'held', { constants.PREFIX .. '.now-reserve', count }
  end
  if tag.kind == 'cargo' then
    if tag.dests == nil then
      return 'giving', { constants.PREFIX .. '.now-cargo-any' }
    end
    if released then
      return 'released', { constants.PREFIX .. '.now-released' }
    end
    if tags.cargo_open_at(tag, location) then
      return 'giving', { constants.PREFIX .. '.now-cargo-here' }
    end
    return 'held', { constants.PREFIX .. '.now-cargo-held', places_caption(tag.dests), count }
  end
  if tags.depot_active_at(tag, location) then
    if managed_depot(tag) then
      return depot_output(tag, location, providing) and 'giving' or 'held', depot_caption(tag)
    end
    -- Every item has a "Platforms"/"All" source: the depot gives to nobody,
    -- and "distributing" would be a lie (V-01b/V-02).
    local blocked = count > 0
    for _, item in ipairs(items) do
      local give = tags.source_problems(item, location)
      if not give then
        blocked = false
        break
      end
    end
    if blocked then
      return 'held', { constants.PREFIX .. '.now-depot-no-give' }, true
    end
    return 'giving', { constants.PREFIX .. '.now-depot-here' }
  end
  if tag.anywhere then
    if managed_depot(tag) then
      return 'held', { constants.PREFIX .. '.details-depot-managed-held' }
    end
    return 'held', { constants.PREFIX .. '.now-depot-flight', count }
  end
  return 'held', { constants.PREFIX .. '.now-depot-held', places_caption(tag.orbits), count }
end

--- Cargo on this orbit at other hubs — as the controller sees it: the latest
--- known offers of orbit neighbors from storage.orbit.
local function orbit_cargo(platform)
  local location = platform.space_location and platform.space_location.name
  if not location then
    return {}
  end
  local where = platform.force.name .. '/' .. location
  local set = {}
  for index, entry in pairs(storage.orbit or {}) do
    if index ~= platform.index and entry.where == where then
      for key in pairs(entry.offered or {}) do
        set[key] = true
      end
    end
  end
  return set
end

--- Whether this orbit has a depot: from the controller's latest known
--- states, the way the resolver sees them for transit.
local function depot_orbit(platform)
  local location = platform.space_location and platform.space_location.name
  if not location then
    return false
  end
  local where = platform.force.name .. '/' .. location
  for _, entry in pairs(storage.orbit or {}) do
    if entry.where == where and entry.depot then
      return true
    end
  end
  return false
end

--- Why an item is held: the first resolver section, in order, that protects
--- it — reserve, cargo outside destination, depot outside its orbits, or
--- yielding to brought cargo.
local function held_reason(snap, key, giving, cargo_here)
  for _, sec in ipairs(snap.sections) do
    local tag = sec.tag
    if sec.active and tag then
      local has = false
      for _, filter in ipairs(sec.filters) do
        has = has or filter.key == key
      end
      if has then
        if tag.kind == 'reserve' then
          return 'details-st-held-reserve'
        end
        if tag.kind == 'cargo' and tag.dests ~= nil and not tags.cargo_open_at(tag, snap.location) then
          return 'details-st-held-cargo'
        end
        if tag.kind == 'depot' then
          if not tags.depot_active_at(tag, snap.location) then
            return 'details-st-held-depot'
          end
          if cargo_here[key] and not giving[key] then
            return 'details-st-held-yield'
          end
        end
      end
    end
  end
  return 'details-st-held-reserve'
end

local function item_status(snap, result, key, giving, cargo_here)
  if result.transit[key] then
    return 'transit', { constants.PREFIX .. '.details-st-transit' }
  end
  if result.locks[key] then
    return 'held', { constants.PREFIX .. '.' .. held_reason(snap, key, giving, cargo_here) }
  end
  return 'giving', { constants.PREFIX .. '.details-st-giving' }
end

--- Item row numbers: section targets per item. Display only — locks and
--- transit are still decided by resolver.resolve on the snapshot.
local function item_totals(snap)
  local totals = {}
  for _, sec in ipairs(snap.sections) do
    local tag = sec.tag
    if sec.active and tag then
      for _, filter in ipairs(sec.filters) do
        local t = totals[filter.key]
        if not t then
          t = { reserve = 0, cargo = 0, depot = 0 }
          totals[filter.key] = t
        end
        local n = resolver.amount(filter, sec.multiplier)
        if tag.kind == 'reserve' then
          t.reserve = t.reserve + n
        elseif tag.kind == 'cargo' then
          t.cargo = t.cargo + n
        elseif tag.kind == 'depot' and tags.depot_active_at(tag, snap.location) then
          t.depot = t.depot + n
        end
      end
    end
  end
  return totals
end

--- Items the resolver allows giving: cargo sections open at this orbit —
--- same as resolver.resolve; the depot hold reason is derived from it too.
local function giving_keys(snap)
  local giving = {}
  for _, sec in ipairs(snap.sections) do
    local tag = sec.tag
    if sec.active and tag and tag.kind == 'cargo' and tag.dests ~= nil and tags.cargo_open_at(tag, snap.location) then
      for _, filter in ipairs(sec.filters) do
        giving[filter.key] = true
      end
    end
  end
  return giving
end

--- Per-group details: a short collapsed status line and full item rows.
local function build_details(snap, saved, cargo_here)
  local location = snap.location
  local released = saved and saved.released or {}
  local totals = item_totals(snap)
  local giving = giving_keys(snap)
  local result = resolver.resolve(snap, cargo_here)
  local by_index = {}
  for _, section in ipairs(snap.sections) do
    local entry = { index = section.index }
    if section.tag then
      -- "Disabled until departure" — about a section the mod holds and the
      -- player has not re-enabled; a re-enabled section lives by its tag.
      local held = released[section.group] ~= nil and section.vanilla_active ~= true
      local kind, caption = group_state(section.tag, location, held, snap_items(section), snap.hub.providing_to_other_platforms)
      -- The section is disabled by the player (not the mod): whatever the
      -- tag promises, the section does nothing — "disabled".
      if section.active ~= true and not held then
        kind, caption = 'inactive', { constants.PREFIX .. '.now-inactive' }
      elseif managed_depot(section.tag) then
        for _, filter in ipairs(section.filters) do
          if snap.depot_conflicts and snap.depot_conflicts[filter.key] then
            kind, caption = 'warn', { constants.PREFIX .. '.now-depot-conflict' }
            break
          end
        end
      end
      entry.collapsed = { icon = icon(kind), caption = caption }
      entry.items = {}
      for _, filter in ipairs(section.filters) do
        local name, quality = own_section.split(filter.key)
        local item_kind, status = item_status(snap, result, filter.key, giving, cargo_here)
        local can_give = not (result.locks[filter.key] or result.transit[filter.key])
        if managed_depot(section.tag) then
          local conflict = snap.depot_conflicts and snap.depot_conflicts[filter.key]
          can_give = section.active == true and conflict == nil
            and depot_output(section.tag, location, snap.hub.providing_to_other_platforms)
          if section.active ~= true then
            item_kind, status = 'inactive', { constants.PREFIX .. '.now-inactive' }
          elseif conflict then
            item_kind, status = 'warn', conflict_caption(conflict)
          elseif not tags.depot_active_at(section.tag, location) then
            item_kind, status = 'held', { constants.PREFIX .. '.details-depot-managed-held' }
          else
            item_kind, status = can_give and 'giving' or 'held', { constants.PREFIX .. '.details-depot-controlled' }
          end
        end
        local t = totals[filter.key]
        entry.items[#entry.items + 1] = {
          name = name,
          quality = quality,
          count = snap.contents[filter.key] or 0,
          icon = icon(item_kind),
          phrase = detail_model.item_phrase(section.tag, location, filter, section.multiplier),
          status = status,
          amounts = { constants.PREFIX .. '.details-amounts',
            snap.contents[filter.key] or 0,
            t and t.reserve or 0,
            t and t.cargo or 0,
            t and t.depot or 0,
            snap.incoming[filter.key] or 0,
            { constants.PREFIX .. (can_give and 'details-yes' or 'details-no') },
          },
        }
      end
    else
      -- Untagged section: vanilla cargo is described by its filters at depot
      -- orbits — the resolver looks for it there for transit (fact V-01a,
      -- entity `engine-space-platforms`).
      local on_depot = depot_orbit(snap.platform)
      local sources = {}
      for _, filter in ipairs(section.filters) do
        local source = filter.request_from or 'planet'
        if filter.import_from and source == 'planet' then
          sources[filter.import_from] = true
        end
      end
      entry.items = {}
      if on_depot and next(sources) then
        local offered = location ~= nil
        for name in pairs(sources) do
          offered = offered and name ~= location
        end
        entry.collapsed = { icon = icon(offered and 'giving' or 'held'), caption = { constants.PREFIX .. '.details-cargo-vanilla', places_rich(sources) } }
      else
        -- A stable row instead of emptiness: group row heights do not jump
        -- when a depot arrives at or leaves the orbit.
        entry.collapsed = { icon = '', caption = { constants.PREFIX .. '.details-none' } }
      end
      for _, filter in ipairs(section.filters) do
        local name, quality = own_section.split(filter.key)
        local source = filter.request_from or 'planet'
        local item_kind, status
        if result.locks[filter.key] then
          item_kind, status = 'held', { constants.PREFIX .. '.' .. held_reason(snap, filter.key, giving, cargo_here) }
        elseif filter.import_from and source == 'planet' and filter.import_from ~= location then
          item_kind, status = 'giving', { constants.PREFIX .. '.details-st-giving' }
        elseif (filter.import_from and source == 'planet') or source ~= 'planet' then
          -- Import from the current planet is still filling up; vanilla
          -- never gives with a platforms source (V-01b).
          item_kind = 'held'
        else
          -- A "Planet" request without import gives, same as no request
          -- (V-01a).
          item_kind, status = 'giving', { constants.PREFIX .. '.details-st-giving' }
        end
        local phrase
        if on_depot then
          phrase = detail_model.item_phrase(nil, location, filter, section.multiplier)
        else
          phrase = { constants.PREFIX .. '.details-none' }
        end
        local t = totals[filter.key]
        entry.items[#entry.items + 1] = {
          name = name,
          quality = quality,
          count = snap.contents[filter.key] or 0,
          icon = icon(item_kind),
          phrase = phrase,
          status = status,
          amounts = { constants.PREFIX .. '.details-amounts',
            snap.contents[filter.key] or 0,
            t and t.reserve or 0,
            t and t.cargo or 0,
            t and t.depot or 0,
            snap.incoming[filter.key] or 0,
            (result.locks[filter.key] or result.transit[filter.key]) and { constants.PREFIX .. '.details-no' } or { constants.PREFIX .. '.details-yes' },
          },
        }
      end
    end
    by_index[section.index] = entry
  end
  return by_index
end

--- "Giving on this orbit": one row per tagged group plus exceptions
--- aggregated by state kind.
local function build_now(snap, saved)
  local state = own_state(saved)
  local location = snap.location
  local released = saved and saved.released or {}
  local rows = {}
  local expected = {}
  local reserved = {}
  local first_item = {}
  local blocked_give = {}
  local blocked_drop = {}
  local row_covered = {}
  local managed = {}
  local conflicts = snap.depot_conflicts or {}
  for _, section in ipairs(snap.sections) do
    local tag = section.tag
    if tag then
      local items = snap_items(section)
      -- Vanilla checkbox: a player-disabled section does nothing — it gets
      -- its own "disabled" row and its items promise nothing.
      local released_by_mod = released[section.group] ~= nil
      local disabled = section.active ~= true and not released_by_mod
      local kind, caption, covered
      if disabled then
        kind, caption = 'inactive', { constants.PREFIX .. '.now-inactive' }
      else
        kind, caption, covered = group_state(tag, location, released_by_mod and section.vanilla_active ~= true, items, snap.hub.providing_to_other_platforms)
        if managed_depot(tag) then
          for _, filter in ipairs(section.filters) do
            if conflicts[filter.key] then
              kind, caption = 'warn', { constants.PREFIX .. '.now-depot-conflict' }
              break
            end
          end
        end
      end
      rows[#rows + 1] = { group = section.group, icon = icon(kind), caption = caption, anchor = items[1] }
      if not disabled then
        local on_duty = tag.kind == 'depot' and tags.depot_active_at(tag, location)
        for _, item in ipairs(items) do
          local key = own_section.key(item.name, item.quality)
          first_item[key] = first_item[key] or item
          if managed_depot(tag) then
            managed[key] = true
          end
          if tag.kind == 'reserve' then
            reserved[key] = true
          end
          if covered then
            row_covered[key] = true
          end
          if on_duty and not managed_depot(tag) then
            local give, drop = tags.source_problems(item, location)
            blocked_give[key] = blocked_give[key] or give
            blocked_drop[key] = blocked_drop[key] or drop
          end
          if expected[key] ~= 'held' then
            expected[key] = (kind == 'held') and 'held' or 'open'
          end
        end
      end
    end
  end
  -- Exceptions are aggregated by state kind: one row per kind with an item
  -- icon grid — a wall of identical explanations shrinks to a few rows.
  local exceptions = {}
  local by_type = {}
  for key, item in pairs(first_item) do
    local text = nil
    local kind = nil
    -- The mod's own states come first: transit and locks explain what the
    -- mod does with the item; the depot source trap is about vanilla giving
    -- and dropping.
    if conflicts[key] then
      kind, text = 'warn', conflict_caption(conflicts[key])
    elseif managed[key] then
      -- Private guards shadow vanilla, not explicit managed-depot deliveries.
      -- They must not be captioned as "yields to cargo" or a source trap.
    elseif state.transit[key] then
      kind, text = 'transit', { constants.PREFIX .. '.now-ex-transit' }
    elseif state.locks[key] and expected[key] == 'open' then
      kind = 'held'
      text = reserved[key] and { constants.PREFIX .. '.now-ex-reserve-left' } or { constants.PREFIX .. '.now-ex-yield' }
    elseif not state.locks[key] and expected[key] == 'held' and reserved[key] then
      kind, text = 'giving', { constants.PREFIX .. '.now-ex-over-reserve' }
    else
      local give_marked = blocked_give[key] and not row_covered[key]
      if give_marked and blocked_drop[key] then
        kind, text = 'warn', { constants.PREFIX .. '.now-depot-no-both' }
      elseif give_marked then
        kind, text = 'warn', { constants.PREFIX .. '.now-depot-no-give' }
      elseif blocked_drop[key] then
        kind, text = 'warn', { constants.PREFIX .. '.now-depot-no-drop' }
      end
    end
    if text then
      local type_key = conflicts[key] and ('conflict:' .. conflicts[key]) or tostring(text[1])
      local bucket = by_type[type_key]
      if not bucket then
        bucket = { icon = icon(kind), text = text, items = {}, sort = type_key }
        by_type[type_key] = bucket
        exceptions[#exceptions + 1] = bucket
      end
      bucket.items[#bucket.items + 1] = { name = item.name, quality = item.quality, count = snap.contents[key] or 0 }
    end
  end
  for _, bucket in ipairs(exceptions) do
    table.sort(bucket.items, function(a, b)
      return (a.name .. '|' .. (a.quality or '')) < (b.name .. '|' .. (b.quality or ''))
    end)
  end
  table.sort(exceptions, function(a, b) return a.sort < b.sort end)
  return rows, exceptions
end

--- Full exception item list as rich text — the tooltip of a kind row.
--- A localised string is limited to 20 parameters: the list is split into
--- chunks of 10 items, chunks nest into each other in groups of 10.
local function items_tooltip(entries)
  local leaves = {}
  local leaf = { '' }
  for _, one in ipairs(entries) do
    if #leaf > 1 then
      leaf[#leaf + 1] = ', '
    end
    leaf[#leaf + 1] = '[item=' .. one.name .. (one.quality and (',quality=' .. one.quality) or '') .. ']'
    if #leaf > 17 then
      leaves[#leaves + 1] = leaf
      leaf = { '' }
    end
  end
  if #leaf > 1 then
    leaves[#leaves + 1] = leaf
  end
  if #leaves == 0 then
    return { '' }
  end
  local function join(list)
    if #list == 1 then
      return list[1]
    end
    local grouped = {}
    for start = 1, #list, 10 do
      local node = { '' }
      for offset = 0, 9 do
        local part = list[start + offset]
        if part == nil then
          break
        end
        if #node > 1 then
          node[#node + 1] = ', '
        end
        node[#node + 1] = part
      end
      grouped[#grouped + 1] = node
    end
    return join(grouped)
  end
  return { '', join(leaves) }
end

--- Raw section filters with item values — for source-trap warnings.
local function item_filters(section)
  local list = {}
  for _, slot in pairs(section.filters) do
    local value = slot.value
    if value and value.name and (value.type == nil or value.type == 'item') and prototypes.item[value.name] then
      list[#list + 1] = {
        name = value.name,
        quality = quality_of(value),
        request_from = slot.request_from,
        import_from = name_of(slot.import_from),
      }
    end
  end
  return list
end

local function giving_tags(hub)
  local sections = hub.get_logistic_sections()
  for index = 1, sections.sections_count do
    local tag = tags.parse(sections.get_section(index).group)
    if tag and ((tag.kind == 'depot' and (tag.direction == nil or tag.proxy == true))
      or (tag.kind == 'cargo' and tag.dests)) then
      return true
    end
  end
  return false
end

--- Source traps in the hub's depot sections — for red warnings.
local function depot_source_problems(hub, location)
  local give, drop = false, false
  local sections = hub.get_logistic_sections()
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    if section.is_manual and not controller.is_service(section.group) then
      local tag = tags.parse(section.group)
      if tag and tag.kind == 'depot' and not managed_depot(tag) then
        for _, item in ipairs(item_filters(section)) do
          local item_give, item_drop = tags.source_problems(item, location)
          give = give or item_give
          drop = drop or item_drop
        end
      end
    end
  end
  return give, drop
end

--- Red warnings: disabled providing and depot source traps. `name` is the
--- element name the acceptance scenario looks for.
local function build_warnings(hub, snap)
  local out = {}
  if not hub.providing_to_other_platforms and giving_tags(hub) then
    out[#out + 1] = { name = 'shm_ol_warning', caption = { constants.PREFIX .. '.warning-providing' } }
  end
  local platform = hub.surface.platform
  local location = platform and platform.space_location and platform.space_location.name
  local give, drop = depot_source_problems(hub, location)
  if give then
    out[#out + 1] = { name = 'shm_ol_warning_depot_source', caption = { constants.PREFIX .. '.warning-depot-source' } }
  end
  if drop then
    out[#out + 1] = { name = 'shm_ol_warning_depot_drop', caption = { constants.PREFIX .. '.warning-depot-drop' } }
  end
  local conflicts = snap.depot_conflicts or {}
  local keys = {}
  for key in pairs(conflicts) do keys[#keys + 1] = key end
  table.sort(keys)
  for _, key in ipairs(keys) do
    local name, quality = own_section.split(key)
    local item = '[item=' .. name .. (quality and (',quality=' .. quality) or '') .. ']'
    out[#out + 1] = {
      name = 'shm_ol_warning_depot_conflict_' .. key,
      caption = { constants.PREFIX .. '.warning-depot-conflict', item, conflict_caption(conflicts[key]) },
    }
  end
  return out
end

--- Section rows of the detail: buckets of same-named groups with a
--- representative, the unapplied-choice inputs and per-group details.
function detail_model.build_sections(snap, hub, saved, cargo_here)
  local details = build_details(snap, saved, cargo_here)
  local buckets = {}
  local order = {}
  for _, section in ipairs(snap.sections) do
    -- Unnamed sections do not merge: each keeps its index in the row name.
    local key = section.group ~= '' and section.group or '#' .. section.index
    local bucket = buckets[key]
    if not bucket then
      bucket = { sections = {}, representative = section }
      buckets[key] = bucket
      order[#order + 1] = key
    end
    bucket.sections[#bucket.sections + 1] = section
    -- Prefer a live vanilla checkbox, then a logically active section: for a
    -- managed depot the mod unchecks the original box on every member.
    if (bucket.representative.vanilla_active ~= true and section.vanilla_active)
      or (bucket.representative.active ~= true and section.active) then
      bucket.representative = section
    end
  end
  local rows = {}
  for _, key in ipairs(order) do
    local bucket = buckets[key]
    local section = bucket.representative
    -- [FROZEN] Supply lines cannot own sections anymore.
    local owner = nil
    local caption = section.group ~= '' and section.group or { constants.PREFIX .. '.section-unnamed', section.index }
    if #bucket.sections > 1 then
      caption = { '', caption, ' ×' .. #bucket.sections }
    end
    local places = nil
    if section.tag == nil or section.tag.kind ~= 'reserve' then
      -- Reserve has no places: the picker is hidden for reserve-tagged rows.
      local set = section.tag and (section.tag.dests or section.tag.orbits) or {}
      local names = {}
      for name in pairs(set) do
        names[#names + 1] = name
      end
      table.sort(names)
      places = names
    end
    local depot = nil
    if section.tag and section.tag.kind == 'depot' then
      local tag = section.tag
      depot = {
        up = tag.direction ~= 'down',
        proxy = tag.direction == nil or tag.proxy == true,
        legacy = tag.direction == nil,
        locked = owner ~= nil,
      }
    end
    rows[#rows + 1] = {
      index = section.index,
      group = section.group,
      caption = caption,
      released_mark = saved and saved.released and saved.released[section.group] ~= nil and section.vanilla_active ~= true or false,
      locked_caption = owner and { constants.PREFIX .. '.section-of-line', owner.name } or nil,
      purpose_index = purpose_index_of(section.tag),
      tag_text = section.tag and tags.format(section.tag) or '',
      places = places,
      depot = depot,
      entry = details[section.index],
    }
  end
  return rows
end

--- Everything the detail area renders, computed from one snapshot.
function detail_model.build(platform, snap, saved)
  local hub = snap.hub
  local cargo_here = orbit_cargo(platform)
  local now_rows, now_exceptions = build_now(snap, saved)
  for _, bucket in ipairs(now_exceptions) do
    bucket.tooltip = items_tooltip(bucket.items)
  end
  return {
    location = snap.location,
    warnings = build_warnings(hub, snap),
    sections = detail_model.build_sections(snap, hub, saved, cargo_here),
    now_rows = now_rows,
    now_exceptions = now_exceptions,
  }
end

return detail_model
