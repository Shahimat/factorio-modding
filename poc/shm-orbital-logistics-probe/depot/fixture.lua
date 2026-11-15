-- Isolated scratch-world fixtures; never run against a player save.
local fixture = {}

function fixture.request(entity, item, amount, source, import_from)
  local section = assert(entity.get_logistic_sections().add_section())
  section.set_slot(1, {
    value = {type = "item", name = item, quality = "normal", comparator = "="},
    min = amount, request_from = source, import_from = import_from
  })
  return section
end

function fixture.platform(force, name)
  local platform = assert(force.create_space_platform{
    name = name, planet = "nauvis", starter_pack = "space-platform-starter-pack"
  })
  platform.apply_starter_pack()
  platform.hub.destructible = false
  platform.hub.request_missing_construction_materials = false
  platform.hub.providing_to_other_platforms = false
  return platform.hub
end

function fixture.inventory(entity)
  return assert(entity.get_inventory(entity.type == "cargo-landing-pad"
    and defines.inventory.cargo_landing_pad_main or defines.inventory.hub_main))
end

function fixture.count(entity, item)
  return fixture.inventory(entity).get_item_count(item or "iron-plate")
end

function fixture.incoming(entity, item)
  local point = entity.get_logistic_point(entity.type == "cargo-landing-pad"
    and defines.logistic_member_index.cargo_landing_pad_requester or defines.logistic_member_index.space_platform_hub_requester)
  local total = 0
  for _, entry in pairs(point and point.targeted_items_deliver or {}) do
    if entry.name == (item or "iron-plate") then total = total + entry.count end
  end
  return total
end

function fixture.planet_cell(force, index)
  local planet = assert(game.planets.nauvis)
  local surface = planet.surface or planet.create_surface()
  local origin = {x = 512 + index * 160, y = 512}
  surface.request_to_generate_chunks(origin, 2)
  surface.force_generate_chunk_requests()
  local tiles = {}
  for x = origin.x - 12, origin.x + 23 do
    for y = origin.y - 10, origin.y + 20 do tiles[#tiles + 1] = {name = "foundation", position = {x, y}} end
  end
  for _, entity in pairs(surface.find_entities_filtered{area = {{origin.x - 12, origin.y - 10}, {origin.x + 24, origin.y + 21}}}) do
    assert(entity.force.name == "neutral" or entity.force.name == "enemy",
      "Scratch test cell overlaps " .. entity.name .. " owned by " .. entity.force.name)
    entity.destroy()
  end
  surface.set_tiles(tiles)
  local function create(name, x, y)
    return assert(surface.create_entity{name = name, position = {origin.x + x, origin.y + y}, force = force})
  end
  local power = create("electric-energy-interface", 12, 14)
  power.electric_interface_mode = defines.electric_interface_mode.primary_output
  power.power_usage = 0
  create("substation", -8, 0)
  create("substation", 8, 0)
  create("substation", 8, 14)
  local roboport = create("roboport", 7, 4)
  roboport.get_inventory(defines.inventory.roboport_robot).insert{name = "logistic-robot", count = 50}
  local provider = create("infinity-chest", 5.5, 0.5)
  provider.override_logistic_mode = defines.logistic_mode.passive_provider
  provider.set_infinity_container_filter(1, {name = "iron-plate", count = 5000, mode = "at-least"})
  local silo = create("rocket-silo", 0.5, 0.5)
  silo.use_transitional_requests = true
  silo.rocket_parts = silo.prototype.rocket_parts_required
  local pad = create("cargo-landing-pad", 16, 0)
  for _, entity in ipairs({power, roboport, provider, silo, pad}) do entity.destructible = false end
  return {silo = silo, pad = pad, provider = provider}
end

function fixture.pad(force, index)
  local planet = assert(game.planets.nauvis)
  local surface = planet.surface or planet.create_surface()
  local position = {x = 512 + index * 64, y = -512}
  surface.request_to_generate_chunks(position, 1)
  surface.force_generate_chunk_requests()
  local tiles = {}
  for x = position.x - 5, position.x + 5 do
    for y = position.y - 5, position.y + 5 do tiles[#tiles + 1] = {name = "foundation", position = {x, y}} end
  end
  for _, entity in pairs(surface.find_entities_filtered{area = {{position.x - 7, position.y - 7}, {position.x + 7, position.y + 7}}}) do
    assert(entity.force.name == "neutral" or entity.force.name == "enemy",
      "Scratch test pad overlaps " .. entity.name .. " owned by " .. entity.force.name)
    entity.destroy()
  end
  surface.set_tiles(tiles)
  local pad = assert(surface.create_entity{name = "cargo-landing-pad", position = position, force = force})
  pad.destructible = false
  return pad
end

return fixture
