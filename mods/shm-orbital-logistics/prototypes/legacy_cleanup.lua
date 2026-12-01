local legacy_cleanup = {}

legacy_cleanup.OWN_PREFIX = '⚙ Orbital Logistics — auto #'
legacy_cleanup.DEPOT_PREFIX = '⚙ Orbital Logistics — depot #'

local STORAGE_KEYS = {
  'platforms', 'depot_hubs', 'depot_pending', 'depot_cursor', 'orbit', 'cache',
  'lines', 'panel_collapsed', 'panel_block_collapsed', 'gui',
}

function legacy_cleanup.pending()
  for _, key in ipairs(STORAGE_KEYS) do
    if storage[key] ~= nil then
      return true
    end
  end
  return false
end

function legacy_cleanup.is_service(group)
  if type(group) ~= 'string' then
    return false
  end
  return string.sub(group, 1, #legacy_cleanup.OWN_PREFIX) == legacy_cleanup.OWN_PREFIX
    or string.sub(group, 1, #legacy_cleanup.DEPOT_PREFIX) == legacy_cleanup.DEPOT_PREFIX
end

local function release_sections(hub, state)
  local sections = hub.get_logistic_sections()
  for group in pairs(state.released or {}) do
    local flags = state.owned_off and state.owned_off[group]
    local members = 0
    for index = 1, sections.sections_count do
      local section = sections.get_section(index)
      if section.is_manual and section.group == group then
        members = members + 1
        if not section.active and not (flags and flags[members] == false) then
          section.active = true
        end
      end
    end
  end
end

local function settle_pending()
  for _, pending in ipairs(storage.depot_pending or {}) do
    local pod, source = pending.pod, pending.source
    if pod.valid and source.valid and pod.cargo_pod_state == 'awaiting_launch' then
      local cargo = pod.get_inventory(defines.inventory.cargo_unit)
      source.get_inventory(defines.inventory.hub_main).transfer_from_inventory(cargo)
      if cargo.is_empty() then
        pod.destroy()
      end
    end
  end
end

local function remove_service_sections(hub)
  local sections = hub.get_logistic_sections()
  for index = sections.sections_count, 1, -1 do
    local section = sections.get_section(index)
    if section.is_manual and legacy_cleanup.is_service(section.group) then
      sections.remove_section(index)
    end
  end
end

function legacy_cleanup.run()
  if not legacy_cleanup.pending() then
    return false
  end
  local platforms = {}
  for _, force in pairs(game.forces) do
    for _, platform in pairs(force.platforms) do
      platforms[platform.index] = platform
    end
  end
  settle_pending()
  for index, state in pairs(storage.platforms or {}) do
    local platform = platforms[index]
    if platform and platform.valid and platform.hub and platform.hub.valid then
      release_sections(platform.hub, state)
    end
  end
  for _, state in pairs(storage.depot_hubs or {}) do
    for _, entry in ipairs(state.entries or {}) do
      if entry.section and entry.section.valid then
        entry.section.active = true
      end
    end
  end
  for _, platform in pairs(platforms) do
    if platform.valid and platform.hub and platform.hub.valid then
      remove_service_sections(platform.hub)
    end
  end
  for _, force in pairs(game.forces) do
    for _, name in pairs(force.get_logistic_groups()) do
      local group = force.get_logistic_group(name)
      if group and legacy_cleanup.is_service(name) and #group.members == 0 then
        force.delete_logistic_group(name)
      end
    end
  end
  for _, key in ipairs(STORAGE_KEYS) do
    storage[key] = nil
  end
  return true
end

return legacy_cleanup
