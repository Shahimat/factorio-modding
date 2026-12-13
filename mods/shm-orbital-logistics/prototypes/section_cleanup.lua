local filters = require('prototypes.filters')

local DONE = 'v2_sections_cleaned'
local HEAD = 'Orbital Logistics: section cleanup'

local section_cleanup = {}

section_cleanup.DONE = DONE

function section_cleanup.pending()
  return storage[DONE] ~= true
end

local function platforms()
  local list = {}
  for _, force in pairs(game.forces) do
    for _, platform in pairs(force.platforms) do
      if platform.valid and platform.hub and platform.hub.valid then
        list[#list + 1] = platform
      end
    end
  end
  return list
end

local function clean_hub(platform, count, odd)
  local hub, index = platform.hub, platform.index
  local sections = hub.get_logistic_sections()
  for position = sections.sections_count, 1, -1 do
    local section = sections.get_section(position)
    local group = section.group
    if section.is_manual and filters.is_service(group) then
      local parsed = filters.parse(group)
      if not parsed then
        odd[group] = true
      elseif parsed.platform_index == index then
        local kept, reason = filters.reclaim(hub, index, section, parsed)
        if kept then
          count.unlinked = count.unlinked + 1
        else
          sections.remove_section(position)
          count.removed = count.removed + 1
          if reason then
            log(HEAD .. ' failed: platform ' .. index .. ', assignment ' .. parsed.id .. ', section ' .. parsed.role
              .. ': removed, the assignment gets a new section: ' .. reason)
          end
        end
      end
    end
  end
end

local function clean_group(force, name, broken)
  local group = force.get_logistic_group(name)
  for _, member in ipairs(group and group.members or {}) do
    local owner = member.owner
    if owner and owner.valid and broken[owner.unit_number] then
      return false
    end
  end
  filters.dismiss_group(force, name)
  return true
end

local function left_alone(odd)
  local names = {}
  for name in pairs(odd) do
    names[#names + 1] = name
  end
  table.sort(names)
  for _, name in ipairs(names) do
    log(HEAD .. ': the name "' .. name .. '" carries the service prefix but does not parse: its sections and group are left alone')
  end
  return #names
end

function section_cleanup.run(origin)
  local count = { platforms = 0, unlinked = 0, removed = 0, groups = 0, left = 0, failed = 0 }
  local broken, odd = {}, {}
  for _, platform in ipairs(platforms()) do
    count.platforms = count.platforms + 1
    local ok, message = pcall(clean_hub, platform, count, odd)
    if not ok then
      count.failed = count.failed + 1
      broken[platform.hub.unit_number] = true
      log(HEAD .. ' failed: platform ' .. platform.index .. ': ' .. tostring(message))
    end
  end
  for _, force in pairs(game.forces) do
    for _, name in pairs(force.get_logistic_groups()) do
      if filters.is_service(name) then
        if not filters.parse(name) then
          odd[name] = true
        else
          local ok, dismissed = pcall(clean_group, force, name, broken)
          if ok then
            if dismissed then
              count.groups = count.groups + 1
            end
          else
            count.failed = count.failed + 1
            log(HEAD .. ' failed: force ' .. force.name .. ', group "' .. name .. '": ' .. tostring(dismissed))
          end
        end
      end
    end
  end
  count.left = left_alone(odd)
  storage[DONE] = count.failed == 0 or nil
  if count.unlinked + count.removed + count.groups + count.left + count.failed > 0 then
    log(HEAD .. ' ' .. (origin or 'on request') .. ': platforms=' .. count.platforms .. ', sections unlinked=' .. count.unlinked
      .. ', sections removed=' .. count.removed .. ', groups deleted=' .. count.groups .. ', names left=' .. count.left
      .. ', failed=' .. count.failed)
  end
  return count
end

function section_cleanup.first_tick()
  if not section_cleanup.pending() then
    return nil
  end
  return section_cleanup.run('at the first tick')
end

return section_cleanup
