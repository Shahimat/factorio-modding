local item = require('prototypes.item')

local planet_supply = {}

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
      supply = { silos = surface and surface.find_entities_filtered{ type = 'rocket-silo', force = force } or {} }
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
