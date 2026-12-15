local SERVICE_MARK = '⚙ Orbital Logistics'
local item = require('prototypes.item')
local board = require('prototypes.board')
local holders = require('prototypes.group_holders')

local vanilla_groups = {}

vanilla_groups.busy = false
vanilla_groups.DEFAULT_NAME = 'Group'

function vanilla_groups.items(filters)
  local items = {}
  for slot, filter in pairs(filters or {}) do
    local value = filter.value
    if value and value.name and (value.type == nil or value.type == 'item') then
      items[#items + 1] = { name = value.name, quality = item.quality_of(value), min = math.max(0, math.floor(filter.min or 0)), pos = slot }
    end
  end
  table.sort(items, function(a, b) return a.pos < b.pos end)
  return items
end

function vanilla_groups.unique_name(taken, base)
  local name = type(base) == 'string' and base or ''
  if name == '' then
    name = vanilla_groups.DEFAULT_NAME
  end
  if not taken[name] then
    return name
  end
  local serial = 2
  while taken[name .. ' ' .. serial] do
    serial = serial + 1
  end
  return name .. ' ' .. serial
end

function vanilla_groups.taken(force)
  local taken = {}
  for _, name in pairs(force.get_logistic_groups()) do
    taken[name] = true
  end
  return taken
end

function vanilla_groups.names(force)
  local names = {}
  for _, name in pairs(force.get_logistic_groups()) do
    names[#names + 1] = name
  end
  table.sort(names)
  return names
end

function vanilla_groups.player_name(name)
  return type(name) == 'string' and name ~= '' and string.sub(name, 1, #SERVICE_MARK) ~= SERVICE_MARK
end

function vanilla_groups.player_names(force)
  local names = {}
  for _, name in ipairs(vanilla_groups.names(force)) do
    if vanilla_groups.player_name(name) then
      names[#names + 1] = name
    end
  end
  return names
end

function vanilla_groups.read(force, name)
  local group = force.get_logistic_group(name)
  if not group then
    return nil
  end
  return vanilla_groups.items(group.filters)
end

local function while_busy(operation, ...)
  local previous = vanilla_groups.busy
  vanilla_groups.busy = true
  local ok, result, reason = pcall(operation, ...)
  vanilla_groups.busy = previous
  if not ok then
    error(result, 0)
  end
  return result, reason
end

local function delete_group(force, name)
  local _, reason = pcall(force.delete_logistic_group, name)
  if force.get_logistic_group(name) then
    return false, reason
  end
  return true
end

function vanilla_groups.delete(force, name)
  if not force.get_logistic_group(name) then
    return false
  end
  return while_busy(delete_group, force, name)
end

local function same_fields(a, b)
  if a == b then return true end
  if type(a) ~= 'table' or type(b) ~= 'table' then return false end
  for key, value in pairs(a) do
    if not same_fields(value, b[key]) then return false end
  end
  for key in pairs(b) do
    if a[key] == nil then return false end
  end
  return true
end

local function write_slots(hub, name, slots, items)
  local force = hub.force
  local group = force.get_logistic_group(name)
  local previous = group and group.filters
  local sections = hub.get_logistic_sections()
  local member
  local ok, written = pcall(function()
    if not group then force.create_logistic_group(name) end
    member = sections.add_section(name)
    if not member or member.group ~= name then
      return false
    end
    member.active = false
    member.filters = slots
    local updated = force.get_logistic_group(name)
    if not updated then return false end
    if items then
      if not board.same(items, vanilla_groups.items(updated.filters)) then return false end
    elseif not same_fields(slots, updated.filters) then
      return false
    end
    return sections.remove_section(member.index) ~= false and force.get_logistic_group(name) ~= nil
  end)
  if ok and written then return true end
  local restored, reason = true, nil
  if member and member.valid ~= false then
    if previous and member.group == name and not same_fields(member.filters, previous) then
      restored, reason = pcall(function()
        member.filters = previous
        assert(same_fields(member.filters, previous), 'Could not restore filters of ' .. name)
      end)
    end
    assert(sections.remove_section(member.index) ~= false, 'Could not remove temporary section of ' .. name)
  end
  if not group and force.get_logistic_group(name) then
    assert(delete_group(force, name))
  end
  if not restored then
    error(tostring(written) .. '; restoring ' .. name .. ': ' .. tostring(reason), 0)
  end
  if not ok then
    return false, written
  end
  return false
end

function vanilla_groups.write(hub, name, items)
  local current = vanilla_groups.read(hub.force, name)
  if current and board.same(current, items) then
    return true
  end
  local slots = {}
  for _, entry in ipairs(board.sorted(items)) do
    if (entry.min or 0) > item.MAX_LOGISTIC_MIN then return false end
    slots[entry.pos] = {
      value = { type = 'item', name = entry.name, quality = item.quality_of(entry), comparator = '=' },
      min = entry.min or 0,
    }
  end
  return while_busy(write_slots, hub, name, slots, items)
end

function vanilla_groups.create(platform, base, items)
  local force = platform.hub.force
  local name = vanilla_groups.unique_name(vanilla_groups.taken(force), base)
  if not vanilla_groups.write(platform.hub, name, items) then
    return nil
  end
  return name
end

local function rename(platform, old, new)
  local force = platform.hub.force
  if old == new then
    return true
  end
  local group = force.get_logistic_group(old)
  if not group or force.get_logistic_group(new) then
    return false
  end
  local members = {}
  for _, member in pairs(group.members) do
    members[#members + 1] = member
  end
  local host = platform.hub
  for _, member in ipairs(members) do
    local owner = member.valid and member.owner
    if owner and owner.valid and owner.name ~= holders.NAME then
      host = owner
      break
    end
  end
  local copied, reason = write_slots(host, new, group.filters)
  if not copied then
    return false, reason
  end
  local ok, renamed, failure = pcall(function()
    for _, member in ipairs(members) do
      if member.valid then
        member.group = new
        if member.group ~= new then
          return false
        end
      end
    end
    return delete_group(force, old)
  end)
  if ok and renamed then
    return true
  end
  for _, member in ipairs(members) do
    if member.valid and member.group == new then
      member.group = old
      assert(member.group == old, 'Could not restore group ' .. old)
    end
  end
  assert(delete_group(force, new))
  return false, failure or renamed
end

function vanilla_groups.rename(platform, old, new)
  return while_busy(rename, platform, old, new)
end

return vanilla_groups
