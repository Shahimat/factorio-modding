local SETTING = 'shm-orbital-logistics-enabled'
local EMPTY = {}
local WARNING = 'Orbital Logistics: section marker refused: '
local REPLACED = 'Orbital Logistics: request section replaced: '
local vanilla_groups = require('prototypes.vanilla_groups')
local group_holders = require('prototypes.group_holders')
local pods = require('prototypes.pods')
local item = require('prototypes.item')
local board = require('prototypes.board')
local marker = require('prototypes.marker')
local legacy_cleanup = require('prototypes.legacy_cleanup')

local filters = {}

filters.SETTING = SETTING
filters.PREFIX = '⚙ Orbital Logistics — v2 '
filters.KINDS = { reserve = true, transport = true, depot = true }
filters.SOURCES = { planet = true, platforms = true, any = true }
filters.SINKS = { planet = true, platforms = true, any = true }
filters.HOLD = 'hold'
filters.changed_hook = nil
filters.recovered_hook = nil

local writing = 0
local stale = true
local warned = {}
local lookup = { done = true }
local known = nil
local confirmed = {}

local function name_of(value)
  return type(value) == 'string' and value or value and value.name
end

local function sorted_keys(set)
  local keys = {}
  for key in pairs(set or {}) do
    keys[#keys + 1] = key
  end
  table.sort(keys)
  return keys
end

filters.sorted_names = sorted_keys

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

function filters.own_group(name)
  return filters.parse(name) ~= nil or legacy_cleanup.is_service(name)
end

local function managed()
  storage.v2 = storage.v2 or {}
  return storage.v2
end

local function empty_next_id(platform)
  local counters = storage.v2_empty_next_ids
  return counters and counters[platform.index] or 1
end

local function registry_entry(platform)
  local registry = managed()
  registry[platform.index] = registry[platform.index] or {
    next_id = empty_next_id(platform), filters = {}, sections = {}, applied_location = false, links = 0,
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
  if not entry then return empty_next_id(platform) end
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

local function assignment_order(entry, read_only)
  if entry.assignment_order then return entry.assignment_order end
  local order = sorted_keys(entry.filters)
  if not read_only then entry.assignment_order = order end
  return order
end

function filters.editor_assignments(platform)
  local entry = entry_of(platform)
  if not entry then return EMPTY, EMPTY end
  return assignment_order(entry), entry.filters
end

function filters.reorder_source(platform, id, with_assignment_order)
  local entry = entry_of(platform)
  local filter = entry and entry.filters[id]
  if filter and with_assignment_order then return filter, assignment_order(entry, true) end
  return filter
end

local function position_of(order, id)
  for position, current in ipairs(order) do
    if current == id then return position end
  end
end

function filters.assignment_move(platform, source_id, target_id)
  local entry = entry_of(platform)
  if source_id == target_id or not entry or not entry.filters[source_id] or not entry.filters[target_id] then
    return false
  end
  local order = assignment_order(entry)
  local from, to = position_of(order, source_id), position_of(order, target_id)
  if not from or not to then return false end
  table.remove(order, from)
  table.insert(order, to, source_id)
  return true, 'platform'
end

function filters.blocks_of(filter)
  if filter.blocks then
    return filter.blocks
  end
  return { { group = nil, active = true, items = filter.items or {} } }
end

local function count_links(entry)
  local count = 0
  local groups
  for _, filter in pairs(entry.filters) do
    for _, block in ipairs(filters.blocks_of(filter)) do
      if block.group then
        count = count + 1
        groups = groups or {}
        groups[block.group] = (groups[block.group] or 0) + 1
      end
    end
  end
  entry.links = count
  entry.group_counts = groups
end

local function sync_group_usage(platform, entry)
  if entry.links ~= 0 and not entry.group_counts then count_links(entry) end
  group_holders.sync(platform, entry.group_counts)
end

local function copy_entries(items)
  local copy = {}
  for position, entry in ipairs(items or {}) do
    copy[position] = board.copy_entry(entry, entry.pos)
  end
  return copy
end

function filters.copy_blocks(filter)
  local blocks = {}
  for index, block in ipairs(filters.blocks_of(filter)) do
    local copy = {
      group = block.group, active = block.active ~= false,
      token = block.token or -index, editor_position = block.editor_position,
    }
    if not block.group then
      copy.items = copy_entries(block.items)
    elseif block.snapshot then
      copy.snapshot = copy_entries(block.snapshot)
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

local function owner_force(platform)
  local force = platform.force
  if not force then
    local hub = platform.hub
    force = hub and hub.valid and hub.force or nil
  end
  return force
end

function filters.block_items(platform, block)
  local group = block.group
  if not group then
    return block.items or {}
  end
  local force = owner_force(platform)
  local items = force and vanilla_groups.read(force, group) or nil
  if items then
    block.snapshot = items
  end
  return items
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
  local names = sorted_keys(filter.from)
  if #names > 0 then
    return names
  end
  return sorted_keys(planets)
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

function filters.transition(previous, filter)
  local moves = {}
  local before = previous and filters.written_roles(filters.compile(previous, filters.all_planets())) or {}
  local after = filters.written_roles(filters.compile(filter, filters.all_planets()))
  for _, role in ipairs(sorted_keys(before)) do
    if not after[role] then
      moves[role] = 'drop'
    end
  end
  for role in pairs(after) do
    moves[role] = 'write'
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
    elseif block.snapshot then
      copy.snapshot = copy_entries(block.snapshot)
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

local function live(section)
  return section ~= nil and section ~= false and section.valid
end

local function while_writing(operation, ...)
  writing = writing + 1
  local ok, first, second = pcall(operation, ...)
  writing = writing - 1
  if not ok then
    error(first, 0)
  end
  return first, second
end

local function role_key(id, role)
  return id .. '/' .. role
end

local function own_key(platform_index, id, role)
  return platform_index .. '/' .. id .. '/' .. role
end

local function refs_of(entry, id)
  entry.sections = entry.sections or {}
  local refs = entry.sections[id]
  if not refs then
    refs = {}
    entry.sections[id] = refs
  end
  return refs
end

local function remember(hub, entry)
  entry.section_count = hub.get_logistic_sections().sections_count
end

local function set_broken(filter, role)
  filter.broken = filter.broken or {}
  filter.broken[role] = true
end

local function flag_unmarked(entry, key)
  entry.unmarked = entry.unmarked or {}
  entry.unmarked[key] = true
end

local function unmark(entry, filter, role, key)
  if entry.unmarked then
    entry.unmarked[key] = nil
    if not next(entry.unmarked) then
      entry.unmarked = nil
    end
  end
  if filter.broken then
    filter.broken[role] = nil
    if not next(filter.broken) then
      filter.broken = nil
    end
  end
end

local function warn(head, platform_index, filter, role, reason)
  local key = head .. platform_index .. '/' .. filter.id .. '/' .. role
  if warned[key] then
    return
  end
  warned[key] = true
  log(head .. 'platform ' .. platform_index .. ', assignment ' .. filter.id .. ', section ' .. role .. ': '
    .. tostring(reason))
end

local function release_group(force, name)
  if not filters.own_group(name) then
    return
  end
  local group = force.get_logistic_group(name)
  if group and #group.members == 0 then
    force.delete_logistic_group(name)
  end
end

local function force_of(section)
  local owner = section.owner
  return owner and owner.valid and owner.force or nil
end

local function detach(section, force, spare_group)
  local group = section.group
  if group == '' then
    return false
  end
  while_writing(function() section.group = '' end)
  if not spare_group then
    release_group(force, group)
  end
  return true
end

function filters.strip_marker(section)
  if section.valid and marker.read(section) then
    while_writing(function() section.clear_slot(marker.SLOT) end)
  end
end

function filters.dismiss_group(force, name)
  local group = force.get_logistic_group(name)
  for _, member in ipairs(group and group.members or {}) do
    filters.strip_marker(member)
  end
  force.delete_logistic_group(name)
end

local function role_of(entry, id, kind, base, place)
  local filter = entry.filters[id]
  if not filter or filter.kind ~= kind then
    return nil
  end
  local role
  if base == filters.HOLD then
    role = filters.HOLD
  elseif base == 'req' and place then
    role = filters.req_role(place)
  end
  if not role then
    return nil
  end
  return filters.compiled(filter)[role] and role or nil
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
    local value = slot and slot.value
    if slot_index > marker.SLOT and value ~= nil then
      count = count + 1
      local expected = part.slots[slot_index - marker.SLOT]
      if expected == nil or value.name ~= expected.name
        or (value.quality or item.NORMAL_QUALITY) ~= expected.quality
        or (slot.min or 0) ~= (expected.min or 0)
        or name_of(slot.import_from) ~= expected.import_from
        or (slot.request_from or 'planet') ~= (part.role == filters.HOLD and 'all' or 'planet') then
        return false
      end
    end
  end
  return count == #part.slots
end

local function rewrite(section, part, marker_slot)
  for slot_index = section.filters_count, 1, -1 do
    section.clear_slot(slot_index)
  end
  if marker_slot then
    section.set_slot(marker.SLOT, marker_slot)
  end
  for index, slot in ipairs(part.slots) do
    section.set_slot(index + marker.SLOT, {
      value = { type = 'item', name = slot.name, quality = slot.quality, comparator = '=' },
      min = slot.min,
      request_from = part.role == filters.HOLD and 'all' or 'planet',
      import_from = slot.import_from,
    })
  end
end

local function replace_marker(section, marker_slot)
  local first = section.get_slot(marker.SLOT)
  if first and first.value then
    section.clear_slot(marker.SLOT)
  end
  section.set_slot(marker.SLOT, marker_slot)
end

local function refill(platform_index, filter, role, part, section)
  local marker_slot, reason = marker.filter(filter.kind, role, platform_index, filter.id)
  if not same_slots(part, section) then
    while_writing(rewrite, section, part, marker_slot)
  elseif marker_slot and not marker.matches(section, platform_index, filter.id, filter.kind, role) then
    while_writing(replace_marker, section, marker_slot)
  end
  return marker_slot, marker_slot ~= nil and marker.matches(section, platform_index, filter.id, filter.kind, role), reason
end

local function bound(refs, section, role)
  for other, ref in pairs(refs or EMPTY) do
    if ref == section and other ~= role then
      return true
    end
  end
  return false
end

local function scan(hub, platform_index, entry, sections)
  sections = sections or hub.get_logistic_sections()
  local found, dropped = {}, {}
  local previous = entry.sections
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    local mark = marker.read(section)
    local id, role, own = nil, nil, false
    if mark then
      own = mark.platform_index == platform_index and section.is_manual
      if own then
        local place = mark.base == 'req' and marker.place(section) or nil
        id, role = mark.id, role_of(entry, mark.id, mark.kind, mark.base, place)
      elseif section.is_manual and section.group == '' then
        filters.strip_marker(section)
      end
    elseif section.is_manual then
      local parsed = filters.parse(section.group)
      if parsed and parsed.platform_index == platform_index then
        id, role = parsed.id, role_of(entry, parsed.id, parsed.kind, parsed.base, parsed.place)
        own = role ~= nil
      end
    end
    local refs = id and previous and previous[id] or nil
    if role and not bound(refs, section, role) then
      local key = role_key(id, role)
      local kept = found[key]
      if not kept then
        found[key] = section
      elseif refs and refs[role] == section then
        dropped[kept.index] = true
        found[key] = section
      else
        dropped[index] = true
      end
    elseif own then
      dropped[index] = true
    end
  end
  for index = sections.sections_count, 1, -1 do
    if dropped[index] then
      local group = sections.get_section(index).group
      sections.remove_section(index)
      release_group(hub.force, group)
    end
  end
  local unmarked = entry.unmarked
  local carried, taken = nil, {}
  for _, section in pairs(found) do taken[section.index] = true end
  entry.sections, entry.dirty = {}, nil
  for id, filter in pairs(entry.filters) do
    local refs = {}
    for role in pairs(filters.compiled(filter)) do
      local key = role_key(id, role)
      local section = found[key]
      if not section then
        local cached = previous and previous[id] and previous[id][role]
        local kept = unmarked and unmarked[key] or nil
        if live(cached) and not taken[cached.index]
          and (kept or confirmed[own_key(platform_index, id, role)] == cached) then
          section = cached
          if kept then
            carried = carried or {}
            carried[key] = true
          end
        end
      end
      if section then
        refs[role] = section
        taken[section.index] = true
        confirmed[own_key(platform_index, id, role)] = section
      end
    end
    entry.sections[id] = refs
  end
  entry.unmarked = carried
  remember(hub, entry)
end

local function keep(platform_index, filter, role, part, entry, section)
  if section.group ~= '' then
    detach(section, force_of(section))
    refill(platform_index, filter, role, part, section)
  end
  if marker.matches(section, platform_index, filter.id, filter.kind, role) then
    if filter.broken or entry.unmarked then
      unmark(entry, filter, role, role_key(filter.id, role))
    end
    return section, false
  end
  local key = role_key(filter.id, role)
  if entry.unmarked and entry.unmarked[key] then
    return section, false, 'unmarked'
  end
  local marker_slot, reason = marker.filter(filter.kind, role, platform_index, filter.id)
  local base = marker.base_of(role)
  local failure = nil
  if marker_slot and not marker.placed(section, platform_index, filter.id, filter.kind, base) then
    local ok
    ok, failure = pcall(while_writing, function()
      local first = section.get_slot(marker.SLOT)
      if first and first.value and first.value.type == 'item' then
        rewrite(section, part, marker_slot)
      else
        replace_marker(section, marker_slot)
      end
    end)
  end
  if not marker.matches(section, platform_index, filter.id, filter.kind, role) then
    if marker.placed(section, platform_index, filter.id, filter.kind, base) then
      entry.dirty = true
      warn(REPLACED, platform_index, filter, role, 'the import planet of the section was changed in the hub')
      return section, false
    end
    flag_unmarked(entry, key)
    warn(WARNING, platform_index, filter, role, failure or marker_slot and 'the hub did not keep it' or reason)
    return section, false, 'unmarked'
  end
  unmark(entry, filter, role, key)
  return section, false
end

local function prepare(hub, platform_index, entry)
  local sections = hub.get_logistic_sections()
  lookup.done = not (stale or entry.dirty or entry.section_count ~= sections.sections_count)
  if not lookup.done then
    scan(hub, platform_index, entry, sections)
    lookup.done = true
  end
end

local function write_section(hub, platform_index, filter, part, entry)
  local role = part.role
  local refs = entry.sections and entry.sections[filter.id]
  local section = refs and refs[role]
  local created = not live(section)
  if created then
    section = hub.get_logistic_sections().add_section()
    if not section then
      refs_of(entry, filter.id)[role] = false
      remember(hub, entry)
      return nil, false, 'full'
    end
  else
    detach(section, hub.force)
  end
  local marker_slot, placed, reason = refill(platform_index, filter, role, part, section)
  if marker_slot and not placed then
    hub.get_logistic_sections().remove_section(section.index)
    refs_of(entry, filter.id)[role] = false
    remember(hub, entry)
    return nil, created, 'refused'
  end
  if marker_slot then
    unmark(entry, filter, role, role_key(filter.id, role))
  else
    flag_unmarked(entry, role_key(filter.id, role))
    warn(WARNING, platform_index, filter, role, reason)
    refs_of(entry, filter.id)[role] = section
    confirmed[own_key(platform_index, filter.id, role)] = section
    remember(hub, entry)
    return section, created, 'unmarked'
  end
  refs_of(entry, filter.id)[role] = section
  confirmed[own_key(platform_index, filter.id, role)] = section
  remember(hub, entry)
  return section, created
end

function filters.reclaim(hub, platform_index, section, parsed)
  local entry = storage.v2 and storage.v2[platform_index]
  local filter = entry and entry.filters[parsed.id]
  local part = filter and filter.kind == parsed.kind and filters.compiled(filter)[parsed.role] or nil
  local refs = entry and entry.sections and entry.sections[parsed.id]
  local function forget()
    for role, ref in pairs(refs or EMPTY) do
      if ref == section then
        refs[role] = nil
      end
    end
  end
  local held = refs and refs[parsed.role]
  if not part or live(held) and held ~= section or bound(refs, section, parsed.role) then
    forget()
    return false
  end
  local ok, failure = pcall(function()
    detach(section, hub.force, true)
    refill(platform_index, filter, parsed.role, part, section)
  end)
  if not ok or not marker.matches(section, platform_index, filter.id, filter.kind, parsed.role) then
    local _, reason = marker.filter(filter.kind, parsed.role, platform_index, filter.id)
    forget()
    return nil, tostring(failure or reason or 'the hub did not keep the marker')
  end
  refs_of(entry, parsed.id)[parsed.role] = section
  confirmed[own_key(platform_index, parsed.id, parsed.role)] = section
  unmark(entry, filter, parsed.role, role_key(parsed.id, parsed.role))
  remember(hub, entry)
  return true
end

local function role_section(hub, platform_index, filter, part, entry)
  local refs = entry.sections and entry.sections[filter.id]
  local section = refs and refs[part.role]
  if live(section) then
    return keep(platform_index, filter, part.role, part, entry, section)
  end
  if section == false then
    return nil
  end
  return write_section(hub, platform_index, filter, part, entry)
end

local function role_of_section(section, platform_index, id, role)
  if not section.is_manual then
    return false
  end
  local mark = marker.read(section)
  if not mark then
    local parsed = filters.parse(section.group)
    return parsed ~= nil and parsed.platform_index == platform_index and parsed.id == id and parsed.role == role
  end
  if mark.platform_index ~= platform_index or mark.id ~= id then
    return false
  end
  local base, place = filters.role_parts(role)
  if base == filters.HOLD then
    return mark.base == filters.HOLD
  end
  return place ~= nil and mark.base == 'req' and marker.place(section) == place
end

local function remove_role_sections(hub, platform_index, id, role)
  local entry = storage.v2 and storage.v2[platform_index]
  local sections = hub.get_logistic_sections()
  for index = sections.sections_count, 1, -1 do
    local section = sections.get_section(index)
    if role_of_section(section, platform_index, id, role) then
      local group = section.group
      sections.remove_section(index)
      release_group(hub.force, group)
    end
  end
  local refs = entry and entry.sections and entry.sections[id]
  if refs then
    refs[role] = nil
  end
  confirmed[own_key(platform_index, id, role)] = nil
  if entry then
    remember(hub, entry)
  end
end

local function ours(section, platform_index, id)
  if not section.is_manual then
    return false
  end
  local mark = marker.read(section)
  if mark and mark.platform_index == platform_index and (id == nil or mark.id == id) then
    return true
  end
  local parsed = filters.parse(section.group)
  return parsed ~= nil and parsed.platform_index == platform_index and (id == nil or parsed.id == id)
end

local function remove_filter_sections(hub, platform_index, filter)
  local sections = hub.get_logistic_sections()
  for index = sections.sections_count, 1, -1 do
    local section = sections.get_section(index)
    if ours(section, platform_index, filter.id) then
      local group = section.group
      sections.remove_section(index)
      release_group(hub.force, group)
    end
  end
  for role in pairs(filters.compiled(filter)) do
    confirmed[own_key(platform_index, filter.id, role)] = nil
  end
  local entry = storage.v2 and storage.v2[platform_index]
  if entry then
    remember(hub, entry)
  end
end

local function release_hub(hub, platform_index)
  local sections = hub.get_logistic_sections()
  for index = sections.sections_count, 1, -1 do
    if ours(sections.get_section(index), platform_index) then
      sections.remove_section(index)
    end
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

function filters.indexed_platform(index)
  local entry = storage.v2 and storage.v2[index]
  local hub = entry and entry.hub
  return hub and hub.valid and hub.surface.platform or nil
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

local function settle(filter, role, section, problem, entry)
  if not section or problem then
    set_broken(filter, role)
  elseif filter.broken or entry.unmarked then
    unmark(entry, filter, role, role_key(filter.id, role))
  end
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
  if entry.links ~= 0 and filters.enabled() then sync_group_usage(platform, entry) end
  if hub.providing_to_other_platforms then
    hub.providing_to_other_platforms = false
  end
  local location = entry.location
  local moved = entry.applied_location ~= location
  prepare(hub, platform.index, entry)
  local contents, incoming = nil, nil
  for _, filter in pairs(entry.filters) do
    local plan = filters.compiled(filter)
    local shortage = filters.needs_deficit(filter, location)
    for role, part in pairs(plan) do
      local section, created, problem = role_section(hub, platform.index, filter, part, entry)
      settle(filter, role, section, problem, entry)
      if section and (moved or shortage or created) then
        local active
        if role == filters.HOLD then
          active = filters.hold_active(filter, location, filter.collectors == true)
        else
          local deficit
          if shortage then
            if not contents then
              contents, incoming = pods.contents(hub), pods.station_incoming(hub)
            end
            deficit = filters.deficit(filter, contents, incoming) > 0
          end
          active = filters.req_active(filter, part.place, location, deficit)
        end
        if section.active ~= active then
          section.active = active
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
  local part = entry and hub and hub.valid and filters.compiled(filter)[filters.HOLD] or nil
  if not part then
    return
  end
  prepare(hub, platform.index, entry)
  local section, _, problem = role_section(hub, platform.index, filter, part, entry)
  settle(filter, filters.HOLD, section, problem, entry)
  if not section then
    return
  end
  local active = filters.hold_active(filter, filters.location_of(platform), filter.collectors == true)
  if section.active ~= active then
    section.active = active
  end
end

local function copy_block_positions(source, blocks)
  local order = {}
  for index, block in ipairs(source) do
    local position = block.editor_position or index
    if not blocks[position] or order[position] then return end
    order[position] = index
  end
  for position, index in ipairs(order) do
    blocks[index].editor_position = position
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
  local copied_layout = false
  for index, block in ipairs(filter.blocks) do
    local source = input.blocks and input.blocks[index]
    local token = keep_tokens and source.token
    if not token then
      storage.v2_block_serial = (storage.v2_block_serial or 0) + 1
      token = storage.v2_block_serial
    end
    block.token = token
    if keep_tokens then
      block.editor_position = source.editor_position
    elseif source and source.editor_position then
      copied_layout = true
    end
  end
  if copied_layout then copy_block_positions(input.blocks, filter.blocks) end
  if not previous then
    local order = assignment_order(entry)
    order[#order + 1] = filter.id
    if storage.v2_empty_next_ids then storage.v2_empty_next_ids[platform.index] = nil end
  end
  entry.filters[filter.id] = filter
  count_links(entry)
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

function filters.group_names(force)
  local names = {}
  for _, name in ipairs(force.get_logistic_groups()) do
    names[name] = true
  end
  return names
end

local function linked_blocks(entry)
  for _, filter in pairs(entry.filters) do
    for _, block in ipairs(filters.blocks_of(filter)) do
      if block.group then
        return true
      end
    end
  end
  return false
end

local function kept_items(block, filter)
  if block.snapshot then
    return board.copy(block.snapshot)
  end
  if block.active == false then
    return {}
  end
  return board.copy(filter.items or {})
end

function filters.recover_groups(platform, cache)
  local entry = storage.v2 and storage.v2[platform.index]
  if not entry then
    return false
  end
  if entry.links == nil then
    count_links(entry)
  end
  if entry.links == 0 or not linked_blocks(entry) then
    return false
  end
  local force = owner_force(platform)
  if not force then
    return false
  end
  cache = cache or {}
  local names = cache[force.name]
  if not names then
    names = filters.group_names(force)
    cache[force.name] = names
  end
  local changed = false
  for _, filter in pairs(entry.filters) do
    for _, block in ipairs(filters.blocks_of(filter)) do
      if block.group and not names[block.group] then
        block.group, block.items, block.snapshot = nil, kept_items(block, filter), nil
        changed = true
      end
    end
  end
  if changed then
    count_links(entry)
  end
  return changed
end

function filters.recover(platform, cache)
  if not filters.recover_groups(platform, cache) then
    return false
  end
  filters.resync(platform, nil, nil, cache)
  if filters.recovered_hook then
    filters.recovered_hook(platform)
  end
  return true
end

function filters.recover_force(force)
  local cache, changed = {}, false
  for _, platform in pairs(force.platforms) do
    if platform.valid then
      changed = filters.recover(platform, cache) or changed
    end
  end
  return changed
end

local function snapshots(platform, entry)
  for _, filter in pairs(entry.filters) do
    for _, block in ipairs(filters.blocks_of(filter)) do
      if block.group then
        filters.block_items(platform, block)
      end
    end
  end
end

function filters.resync(platform, id, previous, cache)
  local entry = storage.v2 and storage.v2[platform.index]
  if not entry then
    return false
  end
  if entry.links ~= 0 then
    snapshots(platform, entry)
    filters.recover_groups(platform, cache)
  end
  if (entry.links ~= 0 or group_holders.tracks(platform.index)) and filters.enabled() then
    sync_group_usage(platform, entry)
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
  if not entry then
    return
  end
  entry.version = (entry.version or 0) + 1
  entry.applied_location = false
  if not filters.enabled() then
    return
  end
  local hub = filters.hub_of(platform)
  if not (hub and hub.valid) then
    return
  end
  filters.locate(platform)
  prepare(hub, platform.index, entry)
  local plan = filters.compiled(filter)
  local moves = filters.transition(previous, filter)
  for _, role in ipairs(sorted_keys(moves)) do
    if moves[role] == 'drop' then
      remove_role_sections(hub, platform.index, (previous or filter).id, role)
    end
  end
  local broken = nil
  for _, role in ipairs(sorted_keys(plan)) do
    local section, _, problem = write_section(hub, platform.index, filter, plan[role], entry)
    if not section or problem then
      broken = broken or {}
      broken[role] = true
    end
  end
  filter.broken = broken
  remember(hub, entry)
  filters.apply(platform)
  if filters.changed_hook then
    filters.changed_hook(platform)
  end
end

function filters.circle_done()
  stale = false
end

local function registered(index)
  local platform = nil
  for _, force in pairs(game.forces) do
    platform = force.platforms[index] or platform
  end
  if platform and platform.valid and platform.hub and platform.hub.valid then
    return platform
  end
  return nil
end

function filters.rewrite_all()
  local cache = {}
  for index, entry in pairs(managed()) do
    local platform = registered(index)
    if platform then
      filters.recover_groups(platform, cache)
      filters.locate(platform)
      filters.resync(platform, nil, nil, cache)
      for _, filter in pairs(entry.filters) do
        filters.write(platform, filter, nil)
      end
    end
  end
end

local function visit_group(force, group, visit)
  local changed = false
  local cache = {}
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
        count_links(storage.v2[platform.index])
        filters.resync(platform, nil, nil, cache)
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

local function move_block_positions(blocks, from, to)
  for index, block in ipairs(blocks) do
    local position = block.editor_position or index
    if position == from then
      position = to
    elseif from < position and position <= to then
      position = position - 1
    elseif to <= position and position < from then
      position = position + 1
    end
    block.editor_position = position
  end
end

local function guarded_block(platform, id, index, guard)
  return type(guard) == 'table' and guard.token ~= nil and filters.block(platform, id, index, guard)
end

function filters.block_move(platform, id, source_index, source_guard, target_index, target_guard)
  if source_index == target_index then return false end
  local source = guarded_block(platform, id, source_index, source_guard)
  local target = guarded_block(platform, id, target_index, target_guard)
  if not source or not target then return false end
  move_block_positions(assignment(platform, id).blocks,
    source.editor_position or source_index, target.editor_position or target_index)
  return true, 'platform'
end

function filters.block_remove(platform, id, index)
  if not filters.block(platform, id, index) then return false end
  local blocks = filters.copy_blocks(assignment(platform, id))
  move_block_positions(blocks, blocks[index].editor_position or index, #blocks)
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
    target.items = filters.block_items(platform, block) or target.snapshot or {}
    target.group, target.snapshot = nil, nil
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
    target.group, target.items, target.snapshot = name, nil, nil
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
    candidate.group, candidate.items, candidate.snapshot = nil, board.copy(items), nil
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
  if owner and owner.valid and owner.name ~= group_holders.NAME and owner.force then
    return filters.refresh_group(owner.force, group)
  end
  return false
end

function filters.on_slot_changed(event)
  if writing > 0 or vanilla_groups.busy then
    return false
  end
  local section = event.section
  local owner = section and section.valid and section.owner
  local platform = owner and owner.valid and owner.type == 'space-platform-hub' and owner.surface.platform or nil
  local entry = platform and storage.v2 and storage.v2[platform.index]
  if not entry then
    return false
  end
  entry.dirty = true
  if event.slot_index ~= marker.SLOT then
    return false
  end
  for id, refs in pairs(entry.sections or {}) do
    local filter = entry.filters[id]
    for role, ref in pairs(refs) do
      local part = filter and live(ref) and ref.index == section.index and filters.compiled(filter)[role] or nil
      if part then
        keep(platform.index, filter, role, part, entry, section)
        return true
      end
    end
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
  local position = entry.assignment_order and position_of(entry.assignment_order, id)
  if position then table.remove(entry.assignment_order, position) end
  entry.next_id = entry.next_id or filters.next_id(platform)
  entry.filters[id] = nil
  count_links(entry)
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
  group_holders.release_all()
  for index, entry in pairs(managed()) do
    local platform = nil
    for _, force in pairs(game.forces) do
      platform = force.platforms[index] or platform
    end
    if platform and platform.valid and platform.hub and platform.hub.valid then
      release_hub(platform.hub, index)
      if not keep_hub_flags then
        platform.hub.providing_to_other_platforms = true
      end
    end
  end
  for _, force in pairs(game.forces) do
    for _, name in pairs(force.get_logistic_groups()) do
      if filters.own_group(name) then
        filters.dismiss_group(force, name)
      end
    end
  end
  for _, entry in pairs(managed()) do
    entry.sections = {}
    entry.section_count = nil
    entry.unmarked = nil
    entry.applied_location = false
    for _, filter in pairs(entry.filters) do
      filter.collectors = nil
      filter.broken = nil
    end
  end
  confirmed = {}
end

local function rediscover_items(section)
  local items, from = {}, {}
  for _, slot in pairs(section.filters) do
    local value = slot and slot.value
    if value and value.name and (value.type == nil or value.type == 'item') then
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

local function rediscover(platform, entry)
  local sections = platform.hub.get_logistic_sections()
  local found = {}
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    local mark = marker.read(section)
    if mark and section.is_manual and mark.platform_index == platform.index and not entry.filters[mark.id] then
      local record = found[mark.id]
      if not record then
        record = { kind = mark.kind, from = {}, req = nil, hold = nil }
        found[mark.id] = record
      end
      local place = mark.base == 'req' and marker.place(section) or nil
      if mark.kind == record.kind and (mark.base == filters.HOLD or place) then
        local items, from = rediscover_items(section)
        if place then
          for name in pairs(from) do record.from[name] = true end
          record.req = record.req or items
        else
          record.hold = record.hold or items
        end
      end
    end
  end
  local top = entry.next_id or 1
  for id, record in pairs(found) do
    entry.filters[id] = normalize({
      id = id, kind = record.kind, items = record.req or record.hold or {}, from = record.from,
      source = record.req and 'planet' or 'platforms',
      supply = record.req and 'platform' or 'planet',
    })
    top = math.max(top, id + 1)
  end
  entry.next_id = top
  entry.assignment_order = nil
  entry.links, entry.group_counts = 0, nil
  group_holders.sync(platform, nil)
end

local function restore_force_usage(force)
  for index, platform in pairs(force.platforms) do
    local entry = storage.v2 and storage.v2[index]
    if entry and platform.valid and platform.scheduled_for_deletion == 0 then
      sync_group_usage(platform, entry)
    end
  end
end

function filters.restore_group_usage()
  if not filters.enabled() then
    group_holders.release_all()
    return
  end
  group_holders.prune(storage.v2 or EMPTY)
  for _, force in pairs(game.forces) do restore_force_usage(force) end
end

function filters.on_forces_merged(force)
  if group_holders.reset_force(force) and filters.enabled() then restore_force_usage(force) end
end

function filters.migrate()
  local registry = managed()
  local alive = {}
  for _, force in pairs(game.forces) do
    for index, platform in pairs(force.platforms) do
      alive[index] = platform
    end
  end
  for index in pairs(registry) do
    if not alive[index] then
      registry[index] = nil
    end
  end
  for index in pairs(alive) do
    registry_entry({ index = index })
  end
  if known ~= registry then
    known = registry
    for index, entry in pairs(registry) do
      local platform = alive[index]
      if next(entry.filters) == nil and platform.valid and platform.hub and platform.hub.valid then
        rediscover(platform, entry)
      end
    end
  end
  local empty_next_ids
  for index, entry in pairs(registry) do
    if next(entry.filters) == nil then
      if (entry.next_id or 1) > 1 then
        empty_next_ids = empty_next_ids or {}
        empty_next_ids[index] = entry.next_id
      end
      registry[index] = nil
    else
      entry.applied_location = false
    end
  end
  storage.v2_empty_next_ids = empty_next_ids
  group_holders.prune(registry)
end

return filters
