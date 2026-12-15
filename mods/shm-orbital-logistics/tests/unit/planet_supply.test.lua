local stubs = require('stubs.factorio')
local module_name = 'prototypes.planet_supply'

local function load_supply()
  local previous = package.loaded[module_name]
  package.loaded[module_name] = nil
  local supply = require(module_name)
  package.loaded[module_name] = previous
  return supply
end

describe('planetary silo discovery', function()
  it('finds modded and disconnected silos and notices silent replacements, transfers and moves', function()
    stubs.install()
    defines.inventory.rocket_silo_rocket = 1
    defines.logistic_member_index = { rocket_silo_requester = 2 }
    prototypes = { get_entity_filtered = function(filter)
      assert_eq(filter, {{ filter = 'type', type = 'rocket-silo' }})
      return { ['rocket-silo'] = {}, ['other-silo'] = {} }
    end }
    local entities, network, surveys = {}, {requesters = {}}, 0
    local force = { name = 'crew', index = 1, logistic_networks = {nauvis = {network}} }
    game.forces = {force}
    force.get_entity_count = function(name)
      local count = 0
      for _, silo in ipairs(entities) do
        if silo.valid and silo.name == name and silo.force == force then count = count + 1 end
      end
      return count
    end
    local function planet(name)
      local surface = {}
      surface.find_entities_filtered = function(filter)
        surveys = surveys + 1
        local found = {}
        for _, silo in ipairs(entities) do
          if silo.surface == surface and silo.valid and silo.force == filter.force and silo.type == filter.type then
            found[#found + 1] = silo
            if #found == filter.limit then break end
          end
        end
        return found
      end
      game.surfaces[#game.surfaces + 1] = surface
      game.planets[name] = {surface = surface}
      return surface
    end
    game.planets = {}
    local home, away = planet('nauvis'), planet('gleba')
    local platform = { index = 1, force = force, can_leave_current_location = function() return false end }
    local function add(surface, name, count)
      local silo = { name = name, valid = true, unit_number = #entities + 1, type = 'rocket-silo',
        surface = surface, force = force, transitional_request_target = platform,
        get_inventory = function() return nil end,
        get_logistic_point = function() return { targeted_items_deliver = {{name = 'iron-plate', count = count}} } end }
      entities[#entities + 1] = silo
      return silo
    end
    local supply = load_supply()
    local function due(place)
      local counts = {}
      supply.add_loading(counts, platform, place, {})
      return counts['iron-plate|normal'] or 0
    end
    assert_eq(due('nauvis'), 0)
    local connected = add(home, 'rocket-silo', 7)
    network.requesters = {connected, connected}
    assert_eq({due('nauvis'), surveys}, {7, 0})

    local remote_silo = add(away, 'other-silo', 12)
    assert_eq(due('nauvis'), 7)
    assert_eq({due('gleba'), surveys}, {12, 2}, 'Only the initial incomplete network list needs a surface search')
    supply = load_supply()
    assert_eq({due('gleba'), surveys}, {12, 2}, 'The saved references still work after a cold load')

    remote_silo.valid = false
    local replacement = add(home, 'other-silo', 21)
    assert_eq(due('nauvis'), 28, 'The total stayed the same while one silo was replaced')
    replacement.surface = away
    assert_eq({due('nauvis'), due('gleba')}, {7, 21})
    replacement.force = {name = 'another force'}
    add(home, 'other-silo', 35)
    assert_eq({due('nauvis'), due('gleba')}, {42, 0}, 'The transferred silo is still valid but belongs to another force')
  end)
end)

prototypes = nil
stubs.remove()
