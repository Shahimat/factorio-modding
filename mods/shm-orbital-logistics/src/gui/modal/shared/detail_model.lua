local STATUS_ICONS = {
  working = 'utility/status_working',
  held = 'utility/status_yellow',
  off = 'utility/status_blue',
}

local item = require('prototypes.item')
local filters = require('prototypes.filters')
local constants = require('src.gui.modal.shared.constants')

local detail_model = {}

local function status_of(filter, location)
  local prefix = constants.PREFIX
  if location == nil then
    return 'off', { prefix .. '.state-flight-' .. filter.kind }
  end
  if filter.kind == 'reserve' then
    if filters.takes_from_planet(filter, location) or filters.takes_pods(filter, location) then
      return 'held', { prefix .. '.state-reserve-' .. filter.source }
    end
    return 'held', { prefix .. '.state-reserve-held' }
  end
  if filter.kind == 'transport' then
    local intake = filters.takes_from_planet(filter, location)
    local give = filters.gives_to_pad(filter, location)
    local give_pods = filters.transport_gives(filter, location)
    if intake and (give or give_pods) then
      return 'working', { prefix .. (give and '.state-transport-both' or '.state-transport-both-platforms') }
    end
    if give or give_pods then
      local open = next(filter.to) == nil
      local key
      if give then
        key = open and '.state-transport-open' or '.state-transport-dest'
      else
        key = open and '.state-transport-open-platforms' or '.state-transport-dest-platforms'
      end
      return 'working', { prefix .. key }
    end
    if intake then
      return 'held', { prefix .. '.state-transport-source' }
    end
    return 'held', { prefix .. '.state-transport-held' }
  end
  if not filters.working(filter, location) then
    return 'held', { prefix .. '.state-depot-held' }
  end
  if filter.supply == 'planet' then
    return 'working', { prefix .. (filter.proxy and '.state-depot-down-proxy' or '.state-depot-down') }
  end
  return 'working', { prefix .. (filter.proxy and '.state-depot-up-proxy' or '.state-depot-up') }
end

local function include_place(options, name)
  if not options[name] then
    local place = prototypes.space_location[name]
    options[name] = {
      sprite = place and ('space-location/' .. name) or 'utility/questionmark',
      label = place and place.localised_name or name,
    }
  end
end

local function place_names(set, options)
  local names = {}
  for name in pairs(set or {}) do
    names[#names + 1] = name
    include_place(options, name)
  end
  table.sort(names)
  return names
end

function detail_model.restore_row(row, force_name)
  row.force_name, row.place_options = force_name, {}
  for _, name in ipairs(row.from_names or {}) do include_place(row.place_options, name) end
  for _, name in ipairs(row.to_names or {}) do include_place(row.place_options, name) end
  for index, block in ipairs(row.blocks or {}) do block.guard = filters.block_guard(block, index) end
end

local function read_planet_supply(force, location)
  local planet = game.planets and game.planets[location]
  if not planet then return false end
  local supply = { networks = {}, counts = {} }
  local surface = planet.surface
  if not surface then return supply end
  for _, silo in ipairs(surface.find_entities_filtered{ type = 'rocket-silo', force = force }) do
    if silo.use_transitional_requests then
      local point = silo.get_logistic_point(defines.logistic_member_index.rocket_silo_requester)
      local network = point and point.valid and point.logistic_network
      if network and network.valid then supply.networks[network.network_id] = network end
    end
  end
  return supply
end

local function available_on_planet(supplies, force, location, entry, key)
  local supply = supplies[location]
  if supply == nil then
    supply = read_planet_supply(force, location)
    supplies[location] = supply
  end
  if not supply then return nil end
  local count = supply.counts[key]
  if count == nil then
    count = 0
    local pair = { name = entry.name, quality = item.quality_of(entry) }
    for _, network in pairs(supply.networks) do
      count = math.max(count, network.get_item_count(pair))
    end
    supply.counts[key] = count
  end
  return count
end

local function assignment_rows(platform, snap, planet_supplies)
  local assignments = filters.list(platform)
  local by_id = {}
  local rows = {}
  for _, filter in ipairs(assignments) do
    by_id[filter.id] = filter
  end
  for _, filter in ipairs(assignments) do
    local id = filter.id
    local incoming = 0
    for _, quota in ipairs(filter.items) do
      incoming = incoming + (snap.incoming[item.key_of(quota)] or 0)
    end
    local status, caption = status_of(filter, snap.location)
    local at_source = filters.takes_from_planet(filter, snap.location)
    local intake_open = at_source or filters.takes_pods(filter, snap.location)
    local planet_intake = at_source and filters.planet_intake(filter)
    local notices = {}
    for key, holder in pairs(filter.duplicates or {}) do
      local name, quality = item.split(key)
      notices[#notices + 1] = { kind = 'duplicate', item = name, quality = quality, key = key, other = holder }
    end
    local notice = filters.notice(platform, id)
    if notice then
      local name, quality = item.split(notice.item)
      notices[#notices + 1] = { kind = 'rejected', item = name, quality = quality, key = notice.item, other = notice.other }
    end
    table.sort(notices, function(a, b)
      return a.kind == b.kind and a.key < b.key or a.kind < b.kind
    end)
    for _, line in ipairs(notices) do
      local holder = by_id[line.other]
      line.other_caption = holder and (holder.name ~= '' and holder.name or { constants.PREFIX .. '.assignment-unnamed', line.other })
        or tostring(line.other)
    end
    local blocks = {}
    for index, block in ipairs(filters.blocks_of(filter)) do
      local active = block.active ~= false
      local items = filters.block_items(platform, block)
      local live = {}
      for _, entry in ipairs(items or {}) do
        local key = item.key_of(entry)
        if entry.name and live[key] == nil then
          local prototype = prototypes.item[entry.name]
          local on_planet
          if active and planet_intake and prototype and prototypes.quality[item.quality_of(entry)] then
            on_planet = available_on_planet(planet_supplies, platform.force, snap.location, entry, key)
          end
          live[key] = {
            label = prototype and prototype.localised_name or entry.name,
            stored = snap.contents[key] or 0,
            incoming = snap.incoming[key] or 0,
            on_planet = on_planet,
          }
        end
      end
      blocks[index] = {
        index = index,
        guard = filters.block_guard(block, index),
        group = block.group,
        active = active,
        items = items or {},
        missing = block.group ~= nil and items == nil,
        live = live,
      }
    end
    local place_options = {}
    local from_names = place_names(filter.from, place_options)
    local to_names = place_names(filter.to, place_options)
    rows[#rows + 1] = {
      index = id,
      force_name = platform.force.name,
      name = filter.name,
      caption = filter.name ~= '' and filter.name or { constants.PREFIX .. '.assignment-unnamed', id },
      tooltip = { constants.PREFIX .. '.assignment-tooltip-' .. filter.kind, { constants.PREFIX .. '.kind-' .. filter.kind } },
      kind = filter.kind,
      from_names = from_names,
      to_names = to_names,
      place_options = place_options,
      source = filter.source,
      sink = filters.sink_of(filter),
      proxy = filter.proxy,
      supply = filter.supply,
      blocks = blocks,
      broken = filter.broken ~= nil,
      notices = notices,
      status_icon = '[img=' .. STATUS_ICONS[status] .. ']',
      status_caption = caption,
      intake_open = intake_open == true,
      incoming = incoming,
    }
  end
  return rows
end

function detail_model.project(rows, warnings)
  local list, assignments = {}, {}
  for index, row in ipairs(rows) do
    list[index] = { index = row.index, name = row.name, caption = row.caption, tooltip = row.tooltip, kind = row.kind }
    assignments[row.index] = row
  end
  return { list = list, assignments = assignments, warnings = warnings }
end

function detail_model.build(platform, snap, planet_supplies)
  return detail_model.project(assignment_rows(platform, snap, planet_supplies or {}))
end

return detail_model
