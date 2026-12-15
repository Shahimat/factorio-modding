local SETTING = 'shm-orbital-logistics-enabled'
local EMPTY = {}
local GROUP_BATCH = 8
local WARNING = 'Orbital Logistics: section marker refused: '
local REPLACED = 'Orbital Logistics: request section replaced: '
local vanilla_groups = require('prototypes.vanilla_groups')
local group_holders = require('prototypes.group_holders')
local pods = require('prototypes.pods')
local item = require('prototypes.item')
local board = require('prototypes.board')
local marker = require('prototypes.marker')
local legacy_cleanup = require('prototypes.legacy_cleanup')
local rejection_notices = require('prototypes.rejection_notices')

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
local group_revision = 0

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

local function group_items(platform, group, cache)
  if cache and cache[group] ~= nil then return cache[group] or nil end
  local force = owner_force(platform)
  local items = force and vanilla_groups.read(force, group) or nil
  if cache then cache[group] = items or false end
  return items
end

local function read_block(platform, block, cache)
  if not block.group then return block.items or EMPTY end
  return group_items(platform, block.group, cache)
end

function filters.applied_block_items(block)
  if block.applied_snapshot ~= nil then return block.applied_snapshot or nil end
  if block.group then return block.snapshot end
  return block.items or EMPTY
end

local function keep_applied_snapshot(block)
  if block.applied_snapshot == nil then block.applied_snapshot = block.snapshot or false end
end

local function observed_items(block, items)
  keep_applied_snapshot(block)
  block.snapshot = items
end

function filters.block_items(platform, block)
  local pending = storage and storage.v2_group_updates
  if block.active ~= false and pending and pending[platform.index] then return filters.applied_block_items(block) end
  local items = read_block(platform, block)
  if items and block.group then observed_items(block, items) end
  return items
end

local function resolve(platform, filter, groups, save_snapshots)
  local merged, by_key, occurrences = {}, {}, {}
  local missing, missing_count = nil, 0
  for index, block in ipairs(filters.blocks_of(filter)) do
    local items
    if save_snapshots or block.active ~= false then items = read_block(platform, block, groups) end
    if items and save_snapshots then
      if save_snapshots == true then
        if block.group then observed_items(block, items) end
      elseif block.group or block.applied_snapshot ~= nil then
        save_snapshots[block] = items
      end
    end
    if block.active ~= false then
      if not items and not block.snapshot then
        missing, missing_count = missing or index, missing_count + 1
      end
      for _, entry in ipairs(items or block.snapshot or EMPTY) do
        local min = math.min(item.MAX_LOGISTIC_MIN, math.max(0, math.floor(entry.min or 0)))
        local key = item.key_of(entry)
        local existing = by_key[key]
        if not existing then
          local copy = { name = entry.name, quality = item.quality_of(entry), min = min }
          by_key[key] = { item = copy, block = index }
          merged[#merged + 1] = copy
          occurrences[key] = 1
        elseif existing.block ~= index then
          existing.item.min = math.min(item.MAX_LOGISTIC_MIN, existing.item.min + min)
          existing.block = index
          occurrences[key] = occurrences[key] + 1
        end
      end
    end
  end
  local remainder
  if missing then
    remainder = {}
    for _, prior in ipairs(filter.items or EMPTY) do
      local key = item.key_of(prior)
      local existing = by_key[key]
      local min = math.min(item.MAX_LOGISTIC_MIN, prior.min or 0) - (existing and existing.item.min or 0)
      local copy = board.copy_entry(prior, prior.pos)
      copy.min = math.max(0, min)
      remainder[#remainder + 1] = copy
      if existing then
        existing.item.min = existing.item.min + copy.min
      else
        merged[#merged + 1] = copy
      end
      occurrences[key] = (occurrences[key] or 0) + missing_count
    end
  end
  return merged, occurrences, remainder, missing
end

function filters.resolve(platform, filter)
  return resolve(platform, filter, {}, true)
end

local function copy_input(filter)
  local items = {}
  for _, entry in ipairs(filter.items or {}) do
    items[#items + 1] = board.copy_entry(entry, entry.pos)
  end
  local from, to = {}, {}
  for name, enabled in pairs(filter.from or {}) do
    if enabled then from[name] = true end
  end
  for name, enabled in pairs(filter.to or {}) do
    if enabled then to[name] = true end
  end
  return {
    id = filter.id, name = filter.name, kind = filter.kind,
    from = from, to = to, source = filter.source, sink = filter.sink, proxy = filter.proxy,
    supply = filter.supply, items = items, blocks = filter.blocks,
  }
end

function filters.own_items(resolved, id, records, owners)
  local own, duplicates = {}, {}
  for _, entry_item in ipairs(resolved[id] or {}) do
    local key = item.key_of(entry_item)
    local holder = owners and owners[key] or filters.item_owner_of(resolved, key)
    if holder ~= id and (not records or filters.conflict_reason(records[id], records[holder])) then
      duplicates[key] = holder
    else
      own[#own + 1] = entry_item
    end
  end
  return own, duplicates
end

function filters.item_owner_of(resolved, key, except, records, proposed)
  local owner, reason
  for other_id, items in pairs(resolved) do
    if other_id ~= except and (not owner or other_id < owner) then
      for _, entry_item in ipairs(items) do
        if item.key_of(entry_item) == key then
          local difference = proposed and filters.conflict_reason(proposed, records[other_id])
          if not proposed or difference then owner, reason = other_id, difference end
          break
        end
      end
    end
  end
  return owner, reason
end

function filters.foreign_of(resolved, id, items, records, proposed)
  local wanted, foreign = {}, {}
  for _, entry in ipairs(items or EMPTY) do
    if entry.name then wanted[item.key_of(entry)] = true end
  end
  for other, entries in pairs(resolved) do
    if other ~= id and (not proposed or filters.conflict_reason(proposed, records[other])) then
      for _, entry in ipairs(entries) do
        local key = item.key_of(entry)
        if wanted[key] and (not foreign[key] or other < foreign[key]) then foreign[key] = other end
      end
    end
  end
  return foreign
end

local function same_items(a, b)
  if a == b then return true end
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

function filters.resolve_all(platform, groups, save_snapshots)
  local resolved, occurrences = {}, {}
  groups = groups or {}
  for id, filter in filters.each(platform) do
    resolved[id], occurrences[id] = resolve(platform, filter, groups, save_snapshots)
  end
  return resolved, occurrences
end

local function source_of(filter)
  return filters.SOURCES[filter.source] and filter.source or 'planet'
end

local function supply_of(filter)
  return filter.supply == 'planet' and 'planet' or 'platform'
end

local function same_places(a, b)
  for name, enabled in pairs(a or EMPTY) do
    if enabled and not (b and b[name]) then return false end
  end
  for name, enabled in pairs(b or EMPTY) do
    if enabled and not (a and a[name]) then return false end
  end
  return true
end

function filters.conflict_reason(left, right)
  if left.kind ~= right.kind then return 'kind' end
  if not same_places(left.from, right.from) then return 'from' end
  if left.kind == 'depot' then
    if supply_of(left) ~= supply_of(right) then return 'supply' end
    if (left.proxy == true) ~= (right.proxy == true) then return 'proxy' end
  else
    if source_of(left) ~= source_of(right) then return 'source' end
    if left.kind == 'transport' then
      if not same_places(left.to, right.to) then return 'to' end
      if filters.sink_of(left) ~= filters.sink_of(right) then return 'sink' end
    end
  end
end

function filters.foreign_items(platform, id, items, proposed, groups)
  local entry = entry_of(platform)
  if not entry then return {} end
  return filters.foreign_of(filters.resolve_all(platform, groups), id, items, entry.filters, proposed or entry.filters[id])
end

function filters.item_owner(platform, key)
  return filters.item_owner_of(filters.resolve_all(platform), key, nil)
end

function filters.shared_quota(platform, id, key)
  local entry = entry_of(platform)
  local quota = entry and entry.shared_quotas and entry.shared_quotas[key]
  if quota and quota.by_id[id] ~= nil then return quota end
  return nil
end

function filters.physical_items(filter)
  return filter.physical_items or filter.items or EMPTY
end

local function uses_group(filter, group, active_only)
  for _, block in ipairs(filters.blocks_of(filter)) do
    if block.group == group and (not active_only or block.active ~= false) then return true end
  end
  return false
end

local function group_edit_check(group, edited, groups)
  local positions = {}
  for index, slot in ipairs(edited) do positions[item.key_of(slot)] = index end
  return { group = group, edited = edited, positions = positions, matches = {}, groups = groups }
end

local function first_edited_pair(items, check)
  local first = check.matches[items]
  if first ~= nil then return first end
  first = false
  for _, slot in ipairs(items) do
    local position = check.positions[item.key_of(slot)]
    if position and (not first or position < first) then first = position end
    if first == 1 then break end
  end
  check.matches[items] = first
  return first
end

local function affected_pair(platform, filter, check)
  local first
  for _, block in ipairs(filters.blocks_of(filter)) do
    if block.active ~= false then
      if block.group == check.group then return 1 end
      local items = read_block(platform, block, check.groups) or block.snapshot or filter.items or EMPTY
      local position = first_edited_pair(items, check)
      if position and (not first or position < first) then first = position end
      if first == 1 then break end
    end
  end
  return first
end

local function group_conflict(platform, check, preferred)
  local entry = entry_of(platform)
  if not entry then return end
  local records, claimant = entry.filters, preferred
  if not (claimant and records[claimant] and uses_group(records[claimant], check.group, true)) then
    claimant = nil
    for id, filter in pairs(records) do
      if (not claimant or id < claimant) and uses_group(filter, check.group, true) then claimant = id end
    end
  end
  if not claimant then return end
  local policy = records[claimant]
  local first, holder, reason
  for id, other in pairs(records) do
    if id ~= claimant and (first ~= 1 or id < holder) then
      local field = filters.conflict_reason(policy, other)
      local position = field and affected_pair(platform, other, check)
      if position and (not first or position < first or position == first and id < holder) then
        first, holder, reason = position, id, field
      end
    end
  end
  if holder then return item.key_of(check.edited[first]), holder, claimant, reason end
end

local function group_notice(platform, id, filter, notice, attempt)
  local group = attempt.group
  local name, quality = item.split(notice.item)
  local existing = platform.force.get_logistic_group(group)
  if attempt.binding then
    local block = filters.block(platform, id, attempt.binding.index, attempt.binding.guard)
    if existing or not block or not board.holds(read_block(platform, block) or EMPTY, name, quality) then return end
  elseif not existing or not uses_group(filter, group) then
    return
  end
  local target = platform
  if attempt.other_platform_index then
    target = platform.force.platforms[attempt.other_platform_index]
    if not (target and target.valid and target.force == platform.force and target.scheduled_for_deletion == 0) then return end
  end
  local edited = { { name = name, quality = quality } }
  local key, holder, claimant, reason = group_conflict(target, group_edit_check(group, edited, {}), attempt.claimant)
  if not key then return end
  local result = { item = key, other = holder, reason = reason, tick = notice.tick }
  if target.index ~= platform.index then
    local other_name = assignment(target, holder).name
    result.other_platform_index = target.index
    result.other_platform_name = target.name and target.name ~= '' and target.name or tostring(target.index)
    result.other_caption = other_name and other_name ~= '' and other_name or { 'shm-orbital-logistics.assignment-unnamed', holder }
  elseif holder == id then
    result.other = claimant
  end
  return result
end

function filters.notice(platform, id)
  local notice = rejection_notices.get(platform, id)
  if not notice then return nil end
  local entry = entry_of(platform)
  local filter = entry and entry.filters[id]
  if filter then
    local attempt = type(notice.reason) == 'table' and notice.reason or EMPTY
    if attempt.group then
      local result = group_notice(platform, id, filter, notice, attempt)
      if result then return result end
    else
      local name, quality = item.split(notice.item)
      local fulfilled = not attempt.policy and not attempt.had_pair and board.holds(filter.items or EMPTY, name, quality)
      if not fulfilled then
        local resolved = filters.resolve_all(platform)
        if not attempt.requires_item or board.holds(resolved[id], name, quality) then
          local holder, reason = filters.item_owner_of(resolved, notice.item, id, entry.filters, attempt.policy or filter)
          if holder then return { item = notice.item, other = holder, tick = notice.tick, reason = notice.reason and reason } end
        end
      end
    end
  end
  rejection_notices.remove(platform, id)
end

function filters.reject_foreign(platform, id, items, proposed, previous_counts, groups)
  local current = assignment(platform, id)
  if not (proposed or current) or not items or not next(items) then
    return false
  end
  local foreign = filters.foreign_items(platform, id, items, proposed, groups)
  for _, entry in ipairs(items) do
    local key = item.key_of(entry)
    if foreign[key] then
      local other = assignment(platform, foreign[key])
      local reason = filters.conflict_reason(proposed or current, other)
      if proposed then
        reason = { field = reason, requires_item = previous_counts and previous_counts[key] ~= nil, policy = {
          kind = proposed.kind, from = proposed.from, to = proposed.to, source = proposed.source,
          sink = proposed.sink, supply = proposed.supply, proxy = proposed.proxy,
        } }
      elseif current and board.holds(current.items or EMPTY, entry.name, item.quality_of(entry)) then
        reason = { field = reason, had_pair = true }
      end
      rejection_notices.set(platform, id, key, foreign[key], reason)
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
  if collectors and filter.kind == 'depot' and filter.supply == 'planet' and filter.proxy and filters.working(filter, location) then
    return true
  end
  if filters.gives_to_pad(filter, location) then
    return false
  end
  return not (filters.planet_intake(filter) and filters.takes_from_planet(filter, location))
end

function filters.hold_used(filter)
  return filter.kind ~= 'transport' or next(filter.to or EMPTY) ~= nil or filters.sink_of(filter) == 'platforms'
    or (next(filter.from or EMPTY) ~= nil and not filters.planet_intake(filter))
end

function filters.compile(filter, planets)
  local items = filters.physical_items(filter)
  local plan = {}
  if #items == 0 then
    return plan
  end
  if filters.planet_intake(filter) then
    for _, place in ipairs(filters.intake_planets(filter, planets)) do
      local role = filters.req_role(place)
      local slots = {}
      for _, entry in ipairs(items) do
        slots[#slots + 1] = { name = entry.name, quality = item.quality_of(entry),
          min = math.min(item.MAX_LOGISTIC_MIN, entry.min or 0), import_from = place }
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
  for _, entry in ipairs(filters.physical_items(filter)) do
    local key = item.key_of(entry)
    local have = (contents or {})[key] or 0
    local on_the_way = (incoming or {})[key] or 0
    total = total + math.max(0, (entry.min or 0) - have - on_the_way)
  end
  return total
end

local function normalize_settings(filter)
  filter.source = source_of(filter)
  filter.name = filter.name or ''
  filter.from = filter.from or {}
  filter.to = filter.to or {}
  filter.proxy = filter.proxy == true
  filter.supply = supply_of(filter)
  filter.sink = filters.sink_of(filter)
end

local function normalize(filter)
  filter.kind = filters.KINDS[filter.kind] and filter.kind or nil
  normalize_settings(filter)
  filter.items = filter.items or {}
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

local function dropped_role(section, platform_index, drops)
  if not section.is_manual then return false end
  local mark = marker.read(section)
  if not mark then
    local parsed = filters.parse(section.group)
    local roles = parsed and parsed.platform_index == platform_index and drops[parsed.id]
    return roles and roles[parsed.role]
  end
  local roles = mark.platform_index == platform_index and drops[mark.id]
  if not roles then return false end
  if mark.base == filters.HOLD then return roles[filters.HOLD] end
  local place = marker.place(section)
  return place and roles[filters.req_role(place)]
end

local function forget_unmarked(hub, entry, id, roles, indices)
  local refs = entry.sections and entry.sections[id]
  if not (entry.unmarked and refs) then return end
  for role in pairs(roles or refs) do
    local key = role_key(id, role)
    if entry.unmarked[key] then
      if live(refs[role]) and refs[role].owner == hub then indices[refs[role].index] = true end
      entry.unmarked[key] = nil
    end
  end
  if not next(entry.unmarked) then entry.unmarked = nil end
end

local function drop_sections(hub, platform_index, entry, drops)
  local unmarked = {}
  for id, roles in pairs(drops) do
    forget_unmarked(hub, entry, id, roles, unmarked)
    local refs = entry.sections and entry.sections[id]
    for role in pairs(roles) do
      if refs then refs[role] = nil end
      confirmed[own_key(platform_index, id, role)] = nil
    end
  end
  local sections = hub.get_logistic_sections()
  if sections.sections_count ~= entry.section_count then entry.dirty = true end
  for index = sections.sections_count, 1, -1 do
    local section = sections.get_section(index)
    if unmarked[index] or dropped_role(section, platform_index, drops) then
      local group = section.group
      sections.remove_section(index)
      release_group(hub.force, group)
    end
  end
  remember(hub, entry)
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
  local entry, unmarked = storage.v2[platform_index], {}
  forget_unmarked(hub, entry, filter.id, nil, unmarked)
  local sections = hub.get_logistic_sections()
  for index = sections.sections_count, 1, -1 do
    local section = sections.get_section(index)
    if unmarked[index] or ours(section, platform_index, filter.id) then
      local group = section.group
      sections.remove_section(index)
      release_group(hub.force, group)
    end
  end
  for role in pairs(filters.compiled(filter)) do
    confirmed[own_key(platform_index, filter.id, role)] = nil
  end
  remember(hub, entry)
end

local function release_hub(hub, platform_index)
  local entry, unmarked = storage.v2[platform_index], {}
  for id in pairs(entry.filters) do forget_unmarked(hub, entry, id, nil, unmarked) end
  local sections = hub.get_logistic_sections()
  for index = sections.sections_count, 1, -1 do
    if unmarked[index] or ours(sections.get_section(index), platform_index) then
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
  local place = platform.space_location
  local location = place and place.name
  if entry.location ~= location or entry.applied_location == nil then
    entry.location = location
    entry.applied_location = false
  end
  return filters.hub_of(platform)
end

local function settle(filter, role, section, problem, entry)
  if not section or problem then
    set_broken(filter, role)
  elseif filter.broken or entry.unmarked then
    unmark(entry, filter, role, role_key(filter.id, role))
  end
end

function filters.apply(platform, known_enabled)
  local platform_index = platform.index
  local entry = storage.v2 and storage.v2[platform_index]
  if not entry then
    return
  end
  local hub = filters.hub_of(platform)
  if not (hub and hub.valid) then
    return
  end
  if entry.links ~= 0 and (known_enabled or filters.enabled()) then sync_group_usage(platform, entry) end
  if hub.providing_to_other_platforms then
    hub.providing_to_other_platforms = false
  end
  local location = entry.location
  local moved = entry.applied_location ~= location
  prepare(hub, platform_index, entry)
  local contents, incoming = nil, nil
  for _, filter in pairs(entry.filters) do
    local plan = filters.compiled(filter)
    local shortage = filters.needs_deficit(filter, location)
    for role, part in pairs(plan) do
      local section, created, problem = role_section(hub, platform_index, filter, part, entry)
      settle(filter, role, section, problem, entry)
      if section and (moved or shortage or created) then
        local active
        if role == filters.HOLD then
          active = filters.hold_active(filter, location, filter.collectors == true)
        else
          local deficit
          if shortage and part.place == location then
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

local function valid_slots(items, previous)
  local seen = {}
  for _, entry in ipairs(items or EMPTY) do
    if not entry.name then return false end
    local key = item.key_of(entry)
    if seen[key] then return false end
    seen[key] = true
    if (entry.min or 0) > item.MAX_LOGISTIC_MIN then
      local kept = false
      for _, old in ipairs(previous or EMPTY) do
        if item.key_of(old) == key and old.min == entry.min then kept = true break end
      end
      if not kept then return false end
    end
  end
  return true
end

local function rejects_edit(platform, filter, previous)
  local groups = {}
  local proposed, counts = resolve(platform, filter, groups)
  if #proposed == 0 then return false end
  local before, previous_counts = {}, {}
  if previous then before, previous_counts = resolve(platform, previous, groups) end
  if not previous or filters.conflict_reason(previous, filter) then
    return filters.reject_foreign(platform, filter.id, proposed, filter, previous_counts, groups)
  end
  local old_min, edited = {}, {}
  for _, quota in ipairs(before) do old_min[item.key_of(quota)] = quota.min end
  for _, quota in ipairs(proposed) do
    local key = item.key_of(quota)
    local prior = previous_counts[key] or 0
    if counts[key] > prior or counts[key] == prior and quota.min ~= old_min[key] then edited[#edited + 1] = quota end
  end
  return filters.reject_foreign(platform, filter.id, edited, nil, nil, groups)
end

local function store(platform, input, keep_tokens, check_edit)
  if not filters.KINDS[input.kind] then
    return nil
  end
  local filter = normalize(copy_input(input))
  local next_id = filters.next_id(platform)
  filter.id = filter.id or next_id
  local previous = assignment(platform, filter.id)
  if check_edit then
    local prior_blocks = previous and filters.blocks_of(previous) or EMPTY
    for index, block in ipairs(filter.blocks) do
      local prior = prior_blocks[index]
      if not valid_slots(block.items, prior and prior.items) then return nil end
    end
    if rejects_edit(platform, filter, previous) then return nil, 'platform' end
  end
  local entry = registry_entry(platform)
  entry.next_id = math.max(next_id, filter.id + 1)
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
    rejection_notices.remove(platform, filter.id)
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
  return store(platform, input, false, true)
end

function filters.add(platform)
  return filters.set(platform, { name = 'Assignment ' .. filters.next_id(platform), kind = 'reserve' })
end

local function patch_assignment(platform, id, patch, keep_tokens, check_edit)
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
  return store(platform, input, keep_tokens, check_edit)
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
  local stored, scope = patch_assignment(platform, id, patch, patch.blocks == nil, true)
  return stored or false, scope
end

function filters.group_names(force)
  local names = {}
  for _, name in ipairs(force.get_logistic_groups()) do
    names[name] = true
  end
  return names
end

local function copy_remainder(items, carries_minimum)
  local kept = board.copy(items or EMPTY)
  if not carries_minimum then
    for _, slot in ipairs(kept) do slot.min = 0 end
  end
  return kept
end

local function recovered_items(platform, filter, block, index, groups)
  if block.snapshot then return board.copy(block.snapshot) end
  if block.active == false then return {} end
  local _, _, remainder, missing = resolve(platform, filter, groups)
  return copy_remainder(remainder, index == missing)
end

function filters.recover_groups(platform, cache, groups)
  local entry = storage.v2 and storage.v2[platform.index]
  if not entry then
    return false
  end
  if entry.links ~= 0 and not entry.group_counts then
    count_links(entry)
  end
  if entry.links == 0 then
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
  local missing = false
  for group in pairs(entry.group_counts) do
    if not names[group] then missing = true break end
  end
  if not missing then return false end
  groups = groups or {}
  for _, filter in pairs(entry.filters) do
    local remainder, first_missing
    for index, block in ipairs(filters.blocks_of(filter)) do
      if block.group and not names[block.group] then
        local kept
        if block.snapshot or block.active == false then
          kept = board.copy(block.snapshot or EMPTY)
        else
          if not remainder then
            local _, _, rest, first = resolve(platform, filter, groups)
            remainder, first_missing = rest or EMPTY, first
          end
          kept = copy_remainder(remainder, index == first_missing)
        end
        keep_applied_snapshot(block)
        block.group, block.items, block.snapshot = nil, kept, nil
      end
    end
  end
  count_links(entry)
  return true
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

local function append_update(order, index)
  local last = order.last
  order.links[index] = { previous = last }
  if last then order.links[last].next = index else order.first = index end
  order.last = index
end

local function group_update_order(pending)
  local order = storage.v2_group_update_order
  if not order then
    order = { links = {} }
    for _, index in ipairs(sorted_keys(pending)) do append_update(order, index) end
    storage.v2_group_update_order = order
  end
  return order
end

local function queue_group_update(platform)
  local pending = storage.v2_group_updates
  if not pending then
    pending = {}
    storage.v2_group_updates = pending
    storage.v2_group_update_order = { links = {} }
  end
  local index = platform.index
  if not pending[index] then append_update(group_update_order(pending), index) end
  pending[index] = platform
end

local function finish_group_update(index)
  local pending = storage.v2_group_updates
  if not (pending and pending[index]) then return end
  local order = group_update_order(pending)
  local link = order.links[index]
  local before, after = link.previous, link.next
  if before then order.links[before].next = after else order.first = after end
  if after then order.links[after].previous = before else order.last = before end
  order.links[index], pending[index] = nil, nil
  if not order.first then storage.v2_group_updates, storage.v2_group_update_order = nil, nil end
end

local function update_platforms(affected, names, immediate, notify, groups)
  if #affected == 0 then return false end
  group_revision = group_revision + 1
  local revision = group_revision
  local idle = not storage.v2_group_updates
  groups = groups or {}
  for _, platform in ipairs(affected) do queue_group_update(platform) end
  if not idle then return true end
  for _, platform in ipairs(affected) do
    if #affected <= GROUP_BATCH or platform == immediate then
      if revision ~= group_revision then names, groups, revision = {}, {}, group_revision end
      local force = platform.force.name
      groups[force] = groups[force] or {}
      filters.resync(platform, nil, nil, names, nil, groups[force])
      if notify and filters.recovered_hook then filters.recovered_hook(platform) end
    end
  end
  return true
end

function filters.finish_recovery(affected, names)
  return update_platforms(affected, names, nil, true)
end

function filters.recover_force(force)
  local affected = {}
  local names = {}
  for _, platform in pairs(force.platforms) do
    if platform.valid and filters.recover_groups(platform, names) then affected[#affected + 1] = platform end
  end
  return filters.finish_recovery(affected, names)
end

local function write_changes(platform, entry, changes, membership_changed)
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
  local drops = {}
  for _, change in ipairs(changes) do
    local plan = filters.compiled(change.filter)
    for role in pairs(change.before and filters.compiled(change.before) or EMPTY) do
      if not plan[role] then
        local id = change.filter.id
        drops[id] = drops[id] or {}
        drops[id][role] = true
      end
    end
  end
  if next(drops) then drop_sections(hub, platform.index, entry, drops) end
  prepare(hub, platform.index, entry)
  for _, change in ipairs(changes) do
    local filter = change.filter
    local plan = filters.compiled(filter)
    local broken
    for _, role in ipairs(sorted_keys(plan)) do
      local section, _, problem = write_section(hub, platform.index, filter, plan[role], entry)
      if not section or problem then
        broken = broken or {}
        broken[role] = true
      end
    end
    filter.broken = broken
  end
  remember(hub, entry)
  filters.apply(platform)
  if filters.changed_hook then
    filters.changed_hook(platform, membership_changed)
  end
end

function filters.write(platform, filter, previous)
  local entry = entry_of(platform)
  if entry then write_changes(platform, entry, { { filter = filter, before = previous } }) end
end

local function contributions(entry, resolved, occurrences)
  local owners, owner_min, shared = {}, {}, {}
  for id, items in pairs(resolved) do
    for _, quota in ipairs(items) do
      local key = item.key_of(quota)
      if not owners[key] or id < owners[key] then owners[key], owner_min[key] = id, quota.min end
    end
  end
  local own, duplicates = {}, {}
  for id in pairs(resolved) do
    own[id], duplicates[id] = filters.own_items(resolved, id, entry.filters, owners)
    for _, quota in ipairs(own[id]) do
      local key = item.key_of(quota)
      local owner = owners[key]
      if owner ~= id or occurrences[id][key] > 1 then
        local record = shared[key]
        if not record then
          record = { total = owner_min[key], by_id = { [owner] = owner_min[key] } }
          shared[key] = record
        end
        if owner ~= id then
          record.total = math.min(item.MAX_LOGISTIC_MIN, record.total + quota.min)
          record.by_id[id] = quota.min
        end
      end
    end
  end
  return own, duplicates, owners, next(shared) and shared or nil
end

local function physical_items(id, items, owners, shared)
  if not shared then return items end
  local physical = {}
  for _, quota in ipairs(items) do
    local key = item.key_of(quota)
    if owners[key] == id then
      local record = shared[key]
      if record and record.total ~= quota.min then
        physical[#physical + 1] = { name = quota.name, quality = quota.quality, min = record.total }
      else
        physical[#physical + 1] = quota
      end
    end
  end
  return physical
end

function filters.resync(platform, id, previous, cache, rewrite_all, groups)
  local entry = entry_of(platform)
  if not entry then return false end
  local revision = group_revision
  if not entry.quotas_rebuilt then
    rewrite_all = rewrite_all or entry.quotas_rebuilt == false
    for _, filter in pairs(entry.filters) do normalize_settings(filter) end
  end
  groups = groups or {}
  if entry.links ~= 0 then filters.recover_groups(platform, cache, groups) end
  if (entry.links ~= 0 or group_holders.tracks(platform.index)) and filters.enabled() then
    sync_group_usage(platform, entry)
  end
  local snapshots = {}
  local resolved, occurrences = filters.resolve_all(platform, groups, snapshots)
  local own, duplicates, owners, shared = contributions(entry, resolved, occurrences)
  local changes = {}
  for _, other_id in ipairs(sorted_keys(entry.filters)) do
    local filter = entry.filters[other_id]
    local items = own[other_id]
    local physical = physical_items(other_id, items, owners, shared)
    if rewrite_all or id == other_id or not same_items(items, filter.items)
      or not same_items(physical, filters.physical_items(filter)) or not same_map(duplicates[other_id], filter.duplicates) then
      local updated = {}
      for field, value in pairs(filter) do updated[field] = value end
      updated.blocks = filters.blocks_of(filter)
      updated.items, updated.duplicates, updated.compiled = items, duplicates[other_id], nil
      updated.physical_items = not same_items(physical, items) and physical or nil
      entry.filters[other_id] = updated
      local before = filter
      if other_id == id then before = previous end
      changes[#changes + 1] = { filter = updated, before = before }
    end
  end
  if #changes > 0 then
    local first_assignment = id ~= nil and previous == nil and next(entry.filters) == id and next(entry.filters, id) == nil
    entry.quotas_rebuilt = false
    local ok, failure = pcall(write_changes, platform, entry, changes, first_assignment)
    if not ok then
      entry.dirty = true
      queue_group_update(platform)
      error(failure, 0)
    end
  end
  for block, items in pairs(snapshots) do
    if block.group then block.snapshot = items end
    block.applied_snapshot = nil
  end
  entry.shared_quotas = shared
  entry.quotas_rebuilt = true
  local pending = storage.v2_group_updates
  if pending and pending[platform.index] then
    finish_group_update(platform.index)
    if revision ~= group_revision then queue_group_update(platform) end
  end
  return #changes > 0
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

function filters.rewrite_all(only_old)
  local cache = {}
  for index, entry in pairs(managed()) do
    if not only_old or not entry.quotas_rebuilt then
      local platform = registered(index)
      if platform then filters.resync(platform, nil, nil, cache, true) end
    end
  end
end

local function links_to(entry, group)
  if not entry or entry.links == 0 then return false end
  if entry.group_counts then return entry.group_counts[group] ~= nil end
  for _, filter in pairs(entry.filters) do
    if uses_group(filter, group) then return true end
  end
  return false
end

local function include_linked(list, entry, group, platform, preferred)
  if links_to(entry, group) then
    if platform == preferred then table.insert(list, 1, platform) else list[#list + 1] = platform end
  end
end

local function linked_platforms(force, group, preferred, second_group)
  local affected, additional = {}, second_group and {}
  for _, platform in pairs(force.platforms) do
    local entry = platform.valid and entry_of(platform)
    if entry and entry.links ~= 0 and platform.scheduled_for_deletion == 0 then
      include_linked(affected, entry, group, platform, preferred)
      if additional then include_linked(additional, entry, second_group, platform, preferred) end
    end
  end
  return affected, additional
end

local function change_group_links(affected, group, visit, immediate, additional)
  for _, platform in ipairs(affected) do
    local entry = entry_of(platform)
    for _, filter in pairs(entry.filters) do
      for _, block in ipairs(filters.blocks_of(filter)) do
        if block.group == group then visit(block) end
      end
    end
    count_links(entry)
  end
  if additional and #additional > 0 then
    local included = {}
    for _, platform in ipairs(affected) do included[platform.index] = true end
    for _, platform in ipairs(additional) do
      if not included[platform.index] then affected[#affected + 1] = platform end
    end
  end
  return update_platforms(affected, {}, immediate)
end

function filters.refresh_group(force, group, immediate)
  return update_platforms(linked_platforms(force, group, immediate), {}, immediate)
end

function filters.pending_group_updates()
  return storage.v2_group_updates
end

function filters.flush_group_updates()
  local pending = storage.v2_group_updates
  if not pending then return end
  local order = group_update_order(pending)
  if not order.first then
    storage.v2_group_updates, storage.v2_group_update_order = nil, nil
    return
  end
  local names, groups = {}, {}
  local revision = group_revision
  for _ = 1, GROUP_BATCH do
    local index = order.first
    if not index then break end
    local platform = pending[index]
    if platform.valid and platform.scheduled_for_deletion == 0 and entry_of(platform) then
      if revision ~= group_revision then names, groups, revision = {}, {}, group_revision end
      local force = platform.force.name
      groups[force] = groups[force] or {}
      local ok, failure = pcall(filters.resync, platform, nil, nil, names, nil, groups[force])
      if not ok then
        finish_group_update(index)
        queue_group_update(platform)
        error(failure, 0)
      end
      if filters.recovered_hook then filters.recovered_hook(platform) end
    else
      finish_group_update(index)
    end
  end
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
  if active and filters.reject_foreign(platform, id, read_block(platform, block) or block.snapshot or EMPTY) then
    return false, 'platform'
  end
  local blocks = filters.copy_blocks(assignment(platform, id))
  blocks[index].active = active
  return write_blocks(platform, id, blocks)
end

local function rejects_group_edit(platform, id, group, edited, added, affected, groups, binding)
  if #edited == 0 then return false end
  local local_check = group_edit_check(group, edited, groups)
  local remote_check = local_check
  if #added ~= #edited then remote_check = #added > 0 and group_edit_check(group, added, groups) or nil end
  for _, target in ipairs(affected) do
    local local_edit = target.index == platform.index
    local check = local_edit and local_check or remote_check
    if not check then break end
    local key, holder, claimant, reason = group_conflict(target, check, local_edit and id or nil)
    if holder then
      local attempt = { field = reason, group = group, claimant = claimant, binding = binding }
      if not local_edit then
        attempt.other_platform_index = target.index
      elseif holder == id then
        holder = claimant
      end
      rejection_notices.set(platform, id, key, holder, attempt)
      return true
    end
  end
  return false
end

local function write_board(platform, id, index, block, current, items)
  if board.same(current, items) then return true end
  if not valid_slots(items, current) then return false end
  local existing, edited, added = {}, {}, {}
  for _, entry in ipairs(current) do
    existing[item.key_of(entry)] = entry.min or 0
  end
  for _, entry in ipairs(items) do
    local key = item.key_of(entry)
    if existing[key] ~= (entry.min or 0) then edited[#edited + 1] = entry end
    if block.group and existing[key] == nil then added[#added + 1] = entry end
  end
  if block.group then
    local affected = linked_platforms(platform.force, block.group, platform)
    local groups = {}
    if rejects_group_edit(platform, id, block.group, edited, added, affected, groups) then return false, 'platform' end
    if not vanilla_groups.write(platform.hub, block.group, items) then return false end
    update_platforms(affected, {}, platform, false, { [platform.force.name] = groups })
    return true, 'force'
  end
  if block.active ~= false and filters.reject_foreign(platform, id, edited) then return false, 'platform' end
  local blocks = filters.copy_blocks(assignment(platform, id))
  blocks[index].items = items
  return write_blocks(platform, id, blocks)
end

function filters.board_set(platform, id, index, items)
  local block = filters.block(platform, id, index)
  local current = block and read_block(platform, block)
  if not current then return false end
  return write_board(platform, id, index, block, current, items)
end

function filters.board_pick(platform, id, index, name, quality, pos)
  local block = filters.block(platform, id, index)
  local current = block and read_block(platform, block)
  local items = current and board.add(current, name, quality, 0, pos)
  if not items then return false end
  return write_board(platform, id, index, block, current, items)
end

function filters.slot(platform, id, index, pos, name, quality, expected_block)
  local block = filters.block(platform, id, index, expected_block)
  local current = block and read_block(platform, block)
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

local function rejects_new_name(platform, id, index, block, name, affected, items)
  if #affected == 0 then return false end
  items = items or read_block(platform, block) or EMPTY
  local binding = { index = index, guard = filters.block_guard(block, index) }
  return rejects_group_edit(platform, id, name, items, items, affected, {}, binding)
end

function filters.block_rename(platform, id, index, text, expected)
  local block = filters.block(platform, id, index, expected)
  local name = trimmed(text)
  if not block or not vanilla_groups.player_name(block.group) or not vanilla_groups.player_name(name)
    or block.group == name then return false end
  local old = block.group
  if platform.force.get_logistic_group(name) then return false end
  local affected, additional = linked_platforms(platform.force, old, platform, name)
  if rejects_new_name(platform, id, index, block, name, additional) then return false, 'platform' end
  if not vanilla_groups.rename(platform, old, name) then return false end
  change_group_links(affected, old, function(candidate) candidate.group = name end, platform, additional)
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
  local additional
  if name == '' then
    target.items = read_block(platform, block) or recovered_items(platform, assignment(platform, id), block, index, {})
    target.group, target.snapshot = nil, nil
  else
    if not vanilla_groups.player_name(name) then return false end
    local linked = vanilla_groups.read(platform.force, name)
    if known_names and listed(known_names, name) ~= (linked ~= nil) then return false end
    if linked then
      if block.active ~= false and filters.reject_foreign(platform, id, linked) then return false, 'platform' end
    elseif block.group and whole then
      return filters.block_rename(platform, id, index, name, expected)
    else
      local current = read_block(platform, block)
      if not current then return false end
      additional = linked_platforms(platform.force, name, platform)
      if rejects_new_name(platform, id, index, block, name, additional, current) then return false, 'platform' end
      if not vanilla_groups.write(platform.hub, name, current) then return false end
    end
    target.group, target.items, target.snapshot = name, nil, nil
  end
  local stored, scope = write_blocks(platform, id, blocks)
  if additional then
    if not stored then
      assert(vanilla_groups.delete(platform.force, name))
      return false
    end
    if additional[1] == platform then table.remove(additional, 1) end
    update_platforms(additional, {})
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
  change_group_links(linked_platforms(force, name, platform), name, function(candidate)
    keep_applied_snapshot(candidate)
    candidate.group, candidate.items, candidate.snapshot = nil, board.copy(items), nil
  end, platform)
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
  rejection_notices.remove(platform, id)
  if not filters.resync(platform) then
    entry.version = (entry.version or 0) + 1
    entry.applied_location = false
    if filters.changed_hook then filters.changed_hook(platform, next(entry.filters) == nil) end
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
  entry.quotas_rebuilt, entry.shared_quotas = nil, nil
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
