local PREFIX = '⚙ Orbital Logistics — v2 '
local HOLD = 'hold'
local NORMAL = 'normal'
local SOURCES = { planet = true, platforms = true, any = true }
local SINKS = { planet = true, platforms = true, any = true }
local HUB_SECTIONS = 100

local marker = require('prototypes.marker')

local seed = {}

local function group_name(platform_index, filter, role)
  return PREFIX .. 'p' .. platform_index .. ' f' .. filter.id .. ' ' .. filter.kind .. ' ' .. role .. ' · ' .. filter.name
end

seed.group_name = group_name

local function sorted(set)
  local names = {}
  for name in pairs(set) do names[#names + 1] = name end
  table.sort(names)
  return names
end

local function planets()
  local names = {}
  for name, prototype in pairs(prototypes.space_location) do
    if prototype.map_gen_settings ~= nil then names[#names + 1] = name end
  end
  table.sort(names)
  return names
end

local function record(spec, id, token)
  local from, to, items, inline = {}, {}, {}, {}
  for _, name in ipairs(spec.from or {}) do from[name] = true end
  for _, name in ipairs(spec.to or {}) do to[name] = true end
  for index, entry in ipairs(spec.items or {}) do
    local quality, minimum = entry[3] or NORMAL, math.max(0, math.floor(entry[2] or 0))
    local pos = math.floor(entry[4] or 0)
    items[index] = { name = entry[1], quality = quality, min = minimum }
    inline[index] = { name = entry[1], quality = quality, min = minimum, pos = pos >= 1 and pos or nil }
  end
  return {
    id = id, name = spec.name or '', kind = spec.kind, from = from, to = to,
    source = SOURCES[spec.source] and spec.source or 'planet',
    sink = SINKS[spec.sink] and spec.sink or 'any',
    proxy = spec.proxy == true, supply = spec.supply == 'planet' and 'planet' or 'platform',
    items = items, duplicates = {},
    blocks = { { active = true, items = inline, token = token } },
  }
end

local function plan(filter)
  local parts = {}
  if #filter.items == 0 then return parts end
  local intake = filter.kind == 'depot' and filter.supply == 'platform'
    or filter.kind ~= 'depot' and filter.source ~= 'platforms'
  if intake then
    local places = sorted(filter.from)
    if #places == 0 then places = planets() end
    for _, place in ipairs(places) do
      local slots = {}
      for _, entry in ipairs(filter.items) do
        slots[#slots + 1] = { name = entry.name, quality = entry.quality, min = entry.min, import_from = place }
      end
      parts['req_' .. place] = { slots = slots }
    end
  end
  if filter.kind ~= 'transport' or next(filter.to) ~= nil then
    local slots = {}
    for _, entry in ipairs(filter.items) do slots[#slots + 1] = { name = entry.name, quality = entry.quality, min = 0 } end
    parts[HOLD] = { slots = slots }
  end
  return parts
end

local function section_of(sections, name)
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    if section.is_manual and section.group == name then return section, index end
  end
end

local function write(sections, platform_index, filter, role, part)
  local section = assert(sections.add_section(group_name(platform_index, filter, role)))
  for index, slot in ipairs(part.slots) do
    section.set_slot(index, {
      value = { type = 'item', name = slot.name, quality = slot.quality, comparator = '=' },
      min = slot.min,
      request_from = role == HOLD and 'all' or 'planet',
      import_from = slot.import_from,
    })
  end
  return section
end

local function roles_of(entry, id)
  local filter = assert(entry.filters[id], 'legacy seed: no assignment ' .. tostring(id))
  local roles = sorted(plan(filter))
  for index, role in ipairs(roles) do roles[index] = { role = role, filter = filter } end
  return roles
end

local function items_of(section, from)
  local slots = {}
  for position = from, section.filters_count do
    local slot = section.get_slot(position)
    if slot and slot.value then slots[#slots + 1] = slot end
  end
  return slots
end

local function put(section, from, slots)
  for position, slot in ipairs(slots) do
    section.set_slot(position + from - 1, { value = slot.value, min = slot.min, request_from = slot.request_from, import_from = slot.import_from })
  end
end

local function mark_named(platform)
  local entry = storage.v2[platform.index]
  local sections = platform.hub.get_logistic_sections()
  for id, filter in pairs(entry.filters) do
    for role in pairs(plan(filter)) do
      local section = section_of(sections, group_name(platform.index, filter, role))
      if section then
        local slots = { marker.filter(filter.kind, role, platform.index, id) }
        for _, slot in ipairs(items_of(section, 1)) do slots[#slots + 1] = slot end
        section.filters = slots
      end
    end
  end
end

local function wear(platform, steps)
  local entry = storage.v2[platform.index]
  local sections = platform.hub.get_logistic_sections()
  for _, step in ipairs(steps) do
    if step.op == 'full' then
      for _, id in ipairs(sorted(entry.filters)) do
        for _, each in ipairs(roles_of(entry, id)) do
          local name = group_name(platform.index, each.filter, each.role)
          local _, index = section_of(sections, name)
          assert(sections.remove_section(index), 'legacy seed: no section to remove: ' .. name)
          each.filter.broken = each.filter.broken or {}
          each.filter.broken[each.role] = true
        end
      end
      while sections.sections_count < HUB_SECTIONS do assert(sections.add_section()) end
    elseif step.op == 'stray' then
      local filter = assert(entry.filters[step.id], 'legacy seed: no assignment ' .. tostring(step.id))
      local target = step.hub or step.pad or platform.hub
      local section = assert(target.get_logistic_sections().add_section(group_name(platform.index, filter, step.role)),
        'legacy seed: the stray section was not added')
      local first = filter.items[1]
      if first and not section.get_slot(1) then
        section.filters = { {
          value = { type = 'item', name = first.name, quality = first.quality, comparator = '=' },
          min = 1, request_from = 'planet',
        } }
      end
    elseif step.op == 'forget' then
      entry.filters[step.id], entry.sections[step.id] = nil, nil
    elseif step.op == 'mark' then
      mark_named(platform)
    else
      for _, each in ipairs(roles_of(entry, step.id)) do
        local name = group_name(platform.index, each.filter, each.role)
        local chosen = step.op ~= 'join' and step.op ~= 'rename' or each.role == step.role
        if step.op == 'remove' then
          local _, index = section_of(sections, name)
          assert(sections.remove_section(index), 'legacy seed: no section to remove: ' .. name)
        elseif step.op == 'quiet' then
          if each.role == step.role then section_of(sections, name).active = false end
        elseif step.op == 'rename' then
          if chosen then
            assert(section_of(sections, name)).group = step.name
          end
        elseif step.op == 'copy' or step.op == 'join' then
          local target = step.hub or step.pad
          if chosen then
            assert(target.get_logistic_sections().add_section(name), 'legacy seed: the foreign section was not added')
          end
        end
      end
    end
  end
end

function seed.v2(platform, specs, damage)
  local serial = storage.v2_block_serial or 0
  local entry = { next_id = 1, filters = {}, sections = {}, applied_location = false }
  local taken = {}
  for position, spec in ipairs(specs) do
    local id = spec.id or position
    for _, item in ipairs(spec.items or {}) do
      local key = item[1] .. '|' .. (item[3] or NORMAL)
      assert(not taken[key], 'legacy seed: two assignments share ' .. key)
      taken[key] = true
    end
    entry.filters[id] = record(spec, id, serial + position)
    entry.next_id = math.max(entry.next_id, id + 1)
  end
  storage.v2 = storage.v2 or {}
  storage.v2[platform.index] = entry
  storage.v2_block_serial = serial + #specs
  if damage and damage.off then return entry end
  local sections = platform.hub.get_logistic_sections()
  for id, filter in pairs(entry.filters) do
    local refs = {}
    for role, part in pairs(plan(filter)) do refs[role] = write(sections, platform.index, filter, role, part) end
    entry.sections[id] = refs
  end
  if damage and damage.steps then wear(platform, damage.steps) end
  return entry
end

function seed.dress(platform, marks)
  local entry = assert(storage.v2 and storage.v2[platform.index], 'legacy seed: no registry of platform ' .. platform.index)
  entry.sections = entry.sections or {}
  local sections = platform.hub.get_logistic_sections()
  local dressed = 0
  for id, filter in pairs(entry.filters) do
    local refs = entry.sections[id] or {}
    entry.sections[id] = refs
    for role in pairs(plan(filter)) do
      local current = refs[role]
      if current and current.valid and current.group == '' then
        local slots, active = items_of(current, 2), current.active
        local made = assert(sections.add_section(group_name(platform.index, filter, role)),
          'legacy seed: the named section was not added')
        if marks then
          made.set_slot(1, marker.filter(filter.kind, role, platform.index, id))
        end
        put(made, marks and 2 or 1, slots)
        made.active = active
        sections.remove_section(current.index)
        refs[role] = made
        dressed = dressed + 1
      end
    end
  end
  return dressed
end

return seed
