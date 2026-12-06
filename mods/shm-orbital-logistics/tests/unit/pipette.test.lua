local stubs = require('stubs.factorio')

stubs.install()

local constants = require('src.gui.modal.shared.constants')
local pipette = require('src.gui.modal.shared.pipette')
local previous_log = log

local function player_with_cursor()
  local stack = { valid_for_read = false }
  stack.clear = function() stack.valid_for_read = false end
  stack.set_stack = function(value)
    stack.valid_for_read = true
    stack.name, stack.quality, stack.count = value.name, { name = value.quality or 'normal' }, value.count
    return true
  end
  local player = { index = 3, cursor_stack = stack, is_cursor_empty = function() return not stack.valid_for_read end }
  game.get_player = function(index) return index == player.index and player or nil end
  game.tick = 20
  log = function() end
  return player
end

describe('the planet pipette', function()
  it('reads the location of a proxy by its prefix and keeps the pooled ones per player', function()
    prototypes = {
      item = { [constants.PIPETTE_ITEM .. 'nauvis'] = {} },
      space_location = { nauvis = {}, muluna = {}, ['moon-b'] = {}, ['mod-planet'] = {} },
    }
    game.planets = { nauvis = {}, ['mod-planet'] = {} }
    assert_eq(pipette.proxy_for(1, 'nauvis'), constants.PIPETTE_ITEM .. 'nauvis')
    assert_eq(pipette.planet_of(constants.PIPETTE_ITEM .. 'nauvis', 1), 'nauvis')
    local moon = pipette.proxy_for(1, 'muluna')
    assert_eq(moon, constants.PIPETTE_MOON .. 1)
    assert_eq(pipette.planet_of(moon, 1), 'muluna')
    assert_nil(pipette.planet_of(moon, 2))
    assert_eq(pipette.proxy_for(1, 'moon-b'), constants.PIPETTE_MOON .. 2)
    assert_eq(pipette.proxy_for(1, 'muluna'), moon)
    local generic = pipette.proxy_for(1, 'mod-planet')
    assert_eq(generic, constants.PIPETTE_GENERIC .. 1)
    assert_eq(pipette.planet_of(generic, 1), 'mod-planet')
    assert_nil(pipette.planet_of(constants.PIPETTE_MOON .. 1, 2))
    assert_nil(pipette.proxy_for(1, 'moon-1'))
    assert_true(pipette.is_proxy(moon))
    assert_true(pipette.is_proxy(generic))
    assert_true(pipette.is_proxy(constants.PIPETTE_ITEM .. 'nauvis'))
    assert_false(pipette.is_proxy('iron-plate'))
  end)

  it('puts a proxy back into an empty hand after Q but never after release in the retry window', function()
    local player = player_with_cursor()
    local stack = player.cursor_stack
    local proxy = constants.PIPETTE_ITEM .. 'nauvis'
    pipette.defer(player.index, proxy)
    assert_true(stack.valid_for_read)
    assert_eq(stack.name, proxy)
    stack.clear()
    game.tick = 21
    pipette.on_tick()
    assert_eq(pipette.planet(player), 'nauvis')
    assert_true(pipette.release(player))
    for now = 22, 32 do
      game.tick = now
      pipette.on_tick()
      assert_false(stack.valid_for_read)
    end
  end)

  it('cancels retries even when the real item is still in the hand and is not cleared by release', function()
    local player = player_with_cursor()
    local stack = player.cursor_stack
    pipette.defer(player.index, 'iron-plate', 'rare')
    assert_false(pipette.release(player))
    assert_eq(stack.quality.name, 'rare')
    assert_true(stack.valid_for_read)
    stack.clear()
    game.tick = 21
    pipette.on_tick()
    assert_false(stack.valid_for_read)
  end)

  it('sweeps stray proxies from occupied inventories without enumerating any item prototypes', function()
    prototypes = {}
    local proxy, moon = constants.PIPETTE_ITEM .. 'nauvis', constants.PIPETTE_MOON .. 3
    local main = { ['iron-plate'] = 40, [proxy] = 2 }
    local trash = { [moon] = 1 }
    local function inventory(counts)
      return {
        get_contents = function()
          local contents = {}
          for name, count in pairs(counts) do
            contents[#contents + 1] = { name = name, count = count, quality = 'normal' }
          end
          return contents
        end,
        remove = function(value)
          assert_eq(counts[value.name], value.count)
          counts[value.name] = nil
          return value.count
        end,
      }
    end
    defines.inventory = { character_main = 1, character_trash = 2, character_guns = 3, character_armor = 4 }
    local inventories = { inventory(main), inventory(trash) }
    local player = { get_inventory = function(kind) return inventories[kind] end }
    assert_eq(pipette.sweep(player), 3)
    assert_eq(main, { ['iron-plate'] = 40 })
    assert_eq(trash, {})
    assert_eq(pipette.sweep(player), 0)
  end)
end)

log = previous_log
prototypes = nil
stubs.remove()
