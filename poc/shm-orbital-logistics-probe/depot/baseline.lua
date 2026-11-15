-- Vanilla-only baseline using the repository's process/protocol driver.
-- No FactorioTest, production controller, hand-made cargo pods or transfers.
local scenario = {
  name = "orbital-depot-feasibility",
  actions = {},
  capture = {before = 120, after = 3600},
  result_at = 3000
}
local cases = {}

local function request(entity, name, amount, source, import_from)
  local section = assert(entity.get_logistic_sections().add_section())
  section.set_slot(1, {
    value = {type = "item", name = name, quality = "normal", comparator = "="},
    min = amount, request_from = source, import_from = import_from
  })
  return section
end

local function platform(force, name)
  local value = assert(force.create_space_platform{
    name = name, planet = "nauvis", starter_pack = "space-platform-starter-pack"
  })
  value.apply_starter_pack()
  value.paused = true
  local hub = assert(value.hub)
  hub.request_missing_construction_materials = false
  hub.providing_to_other_platforms = false
  hub.destructible = false
  return hub
end

local function pad(force, index)
  local surface = assert(game.surfaces.nauvis)
  local position = {index * 48, 0}
  surface.request_to_generate_chunks(position, 1)
  surface.force_generate_chunk_requests()
  local tiles = {}
  for x = position[1] - 5, position[1] + 5 do
    for y = -5, 5 do tiles[#tiles + 1] = {name = "concrete", position = {x, y}} end
  end
  surface.set_tiles(tiles)
  for _, entity in pairs(surface.find_entities_filtered{area = {{position[1] - 8, -8}, {position[1] + 8, 8}}}) do
    if entity.force.name == "neutral" then entity.destroy() end
  end
  local value = assert(surface.create_entity{name = "cargo-landing-pad", position = position, force = force})
  value.destructible = false
  return value
end

function scenario.setup(player)
  player.gui.screen.add{type = "label", caption = "Vanilla depot feasibility — no mod GUI acceptance", ignored_by_interaction = true}.location = {16, 16}
  script.on_event(defines.events.on_cargo_pod_started_ascending, function(event)
    local pod = event.cargo_pod
    local origin = pod.cargo_pod_origin
    local destination = pod.cargo_pod_destination
    local station = destination.station
    if origin and station then
      local route = {
        source = origin.surface.platform and origin.surface.platform.name or origin.name,
        destination = station.surface.platform and station.surface.platform.name or station.name,
        tick = game.tick
      }
      log("DEPOT_OBSERVATION native cargo route " .. helpers.table_to_json(route))
      for _, case in ipairs(cases) do
        if origin == case.source then
          case.routes[#case.routes + 1] = station == case.target and "platform" or station == case.pad and "planet" or "other"
        elseif origin == case.target then case.reexports = case.reexports + 1 end
      end
    end
  end)
  local specs = {
    {name = "unfiltered platform before pad", expected_platform = 50, expected_pad = 0},
    {name = "unfiltered pad before platform", pad_first = true, expected_platform = 50, expected_pad = 0},
    {name = "platform-only guard", guard = "platforms", expected_platform = 0, expected_pad = 50},
    {name = "zero planet-only guard", guard = "planet", expected_platform = 50, expected_pad = 0},
    {name = "positive planet-only guard", guard = "planet", minimum = 100, expected_platform = 50, expected_pad = 0},
    {name = "one-item planet-only guard", guard = "planet", minimum = 1, expected_platform = 50, expected_pad = 0},
    {name = "both-channel guard", guard = "all", expected_platform = 0, expected_pad = 0},
    {name = "platform guard with own stock request", guard = "platforms", minimum = 100, expected_platform = 0, expected_pad = 50},
    {name = "mixed item directions on one hub", mixed = true, expected_platform = 0, expected_pad = 50}
  }
  for index, spec in ipairs(specs) do
    local force = game.create_force("depot-feasibility-" .. index)
    force.research_all_technologies()
    local source = platform(force, spec.name .. " source")
    local guard
    local target, landing
    if spec.pad_first then
      landing = pad(force, index)
      target = platform(force, spec.name .. " target")
    else
      target = platform(force, spec.name .. " target")
      landing = pad(force, index)
    end
    source.providing_to_other_platforms = true
    request(target, "iron-plate", 50, "platforms", "nauvis")
    -- A receiver must retain deliveries; otherwise it can re-export them to
    -- the planet and final inventories cannot establish the sender's route.
    request(target, "iron-plate", 0, "all")
    request(landing, "iron-plate", 50)
    if spec.guard then
      guard = request(source, "iron-plate", spec.minimum or 0, spec.guard, spec.guard ~= "all" and "nauvis" or nil)
    end
    if spec.mixed then
      request(source, "iron-plate", 0, "platforms", "nauvis")
      request(source, "copper-plate", 0, "planet", "nauvis")
      request(target, "copper-plate", 50, "platforms", "nauvis")
      request(target, "copper-plate", 0, "all")
      request(landing, "copper-plate", 50)
      source.insert{name = "copper-plate", count = 100}
    end
    local stock = (spec.guard or spec.mixed) and 100 or 50
    source.insert{name = "iron-plate", count = stock}
    cases[#cases + 1] = {spec = spec, source = source, target = target, pad = landing, stock = stock, guard = guard, routes = {}, reexports = 0}
  end
end

local function count(entity, item)
  local inventory = entity.get_inventory(entity.type == "cargo-landing-pad"
    and defines.inventory.cargo_landing_pad_main or defines.inventory.hub_main)
  return inventory.get_item_count(item)
end

local function incoming(entity, item)
  local point = entity.get_logistic_point(entity.type == "cargo-landing-pad"
    and defines.logistic_member_index.cargo_landing_pad_requester or defines.logistic_member_index.space_platform_hub_requester)
  local total = 0
  for _, entry in pairs(point and point.targeted_items_deliver or {}) do
    if entry.name == item then total = total + entry.count end
  end
  return total
end

function scenario.checks()
  local checks = {}
  for _, case in ipairs(cases) do
    local spec = case.spec
    local observed = {
      source = count(case.source, "iron-plate"), platform = count(case.target, "iron-plate"),
      pad = count(case.pad, "iron-plate"), platform_incoming = incoming(case.target, "iron-plate"),
      pad_incoming = incoming(case.pad, "iron-plate")
    }
    log("DEPOT_OBSERVATION " .. spec.name .. " " .. helpers.table_to_json(observed))
    log("DEPOT_OBSERVATION source route order " .. spec.name .. " " .. helpers.table_to_json(case.routes))
    log("DEPOT_OBSERVATION context " .. spec.name .. " " .. helpers.table_to_json{
      source_orbit = case.source.surface.platform.space_location and case.source.surface.platform.space_location.name or "none",
      pad_surface = case.pad.surface.name,
      pad_planet = case.pad.surface.planet and case.pad.surface.planet.name or "none"
    })
    if case.guard then
      local filter = case.guard.get_slot(1)
      log("DEPOT_OBSERVATION guard readback " .. spec.name .. " " .. helpers.table_to_json{
        active = case.guard.active, min = filter.min,
        request_from = filter.request_from or "planet (default)",
        import_from = filter.import_from and filter.import_from.name or "empty"
      })
    end
    checks[#checks + 1] = {name = spec.name .. ": platform received", expected = spec.expected_platform, actual = observed.platform}
    checks[#checks + 1] = {name = spec.name .. ": planet received", expected = spec.expected_pad, actual = observed.pad}
    checks[#checks + 1] = {name = spec.name .. ": no cargo left in flight", expected = 0, actual = observed.platform_incoming + observed.pad_incoming}
    checks[#checks + 1] = {name = spec.name .. ": item conservation", expected = case.stock, actual = observed.source + observed.platform + observed.pad}
    checks[#checks + 1] = {name = spec.name .. ": protected receiver did not re-export", expected = 0, actual = case.reexports}
    if not spec.guard and not spec.mixed then
      checks[#checks + 1] = {name = spec.name .. ": first source dispatch is to platform", expected = "platform", actual = case.routes[1] or "none"}
    end
    if spec.mixed then
      log("DEPOT_OBSERVATION mixed copper " .. helpers.table_to_json{
        source = count(case.source, "copper-plate"), platform = count(case.target, "copper-plate"), pad = count(case.pad, "copper-plate")
      })
      checks[#checks + 1] = {name = "mixed item directions: copper platform received", expected = 50, actual = count(case.target, "copper-plate")}
      checks[#checks + 1] = {name = "mixed item directions: copper planet blocked", expected = 0, actual = count(case.pad, "copper-plate")}
    end
  end
  return checks
end

return scenario
