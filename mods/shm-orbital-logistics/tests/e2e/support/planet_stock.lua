local X, Y = 64, 256

return function(force)
  local planet = game.planets.nauvis
  local surface = planet.surface or planet.create_surface()
  surface.request_to_generate_chunks({ X, Y }, 2)
  surface.force_generate_chunk_requests()
  local area = { { X - 12, Y - 12 }, { X + 25, Y + 25 } }
  for _, entity in pairs(surface.find_entities_filtered{ area = area }) do
    assert(entity.force.name == 'neutral' or entity.force.name == 'enemy', 'Stock fixture overlaps a player entity')
    entity.destroy()
  end
  local tiles = {}
  for x = X - 12, X + 24 do
    for y = Y - 12, Y + 24 do tiles[#tiles + 1] = { name = 'foundation', position = { x, y } } end
  end
  surface.set_tiles(tiles)
  local function create(name, dx, dy)
    return assert(surface.create_entity{ name = name, force = force, position = { X + dx, Y + dy } }, name)
  end
  local power = create('electric-energy-interface', 12, 20)
  power.electric_interface_mode = defines.electric_interface_mode.primary_output
  power.power_usage, power.power_production = 0, 10000000
  create('substation', 8, 14)
  create('substation', 8, 0)
  local roboport = create('roboport', 7, 4)
  roboport.energy = 100000000
  local silo = create('rocket-silo', 0.5, 0.5)
  silo.use_transitional_requests = true
  return create('passive-provider-chest', 5.5, 0.5).get_inventory(defines.inventory.chest), silo, roboport
end
