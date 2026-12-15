local item = require('prototypes.item')

local planet_supply = {}
local silo_prototypes

local function silo_count(force)
  silo_prototypes = silo_prototypes or prototypes.get_entity_filtered{{ filter = 'type', type = 'rocket-silo' }}
  local count = 0
  for name in pairs(silo_prototypes) do count = count + force.get_entity_count(name) end
  return count
end

local function find_silos(force, surface, count)
  local silos, seen = {}, {}
  for _, networks in pairs(force.logistic_networks) do
    for _, network in pairs(networks) do
      for _, entity in ipairs(network.requesters) do
        if entity.type == 'rocket-silo' and entity.force == force and not seen[entity.unit_number] then
          seen[entity.unit_number] = true
          silos[#silos + 1] = entity
          if #silos == count then return silos end
        end
      end
    end
  end
  silos = surface.find_entities_filtered{ type = 'rocket-silo', force = force, limit = count }
  for _, other in pairs(game.surfaces) do
    if #silos == count then break end
    if other ~= surface then
      for _, silo in ipairs(other.find_entities_filtered{ type = 'rocket-silo', force = force, limit = count - #silos }) do
        silos[#silos + 1] = silo
      end
    end
  end
  return silos
end

local function current(silos, force, expected)
  if not silos or #silos ~= expected then return false end
  for _, silo in ipairs(silos) do
    if not silo.valid or silo.force ~= force then return false end
  end
  return true
end

local function surface_silos(force, surface)
  local count = silo_count(force)
  if count == 0 then
    if storage.rocket_silos then storage.rocket_silos[force.index] = nil end
    return {}
  end
  local registry = storage.rocket_silos or {}
  local silos = registry[force.index]
  if not current(silos, force, count) then
    for index in pairs(registry) do
      if not game.forces[index] then registry[index] = nil end
    end
    silos = find_silos(force, surface, count)
    registry[force.index] = silos
    storage.rocket_silos = registry
  end
  local found = {}
  for _, silo in ipairs(silos) do
    if silo.surface == surface then found[#found + 1] = silo end
  end
  return found
end

local function orbit(cache, force, location)
  local name = force.name
  local places = cache[name]
  if not places then
    places = {}
    cache[name] = places
  end
  local supply = places[location]
  if supply == nil then
    local planet = game.planets[location]
    supply = false
    if planet then
      local surface = planet.surface
      supply = { silos = surface and surface_silos(force, surface) or {} }
    end
    places[location] = supply
  end
  return supply
end

local function loading(silos)
  local deliveries = {}
  for _, silo in ipairs(silos) do
    local target = silo.transitional_request_target
    if target then
      local index = target.index
      local counts = deliveries[index] or {}
      deliveries[index] = counts
      local inventory = silo.get_inventory(defines.inventory.rocket_silo_rocket)
      if inventory then item.count_into(counts, inventory.get_contents()) end
      local point = silo.get_logistic_point(defines.logistic_member_index.rocket_silo_requester)
      if point then item.count_into(counts, point.targeted_items_deliver) end
    end
  end
  return deliveries
end

function planet_supply.add_loading(counts, platform, location, cache)
  if not location or platform.can_leave_current_location() then return false end
  local supply = orbit(cache, platform.force, location)
  if not supply then return false end
  if not supply.deliveries then supply.deliveries = loading(supply.silos) end
  local pending = supply.deliveries[platform.index]
  if not pending or not next(pending) then return false end
  for key, amount in pairs(pending) do counts[key] = (counts[key] or 0) + amount end
  return true
end

function planet_supply.available(cache, force, location, entry, key)
  local supply = orbit(cache, force, location)
  if not supply then return nil end
  if not supply.networks then
    supply.networks, supply.counts = {}, {}
    for _, silo in ipairs(supply.silos) do
      if silo.use_transitional_requests then
        local point = silo.get_logistic_point(defines.logistic_member_index.rocket_silo_requester)
        local network = point and point.valid and point.logistic_network
        if network and network.valid then supply.networks[network.network_id] = network end
      end
    end
  end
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

return planet_supply
