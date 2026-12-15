local LOCALISATION_PARAMETERS = 20
local STATUS_ICONS = {
  working = 'utility/status_working',
  held = 'utility/status_yellow',
  off = 'utility/status_blue',
}

local item = require('prototypes.item')
local filters = require('prototypes.filters')
local planet_supply = require('prototypes.planet_supply')
local constants = require('src.gui.modal.shared.constants')

local detail_model = {}
local quota_views = setmetatable({}, { __mode = 'k' })

local function assignment_caption(filter)
  return filter.name and filter.name ~= '' and filter.name or { constants.PREFIX .. '.assignment-unnamed', filter.id }
end

local function join_lines(lines)
  while #lines > 1 do
    local chunks = {}
    for first = 1, #lines, LOCALISATION_PARAMETERS do
      local chunk = { '' }
      for i = first, math.min(first + LOCALISATION_PARAMETERS - 1, #lines) do
        chunk[#chunk + 1] = lines[i]
      end
      chunks[#chunks + 1] = chunk
    end
    lines = chunks
  end
  return lines[1]
end

local function shared_view(quota, assignments, version)
  if not quota then return nil end
  local cached = quota_views[quota]
  if cached and cached.version == version then return cached.view end
  local ids, lines = {}, {}
  for id in pairs(quota.by_id) do ids[#ids + 1] = id end
  table.sort(ids)
  for index, id in ipairs(ids) do
    lines[index] = { '', assignment_caption(assignments[id]), ' — ', quota.by_id[id], '\n' }
  end
  local view = {
    total = quota.total,
    tooltip = { constants.PREFIX .. '.board-shared-target', quota.total, join_lines(lines) },
  }
  quota_views[quota] = { version = version, view = view }
  return view
end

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
  for position, block in ipairs(row.blocks or {}) do
    block.index = block.index or position
    if not block.guard or block.guard.token == nil then
      block.guard = filters.block_guard(block, block.index)
    end
  end
end

local function assignment_rows(platform, snap, planet_supplies)
  local order, by_id = filters.editor_assignments(platform)
  local version = filters.version(platform)
  local rows = {}
  for _, id in ipairs(order) do
    local filter = by_id[id]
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
      notices[#notices + 1] = { kind = 'rejected', item = name, quality = quality, key = notice.item,
        other = notice.other, reason = notice.reason, other_caption = notice.other_caption,
        other_platform_index = notice.other_platform_index, other_platform_name = notice.other_platform_name }
    end
    table.sort(notices, function(a, b)
      return a.kind == b.kind and a.key < b.key or a.kind < b.kind
    end)
    for _, line in ipairs(notices) do
      if line.other_platform_index then
        line.other_caption = line.other_caption or { constants.PREFIX .. '.assignment-unnamed', line.other }
      else
        local holder = by_id[line.other]
        if holder and line.kind == 'duplicate' then line.reason = filters.conflict_reason(filter, holder) end
        line.other_caption = holder and assignment_caption(holder) or tostring(line.other)
      end
    end
    local blocks = {}
    local has_shared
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
            on_planet = planet_supply.available(planet_supplies, platform.force, snap.location, entry, key)
          end
          local shared = shared_view(filters.shared_quota(platform, id, key), by_id, version)
          if shared then has_shared = true end
          live[key] = {
            label = prototype and prototype.localised_name or entry.name,
            stored = snap.contents[key] or 0,
            incoming = snap.incoming[key] or 0,
            on_planet = on_planet,
            shared = shared,
          }
        end
      end
      blocks[block.editor_position or index] = {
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
      caption = assignment_caption(filter),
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
      shared_incoming = has_shared,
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
