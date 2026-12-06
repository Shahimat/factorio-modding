local SETTING = 'shm-orbital-logistics-enabled'
local EMPTY = {}
local vanilla_groups = require('prototypes.vanilla_groups')
local pods = require('prototypes.pods')
local item = require('prototypes.item')
local board = require('prototypes.board')

local filters = {}

filters.SETTING = SETTING
filters.PREFIX = '⚙ Orbital Logistics — v2 '
filters.KINDS = { reserve = true, transport = true, depot = true }
filters.SOURCES = { planet = true, platforms = true, any = true }
filters.SINKS = { planet = true, platforms = true, any = true }
filters.HOLD = 'hold'
filters.LEGACY_ROLES = { pull = true, lock = true, req = true }
filters.changed_hook = nil

local function name_of(value)
  return type(value) == 'string' and value or value and value.name
end

local function sorted_names(set)
  local names = {}
  for name in pairs(set or {}) do
    names[#names + 1] = name
  end
  table.sort(names)
  return names
end

filters.sorted_names = sorted_names

function filters.req_role(place)
  return 'req_' .. place
end

function filters.role_parts(role)
  local place = string.match(role, '^req_([%w_-]+)$')
  if place then
    return 'req', place
  end
  return role, nil
end

function filters.group_name(platform_index, filter, role)
  return filters.PREFIX .. 'p' .. platform_index .. ' f' .. filter.id .. ' '
    .. filter.kind .. ' ' .. role .. ' · ' .. (filter.name or '')
end

local PATTERN = '^⚙ Orbital Logistics — v2 p(%-?%d+) f(%-?%d+) (%a+) ([%w_-]+) · (.*)$'

function filters.parse(group)
  if type(group) ~= 'string' then
    return nil
  end
  local platform_index, id, kind, role, name = string.match(group, PATTERN)
  if not platform_index or not filters.KINDS[kind] then
    return nil
  end
  local base, place = filters.role_parts(role)
  return {
    platform_index = tonumber(platform_index),
    id = tonumber(id),
    kind = kind,
    role = role,
    base = base,
    place = place,
    name = name,
  }
end

function filters.is_service(group)
  return type(group) == 'string' and string.sub(group, 1, #filters.PREFIX) == filters.PREFIX
end

local function managed()
  storage.v2 = storage.v2 or {}
  return storage.v2
end

local function registry_entry(platform)
  local registry = managed()
  registry[platform.index] = registry[platform.index] or {
    next_id = 1, filters = {}, sections = {}, applied_location = false,
  }
  return registry[platform.index]
end

local function entry_of(platform)
  return storage.v2 and storage.v2[platform.index]
end

local function assignment(platform, id)
  local entry = entry_of(platform)
  return entry and entry.filters[id]
end

function filters.enabled()
  return settings.global[SETTING].value == true
end

function filters.version(platform)
  local entry = entry_of(platform)
  if entry and next(entry.filters) then
    return entry.version or 0
  end
end

function filters.managed(platform)
  return filters.version(platform) ~= nil
end

function filters.next_id(platform)
  local entry = entry_of(platform)
  if not entry then return 1 end
  if entry.next_id then return entry.next_id end
  local n = 1
  for id in pairs(entry.filters) do
    n = math.max(n, id + 1)
  end
  return n
end

function filters.each(platform)
  local entry = entry_of(platform)
  return pairs(entry and entry.filters or EMPTY)
end

function filters.list(platform)
  local list = {}
  for _, filter in filters.each(platform) do
    list[#list + 1] = filter
  end
  table.sort(list, function(a, b) return a.id < b.id end)
  return list
end

function filters.blocks_of(filter)
  if filter.blocks then
    return filter.blocks
  end
  return { { group = nil, active = true, items = filter.items or {} } }
end

function filters.copy_blocks(filter)
  local blocks = {}
  for index, block in ipairs(filters.blocks_of(filter)) do
    local copy = { group = block.group, active = block.active ~= false, token = block.token or -index }
    if not block.group then
      local items = {}
      for position, entry in ipairs(block.items or {}) do
        items[position] = board.copy_entry(entry, entry.pos)
      end
      copy.items = items
    end
    blocks[index] = copy
  end
  return blocks
end

function filters.block(platform, id, index, expected)
  local filter = assignment(platform, id)
  local block = filter and filters.blocks_of(filter)[index]
  if not block then
    return nil
  end
  if expected and (expected.group ~= (block.group or '')
    or expected.token ~= nil and expected.token ~= (block.token or -index)) then
    return nil
  end
  return block
end

function filters.block_guard(block, index)
  return { group = block.group or '', token = block.token or -index }
end

function filters.block_items(platform, block)
  if block.group then
    local force = platform.force
    if not force then
      local hub = platform.hub
      force = hub and hub.valid and hub.force
    end
    return force and vanilla_groups.read(force, block.group) or nil
  end
  return block.items or {}
end

function filters.resolve(platform, filter)
  local merged, by_key = {}, {}
  for _, block in ipairs(filters.blocks_of(filter)) do
    local items
    if block.active ~= false then
      items = filters.block_items(platform, block)
    end
    for _, entry in ipairs(items or EMPTY) do
      local min = math.max(0, math.floor(entry.min or 0))
      local key = item.key_of(entry)
      local existing = by_key[key]
      if existing then
        existing.min = math.max(existing.min, min)
      else
        local copy = { name = entry.name, quality = item.quality_of(entry), min = min }
        by_key[key] = copy
        merged[#merged + 1] = copy
      end
    end
  end
  return merged
end

local function copy_input(filter)
  local items = {}
  for _, entry in ipairs(filter.items or {}) do
    items[#items + 1] = board.copy_entry(entry, entry.pos)
  end
  local from, to = {}, {}
  for name in pairs(filter.from or {}) do
    from[name] = true
  end
  for name in pairs(filter.to or {}) do
    to[name] = true
  end
  return {
    id = filter.id, name = filter.name, kind = filter.kind,
    from = from, to = to, source = filter.source, sink = filter.sink, proxy = filter.proxy,
    supply = filter.supply, items = items, blocks = filter.blocks,
  }
end

function filters.own_items(resolved, id)
  local own, duplicates = {}, {}
  for _, entry_item in ipairs(resolved[id] or {}) do
    local holder = filters.item_owner_of(resolved, item.key_of(entry_item), id)
    if holder and holder < id then
      duplicates[item.key_of(entry_item)] = holder
    else
      own[#own + 1] = entry_item
    end
  end
  return own, duplicates
end

function filters.item_owner_of(resolved, key, except)
  local owner
  for other_id, items in pairs(resolved) do
    if other_id ~= except then
      for _, entry_item in ipairs(items) do
        if item.key_of(entry_item) == key and (not owner or other_id < owner) then
          owner = other_id
        end
      end
    end
  end
  return owner
end

function filters.foreign_of(resolved, id, items)
  local foreign = {}
  for _, entry_item in ipairs(items or {}) do
    if entry_item.name then
      local key = item.key_of(entry_item)
      local holder = filters.item_owner_of(resolved, key)
      if holder and holder ~= id then
        foreign[key] = holder
      end
    end
  end
  return foreign
end

local function same_items(a, b)
  if #a ~= #(b or {}) then
    return false
  end
  for index, entry in ipairs(a) do
    local other = b[index]
    if not other or item.key_of(entry) ~= item.key_of(other) or other.min ~= entry.min then
      return false
    end
  end
  return true
end

local function same_map(a, b)
  a, b = a or {}, b or {}
  for name in pairs(a) do
    if b[name] ~= a[name] then
      return false
    end
  end
  for name in pairs(b) do
    if a[name] ~= b[name] then
      return false
    end
  end
  return true
end

function filters.resolve_all(platform)
  local resolved = {}
  for id, filter in filters.each(platform) do
    resolved[id] = filters.resolve(platform, filter)
  end
  return resolved
end

function filters.foreign_items(platform, id, items)
  return filters.foreign_of(filters.resolve_all(platform), id, items)
end

function filters.item_owner(platform, key)
  return filters.item_owner_of(filters.resolve_all(platform), key, nil)
end

local function platform_notices(platform, create)
  local all = storage.v2_notices
  if create then
    all = all or {}
    storage.v2_notices = all
    all[platform.force.name] = all[platform.force.name] or {}
    local force = all[platform.force.name]
    force[platform.index] = force[platform.index] or {}
  end
  local force = all and all[platform.force.name]
  return force and force[platform.index]
end

function filters.notice(platform, id)
  local notices = platform_notices(platform)
  local notice = notices and notices[id]
  if notice then
    local holder = filters.item_owner(platform, notice.item)
    if holder and holder ~= id then
      return { item = notice.item, other = holder, tick = notice.tick }
    end
  end
end

function filters.reject_foreign(platform, id, items)
  if not items or not next(items) then
    return false
  end
  local foreign = filters.foreign_items(platform, id, items)
  for _, entry in ipairs(items) do
    local key = item.key_of(entry)
    if foreign[key] then
      platform_notices(platform, true)[id] = { item = key, other = foreign[key], tick = game.tick }
      return true
    end
  end
  return false
end

function filters.working(filter, location)
  if location == nil then
    return false
  end
  return next(filter.from) == nil or filter.from[location] == true
end

function filters.takes_from_planet(filter, location)
  if location == nil then
    return false
  end
  if filter.kind == 'depot' then
    return filter.supply == 'platform' and filters.working(filter, location)
  end
  return next(filter.from) == nil or filter.from[location] == true
end

local function at_destination(filter, location)
  if next(filter.to) == nil then
    return next(filter.from) == nil or filter.from[location] ~= true
  end
  return filter.to[location] == true
end

function filters.sink_of(filter)
  return filters.SINKS[filter.sink] and filter.sink or 'any'
end

function filters.gives_to_pad(filter, location)
  if location == nil or filter.kind == 'reserve' then
    return false
  end
  if filter.kind == 'depot' then
    return filter.supply == 'planet' and filters.working(filter, location)
  end
  return filters.sink_of(filter) ~= 'platforms' and at_destination(filter, location)
end

function filters.planet_intake(filter)
  if filter.kind == 'depot' then
    return filter.supply == 'platform'
  end
  return filter.source == 'planet' or filter.source == 'any'
end

function filters.pod_intake(filter)
  if filter.kind == 'depot' then
    return true
  end
  return filter.source == 'platforms' or filter.source == 'any'
end

function filters.takes_pods(filter, location)
  if location == nil or not filters.pod_intake(filter) then
    return false
  end
  if filter.kind == 'depot' then
    return filters.working(filter, location)
  end
  return next(filter.from) == nil or filter.from[location] == true
end

function filters.transport_gives(filter, location)
  return filter.kind == 'transport' and location ~= nil
    and filters.sink_of(filter) ~= 'planet' and at_destination(filter, location)
end

function filters.intake_planets(filter, planets)
  local names = sorted_names(filter.from)
  if #names > 0 then
    return names
  end
  return sorted_names(planets)
end

function filters.needs_deficit(filter, location)
  return filters.planet_intake(filter)
    and filters.takes_from_planet(filter, location)
    and filters.gives_to_pad(filter, location)
end

function filters.req_active(filter, place, location, deficit)
  if location == nil or location ~= place then
    return false
  end
  if filters.gives_to_pad(filter, location) then
    return deficit == true
  end
  return true
end

function filters.hold_active(filter, location, collectors)
  if location == nil then
    return true
  end
  if collectors and filter.kind == 'depot' and filter.proxy and filters.working(filter, location) then
    return true
  end
  if filters.gives_to_pad(filter, location) then
    return false
  end
  return not (filters.planet_intake(filter) and filters.takes_from_planet(filter, location))
end

function filters.hold_used(filter)
  return filter.kind ~= 'transport' or next(filter.to) ~= nil
end

function filters.compile(filter, planets)
  local items = filter.items or {}
  local plan = {}
  if #items == 0 then
    return plan
  end
  if filters.planet_intake(filter) then
    for _, place in ipairs(filters.intake_planets(filter, planets)) do
      local role = filters.req_role(place)
      local slots = {}
      for _, entry in ipairs(items) do
        slots[#slots + 1] = { name = entry.name, quality = item.quality_of(entry), min = entry.min or 0, import_from = place }
      end
      plan[role] = { role = role, place = place, slots = slots }
    end
  end
  if filters.hold_used(filter) then
    local slots = {}
    for _, entry in ipairs(items) do
      slots[#slots + 1] = { name = entry.name, quality = item.quality_of(entry), min = 0 }
    end
    plan[filters.HOLD] = { role = filters.HOLD, slots = slots }
  end
  return plan
end

function filters.all_planets()
  local planets = {}
  if prototypes and prototypes.space_location then
    for name, prototype in pairs(prototypes.space_location) do
      if prototype.map_gen_settings ~= nil then
        planets[name] = true
      end
    end
  end
  return planets
end

function filters.compiled(filter)
  if not filter.compiled then
    filter.compiled = filters.compile(filter, filters.all_planets())
  end
  return filter.compiled
end

function filters.written_roles(plan)
  local roles = {}
  for role, part in pairs(plan) do
    if #part.slots > 0 then
      roles[role] = true
    end
  end
  return roles
end

function filters.transition(previous, filter, platform_index)
  local moves = {}
  local before = previous and filters.written_roles(filters.compile(previous, filters.all_planets())) or {}
  local after = filters.written_roles(filters.compile(filter, filters.all_planets()))
  for _, role in ipairs(sorted_names(before)) do
    if not after[role] then
      moves[role] = 'drop'
    end
  end
  for _, role in ipairs(sorted_names(after)) do
    if before[role] and filters.group_name(platform_index, previous, role) ~= filters.group_name(platform_index, filter, role) then
      moves[role] = 'move'
    else
      moves[role] = 'write'
    end
  end
  for role in pairs(filters.LEGACY_ROLES) do
    moves[role] = 'drop'
  end
  return moves
end

function filters.deficit(filter, contents, incoming)
  local total = 0
  for _, entry in ipairs(filter.items or {}) do
    local key = item.key_of(entry)
    local have = (contents or {})[key] or 0
    local on_the_way = (incoming or {})[key] or 0
    total = total + math.max(0, (entry.min or 0) - have - on_the_way)
  end
  return total
end

local function normalize(filter)
  filter.kind = filters.KINDS[filter.kind] and filter.kind or nil
  filter.source = filters.SOURCES[filter.source] and filter.source or 'planet'
  filter.name = filter.name or ''
  filter.from = filter.from or {}
  filter.to = filter.to or {}
  filter.items = filter.items or {}
  filter.proxy = filter.proxy == true
  filter.supply = filter.supply == 'planet' and 'planet' or 'platform'
  filter.sink = filters.sink_of(filter)
  filter.compiled = nil
  filter.broken = nil
  local blocks = {}
  for index, block in ipairs(filters.blocks_of(filter)) do
    local copy = { group = type(block.group) == 'string' and block.group ~= '' and block.group or nil, active = block.active ~= false }
    if not copy.group then
      copy.items = {}
      for _, entry in ipairs(block.items or {}) do
        copy.items[#copy.items + 1] = { name = entry.name, quality = item.quality_of(entry), min = math.max(0, math.floor(entry.min or 0)), pos = math.floor(entry.pos or 0) }
        if copy.items[#copy.items].pos < 1 then
          copy.items[#copy.items].pos = nil
        end
      end
    end
    blocks[index] = copy
  end
  filter.blocks = blocks
  for _, entry in ipairs(filter.items) do
    entry.quality = item.quality_of(entry)
    entry.min = math.max(0, math.floor(entry.min or 0))
  end
  return filter
end

local function find_section(hub, group)
  local sections = hub.get_logistic_sections()
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    if section.is_manual and section.group == group then
      return section, sections, index
    end
  end
  return nil, sections
end

local function role_section(hub, platform_index, filter, role, entry)
  local name = filters.group_name(platform_index, filter, role)
  entry.sections = entry.sections or {}
  local refs = entry.sections[filter.id] or {}
  local section = refs[role]
  if section and section.valid and section.group == name then
    return section
  end
  section = find_section(hub, name) or false
  refs[role] = section
  entry.sections[filter.id] = refs
  return section or nil
end

local function forget_sections(platform_index, id)
  local entry = storage.v2 and storage.v2[platform_index]
  if entry and entry.sections then
    entry.sections[id] = nil
  end
end

local function same_slots(part, section)
  local count = 0
  for slot_index, slot in pairs(section.filters) do
    count = count + 1
    local expected = part.slots[slot_index]
    local value = slot.value
    if expected == nil or value == nil or value.name ~= expected.name
      or (value.quality or item.NORMAL_QUALITY) ~= expected.quality
      or (slot.min or 0) ~= (expected.min or 0)
      or name_of(slot.import_from) ~= expected.import_from
      or (slot.request_from or 'planet') ~= (part.role == filters.HOLD and 'all' or 'planet') then
      return false
    end
  end
  return count == #part.slots
end

local function write_section(hub, platform_index, filter, part)
  local group = filters.group_name(platform_index, filter, part.role)
  local section = find_section(hub, group)
  if not section then
    section = hub.get_logistic_sections().add_section(group)
    if not section then
      return nil
    end
  end
  if not same_slots(part, section) then
    for slot_index = section.filters_count, 1, -1 do
      section.clear_slot(slot_index)
    end
    for slot_index, slot in ipairs(part.slots) do
      section.set_slot(slot_index, {
        value = { type = 'item', name = slot.name, quality = slot.quality, comparator = '=' },
        min = slot.min,
        request_from = part.role == filters.HOLD and 'all' or 'planet',
        import_from = slot.import_from,
      })
    end
  end
  return section
end

local function remove_role_sections(hub, platform_index, filter, role)
  local group = filters.group_name(platform_index, filter, role)
  local section, sections, index = find_section(hub, group)
  if section then
    sections.remove_section(index)
  end
  local group_entity = hub.force.get_logistic_group(group)
  if group_entity and #group_entity.members == 0 then
    hub.force.delete_logistic_group(group)
  end
end

local function remove_filter_sections(hub, platform_index, filter)
  local sections = hub.get_logistic_sections()
  for index = sections.sections_count, 1, -1 do
    local section = sections.get_section(index)
    local parsed = filters.parse(section.group)
    if section.is_manual and parsed and parsed.platform_index == platform_index and parsed.id == filter.id then
      local group = section.group
      sections.remove_section(index)
      local left = hub.force.get_logistic_group(group)
      if left and #left.members == 0 then
        hub.force.delete_logistic_group(group)
      end
    end
  end
end

local function move_role_section(hub, platform_index, previous, filter, role)
  local old_group = filters.group_name(platform_index, previous, role)
  local section, sections = find_section(hub, old_group)
  if not section then
    return
  end
  local new_group = filters.group_name(platform_index, filter, role)
  if hub.force.get_logistic_group(new_group) then
    sections.remove_section(section.index)
  else
    section.group = new_group
  end
  local left = hub.force.get_logistic_group(old_group)
  if left and #left.members == 0 then
    hub.force.delete_logistic_group(old_group)
  end
end

function filters.hub_of(platform)
  if not platform.valid then
    return nil
  end
  local entry = storage.v2 and storage.v2[platform.index]
  local hub = entry and entry.hub
  if hub and hub.valid then
    return hub
  end
  hub = platform.hub
  if entry then
    entry.hub = hub
  end
  return hub
end

function filters.location_of(platform)
  local entry = storage.v2 and storage.v2[platform.index]
  return entry and entry.location or nil
end

function filters.locate(platform)
  local entry = storage.v2 and storage.v2[platform.index]
  if not entry then
    return
  end
  local location = platform.space_location and platform.space_location.name or nil
  if entry.location ~= location or entry.applied_location == nil then
    entry.location = location
    entry.applied_location = false
  end
  filters.hub_of(platform)
end

function filters.apply(platform)
  local entry = storage.v2 and storage.v2[platform.index]
  if not entry then
    return
  end
  local hub = filters.hub_of(platform)
  if not (hub and hub.valid) then
    return
  end
  if hub.providing_to_other_platforms then
    hub.providing_to_other_platforms = false
  end
  local location = entry.location
  local moved = entry.applied_location ~= location
  local contents, incoming = nil, nil
  for _, filter in pairs(entry.filters) do
    local plan = filters.compiled(filter)
    local shortage = filters.needs_deficit(filter, location)
    if moved or shortage then
      local deficit
      if shortage then
        if not contents then
          contents, incoming = pods.read(hub)
        end
        deficit = filters.deficit(filter, contents, incoming) > 0
      end
      for role, part in pairs(plan) do
        local section = role_section(hub, platform.index, filter, role, entry)
        if section then
          local active
          if role == filters.HOLD then
            active = filters.hold_active(filter, location, filter.collectors == true)
          else
            active = filters.req_active(filter, part.place, location, deficit)
          end
          if section.active ~= active then
            section.active = active
          end
        end
      end
    end
  end
  entry.applied_location = location
end

function filters.set_collectors(platform, filter, collectors)
  collectors = collectors == true
  if (filter.collectors == true) == collectors then
    return
  end
  filter.collectors = collectors or nil
  filters.apply_hold(platform, filter)
end

function filters.apply_hold(platform, filter)
  local entry = storage.v2 and storage.v2[platform.index]
  local hub = filters.hub_of(platform)
  if not entry or not hub or not hub.valid or not filters.compiled(filter)[filters.HOLD] then
    return
  end
  local section = role_section(hub, platform.index, filter, filters.HOLD, entry)
  local active = filters.hold_active(filter, filters.location_of(platform), filter.collectors == true)
  if section and section.active ~= active then
    section.active = active
  end
end

local function store(platform, input, keep_tokens)
  if not filters.KINDS[input.kind] then
    return nil
  end
  local filter = normalize(copy_input(input))
  local entry = registry_entry(platform)
  local next_id = filters.next_id(platform)
  filter.id = filter.id or next_id
  entry.next_id = math.max(next_id, filter.id + 1)
  local previous = entry.filters[filter.id]
  for index, block in ipairs(filter.blocks) do
    local token = keep_tokens and input.blocks[index].token
    if not token then
      storage.v2_block_serial = (storage.v2_block_serial or 0) + 1
      token = storage.v2_block_serial
    end
    block.token = token
  end
  entry.filters[filter.id] = filter
  filters.resync(platform, filter.id, previous)
  return filter.id, 'platform'
end

function filters.set(platform, input)
  return store(platform, input, false)
end

function filters.add(platform)
  return filters.set(platform, { name = 'Assignment ' .. filters.next_id(platform), kind = 'reserve' })
end

local function patch_assignment(platform, id, patch, keep_tokens)
  local filter = assignment(platform, id)
  if not filter then
    return false
  end
  local input = {}
  for field, value in pairs(filter) do
    input[field] = value
  end
  for field, value in pairs(patch) do
    input[field] = value
  end
  input.id = id
  input.blocks = patch.blocks or filters.copy_blocks(filter)
  return store(platform, input, keep_tokens)
end

function filters.patch(platform, id, patch)
  local filter = assignment(platform, id)
  if not filter then return false end
  if not patch.blocks then
    local changed = false
    for field, value in pairs(patch) do
      if field == 'from' or field == 'to' then
        changed = not same_map(filter[field], value)
      elseif field ~= 'id' and field ~= 'items' then
        changed = filter[field] ~= value
      end
      if changed then break end
    end
    if not changed then
      return id, filters.resync(platform) and 'platform' or nil
    end
  end
  return patch_assignment(platform, id, patch, patch.blocks == nil)
end

function filters.resync(platform, id, previous)
  local entry = storage.v2 and storage.v2[platform.index]
  if not entry then
    return false
  end
  local resolved = filters.resolve_all(platform)
  local changed = false
  for other_id, filter in pairs(entry.filters) do
    local items, duplicates = filters.own_items(resolved, other_id)
    local same = same_items(items, filter.items) and same_map(duplicates, filter.duplicates)
    if not same or other_id == id then
      changed = true
      local before = filter
      if other_id == id then
        before = previous
      end
      local updated = {}
      for field, value in pairs(filter) do
        updated[field] = value
      end
      updated.blocks = filters.blocks_of(filter)
      updated.items, updated.duplicates, updated.compiled = items, duplicates, nil
      entry.filters[other_id] = updated
      filters.write(platform, updated, before)
    end
  end
  return changed
end

function filters.write(platform, filter, previous)
  local entry = entry_of(platform)
  if entry then
    entry.version = (entry.version or 0) + 1
    entry.applied_location = false
  end
  if not filters.enabled() then
    return
  end
  local hub = filters.hub_of(platform)
  if not (hub and hub.valid) then
    return
  end
  filters.locate(platform)
  local plan = filters.compiled(filter)
  local moves = filters.transition(previous, filter, platform.index)
  for _, role in ipairs(sorted_names(moves)) do
    if moves[role] == 'drop' then
      remove_role_sections(hub, platform.index, previous or filter, role)
    elseif moves[role] == 'move' then
      move_role_section(hub, platform.index, previous, filter, role)
    end
  end
  local broken = nil
  for _, role in ipairs(sorted_names(plan)) do
    if not write_section(hub, platform.index, filter, plan[role]) then
      broken = broken or {}
      broken[role] = true
    end
  end
  filter.broken = broken
  forget_sections(platform.index, filter.id)
  filters.apply(platform)
  if filters.changed_hook then
    filters.changed_hook(platform)
  end
end

function filters.rewrite_all()
  for index, entry in pairs(managed()) do
    local platform = nil
    for _, force in pairs(game.forces) do
      platform = force.platforms[index] or platform
    end
    if platform and platform.valid and platform.hub and platform.hub.valid then
      filters.locate(platform)
      filters.resync(platform)
      for _, filter in pairs(entry.filters) do
        filters.write(platform, filter, nil)
      end
    end
  end
end

local function visit_group(force, group, visit)
  local changed = false
  for _, platform in pairs(force.platforms) do
    if platform.valid then
      local linked = false
      for _, filter in filters.each(platform) do
        for _, block in ipairs(filters.blocks_of(filter)) do
          if block.group == group then
            linked = true
            if visit then visit(block) end
          end
        end
      end
      if linked then
        filters.resync(platform)
        changed = true
      end
    end
  end
  return changed
end

function filters.refresh_group(force, group)
  return visit_group(force, group)
end

local function write_blocks(platform, id, blocks)
  local stored, scope = patch_assignment(platform, id, { blocks = blocks }, true)
  return not not stored, scope
end

function filters.block_add(platform, id)
  local filter = assignment(platform, id)
  if not filter then return false end
  local blocks = filters.copy_blocks(filter)
  blocks[#blocks + 1] = { active = true, items = {} }
  return write_blocks(platform, id, blocks)
end

function filters.block_remove(platform, id, index)
  if not filters.block(platform, id, index) then return false end
  local blocks = filters.copy_blocks(assignment(platform, id))
  table.remove(blocks, index)
  return write_blocks(platform, id, blocks)
end

function filters.block_active(platform, id, index, active)
  local block = filters.block(platform, id, index)
  if not block then return false end
  active = active == true
  if active == (block.active ~= false) then return true end
  if active and filters.reject_foreign(platform, id, filters.block_items(platform, block) or EMPTY) then
    return false, 'platform'
  end
  local blocks = filters.copy_blocks(assignment(platform, id))
  blocks[index].active = active
  return write_blocks(platform, id, blocks)
end

local function write_board(platform, id, index, block, current, items)
  if board.same(current, items) then return true end
  local existing, seen, added = {}, {}, {}
  for _, entry in ipairs(current) do
    existing[item.key_of(entry)] = true
  end
  for _, entry in ipairs(items) do
    if not entry.name then return false end
    local key = item.key_of(entry)
    if seen[key] then return false end
    seen[key] = true
    if not existing[key] then
      added[#added + 1] = entry
    end
  end
  if filters.reject_foreign(platform, id, added) then
    return false, 'platform'
  end
  if block.group then
    if not vanilla_groups.write(platform.hub, block.group, items) then return false end
    filters.refresh_group(platform.force, block.group)
    return true, 'force'
  end
  local blocks = filters.copy_blocks(assignment(platform, id))
  blocks[index].items = items
  return write_blocks(platform, id, blocks)
end

function filters.board_set(platform, id, index, items)
  local block = filters.block(platform, id, index)
  local current = block and filters.block_items(platform, block)
  if not current then return false end
  return write_board(platform, id, index, block, current, items)
end

function filters.board_pick(platform, id, index, name, quality, pos)
  local block = filters.block(platform, id, index)
  local current = block and filters.block_items(platform, block)
  local items = current and board.add(current, name, quality, 0, pos)
  if not items then return false end
  return write_board(platform, id, index, block, current, items)
end

function filters.slot(platform, id, index, pos, name, quality, expected_block)
  local block = filters.block(platform, id, index, expected_block)
  local current = block and filters.block_items(platform, block)
  local entry = current and board.at(current, pos)
  if board.matches(entry, name, quality) then
    return entry, block, current
  end
end

local function edit_slot(platform, id, index, pos, name, quality, expected_block, operation, ...)
  local entry, block, current = filters.slot(platform, id, index, pos, name, quality, expected_block)
  if not entry then return false end
  local updated = operation(current, pos, ...)
  if not updated then return false end
  return write_board(platform, id, index, block, current, updated)
end

function filters.board_move(platform, id, index, from, to, expected_name, expected_quality, expected_block)
  return edit_slot(platform, id, index, from, expected_name, expected_quality, expected_block, board.move, to)
end

function filters.board_remove(platform, id, index, pos, expected_name, expected_quality, expected_block)
  return edit_slot(platform, id, index, pos, expected_name, expected_quality, expected_block, board.remove)
end

function filters.board_min(platform, id, index, pos, value, expected_name, expected_quality, expected_block)
  return edit_slot(platform, id, index, pos, expected_name, expected_quality, expected_block, board.set_min, value)
end

function filters.board_quality(platform, id, index, pos, quality, expected_name, expected_quality, expected_block)
  return edit_slot(platform, id, index, pos, expected_name, expected_quality, expected_block, board.set_quality, quality)
end

function filters.board_swap(platform, id, index, pos, name, quality, expected_name, expected_quality, expected_block)
  return edit_slot(platform, id, index, pos, expected_name, expected_quality, expected_block, board.replace, name, quality)
end

local function trimmed(text)
  return type(text) == 'string' and string.match(text, '^%s*(.-)%s*$') or ''
end

function filters.block_rename(platform, id, index, text, expected)
  local block = filters.block(platform, id, index, expected)
  local name = trimmed(text)
  if not block or not vanilla_groups.player_name(block.group) or not vanilla_groups.player_name(name)
    or block.group == name then return false end
  local old = block.group
  if not vanilla_groups.rename(platform, old, name) then return false end
  visit_group(platform.force, old, function(candidate) candidate.group = name end)
  return true, 'force'
end

local function listed(names, name)
  for _, candidate in ipairs(names) do
    if candidate == name then return true end
  end
  return false
end

local function known_group(force, name, names)
  return not names or not name or listed(names, name) == (force.get_logistic_group(name) ~= nil)
end

function filters.group_set(platform, id, index, text, whole, expected, known_names)
  local block = filters.block(platform, id, index, expected)
  if not block or not known_group(platform.force, block.group, known_names) then return false end
  local name = trimmed(text)
  if name == (block.group or '') then return true end
  local blocks = filters.copy_blocks(assignment(platform, id))
  local target = blocks[index]
  local created = false
  if name == '' then
    target.group, target.items = nil, filters.block_items(platform, block) or {}
  else
    if not vanilla_groups.player_name(name) then return false end
    local linked = vanilla_groups.read(platform.force, name)
    if known_names and listed(known_names, name) ~= (linked ~= nil) then return false end
    if linked then
      if filters.reject_foreign(platform, id, linked) then return false, 'platform' end
    elseif block.group and whole then
      return filters.block_rename(platform, id, index, name, expected)
    else
      local current = filters.block_items(platform, block)
      if not current then return false end
      created = vanilla_groups.write(platform.hub, name, current)
      if not created then return false end
    end
    target.group, target.items = name, nil
  end
  local stored, scope = write_blocks(platform, id, blocks)
  if created then
    if not stored then
      assert(vanilla_groups.delete(platform.force, name))
      return false
    end
    filters.refresh_group(platform.force, name)
    return true, 'force'
  end
  return stored, scope
end

function filters.group_delete(force, name, platform, id, index, expected, known_names)
  if not vanilla_groups.player_name(name) or known_names and not listed(known_names, name) then return false end
  if platform then
    local block = filters.block(platform, id, index, expected)
    if not block or not known_group(force, block.group, known_names) then return false end
  end
  local items = vanilla_groups.read(force, name)
  if not items or not vanilla_groups.delete(force, name) then return false end
  visit_group(force, name, function(candidate)
    candidate.group, candidate.items = nil, board.copy(items)
  end)
  return true, 'force'
end

function filters.on_group_changed(event)
  if vanilla_groups.busy then
    return false
  end
  local section = event.section
  if not (section and section.valid) or section.group == '' then
    return false
  end
  local group = section.group
  if not vanilla_groups.player_name(group) then
    return false
  end
  local owner = section.owner
  if owner and owner.valid and owner.force then
    return filters.refresh_group(owner.force, group)
  end
  return false
end

function filters.remove(platform, id)
  local entry = storage.v2 and storage.v2[platform.index]
  local filter = entry and entry.filters[id]
  if not filter then
    return false
  end
  if platform.hub and platform.hub.valid then
    remove_filter_sections(platform.hub, platform.index, filter)
  end
  forget_sections(platform.index, id)
  entry.filters[id] = nil
  local notices = platform_notices(platform)
  if notices then
    notices[id] = nil
  end
  filters.resync(platform)
  entry.version = (entry.version or 0) + 1
  entry.applied_location = false
  if filters.changed_hook then
    filters.changed_hook(platform)
  end
  return true, 'platform'
end

function filters.release_all(keep_hub_flags)
  for index, entry in pairs(managed()) do
    local platform = nil
    for _, force in pairs(game.forces) do
      platform = force.platforms[index] or platform
    end
    if platform and platform.valid and platform.hub and platform.hub.valid then
      for _, filter in pairs(entry.filters) do
        remove_filter_sections(platform.hub, index, filter)
      end
      if not keep_hub_flags then
        platform.hub.providing_to_other_platforms = true
      end
    end
  end
  for _, force in pairs(game.forces) do
    for _, group in pairs(force.get_logistic_groups()) do
      if filters.is_service(group) then
        force.delete_logistic_group(group)
      end
    end
  end
  for _, entry in pairs(managed()) do
    entry.sections = {}
    entry.applied_location = false
    for _, filter in pairs(entry.filters) do
      filter.collectors = nil
      filter.broken = nil
    end
  end
end

local function rediscover_items(platform_index, group)
  for _, force in pairs(game.forces) do
    local platform = force.platforms[platform_index]
    if platform and platform.valid and platform.hub and platform.hub.valid then
      local section = find_section(platform.hub, group)
      if section then
        local items, from = {}, {}
        for _, slot in pairs(section.filters) do
          local value = slot.value
          if value and value.name then
            items[#items + 1] = { name = value.name, quality = item.quality_of(value), min = slot.min or 0 }
            local import_from = name_of(slot.import_from)
            if import_from then
              from[import_from] = true
            end
          end
        end
        table.sort(items, function(a, b) return item.key_of(a) < item.key_of(b) end)
        return items, from
      end
    end
  end
  return {}, {}
end

function filters.migrate()
  local registry = managed()
  local alive = {}
  for _, force in pairs(game.forces) do
    for _, platform in pairs(force.platforms) do
      alive[platform.index] = true
      registry_entry(platform)
    end
  end
  for index in pairs(registry) do
    if not alive[index] then
      registry[index] = nil
    end
  end
  local found, order, next_ids = {}, {}, {}
  for _, force in pairs(game.forces) do
    for _, group in pairs(force.get_logistic_groups()) do
      local parsed = filters.parse(group)
      if parsed then
        local key = parsed.platform_index .. '/' .. parsed.id
        local record = found[key]
        if not record then
          record = { parsed = parsed, from = {}, req = nil, hold = nil }
          found[key] = record
          order[#order + 1] = key
        end
        local items, from = rediscover_items(parsed.platform_index, group)
        if parsed.base == 'req' then
          for name in pairs(from) do
            record.from[name] = true
          end
          record.req = record.req or items
        elseif parsed.base == filters.HOLD then
          record.hold = record.hold or items
        end
        if record.parsed.id >= (next_ids[record.parsed.platform_index] or 0) then
          next_ids[record.parsed.platform_index] = record.parsed.id + 1
        end
      end
    end
  end
  for _, key in ipairs(order) do
    local record = found[key]
    local platform = { index = record.parsed.platform_index }
    local entry = registry_entry(platform)
    if not entry.filters[record.parsed.id] then
      entry.filters[record.parsed.id] = normalize({
        id = record.parsed.id, name = record.parsed.name, kind = record.parsed.kind,
        items = record.req or record.hold or {}, from = record.from,
        source = record.req and 'planet' or 'platforms',
        supply = record.req and 'platform' or 'planet',
      })
    end
    entry.next_id = math.max(filters.next_id(platform), next_ids[platform.index] or 1)
  end
  for index, entry in pairs(registry) do
    if next(entry.filters) == nil then
      registry[index] = nil
    else
      entry.applied_location = false
    end
  end
end

return filters
