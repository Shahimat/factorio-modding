local stubs = require('stubs.factorio')

stubs.install()
defines.controllers = { character = 1, remote = 7 }

local constants = require('src.gui.modal.shared.constants')
local pipette = require('src.gui.modal.shared.pipette')
local previous_log = log

local function pair(...)
  return { ... }
end

local function player_with_cursor()
  local player = { index = 3 }
  local stack = { valid_for_read = false }
  stack.clear = function() stack.valid_for_read = false end
  stack.set_stack = function(value)
    stack.valid_for_read = true
    stack.name, stack.quality, stack.count = value.name, { name = value.quality or 'normal' }, value.count
    return true
  end
  player.cursor_stack = stack
  player.is_cursor_empty = function() return not stack.valid_for_read and player.cursor_ghost == nil end
  game.get_player = function(index) return index == player.index and player or nil end
  game.tick = 20
  log = function() end
  return player
end

local function remote_player()
  local player = player_with_cursor()
  player.controller_type = defines.controllers.remote
  return player
end

local function with_pipette(player)
  local calls = {}
  player.pipette = function(prototype, quality, allow_ghost)
    calls[#calls + 1] = { prototype, quality, allow_ghost }
    player.cursor_ghost = { name = prototype, quality = { name = quality } }
    return true
  end
  return calls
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

  it('keeps laying one real piece in the character view and never calls the smart pipette', function()
    local player = player_with_cursor()
    player.controller_type = defines.controllers.character
    local called = false
    player.pipette = function() called = true return true end
    pipette.defer(player.index, 'pump', 'rare')
    assert_false(called)
    assert_eq(player.cursor_stack.count, 1)
    assert_eq(pair(pipette.held_item(player)), { 'pump', 'rare' })
    assert_nil(player.cursor_ghost)
    assert_false(pipette.release(player))
  end)

  it('puts a ghost of the pair into the remote view through the smart pipette and never a stack', function()
    local player = remote_player()
    local calls = with_pipette(player)
    prototypes = { item = { ['iron-plate'] = { name = 'iron-plate' } } }
    pipette.defer(player.index, 'iron-plate', 'rare')
    assert_eq(calls, { { prototypes.item['iron-plate'], 'rare', true } })
    assert_false(player.cursor_stack.valid_for_read)
    assert_eq(pair(pipette.held_item(player)), { 'iron-plate', 'rare' })
    game.tick = 21
    pipette.on_tick()
    assert_eq(#calls, 1, 'the retry must not lay the ghost over a hand that already holds it')
    player.cursor_ghost = nil
    game.tick = 22
    pipette.on_tick()
    assert_eq(#calls, 2, 'a hand emptied inside the retry window gets the ghost again')
    player.cursor_ghost = nil
    for now = 33, 40 do
      game.tick = now
      pipette.on_tick()
    end
    assert_eq(#calls, 2, 'the retry window is closed after ten ticks')
  end)

  it('lays no ghost over a foreign one and no ghost without the item prototype', function()
    local player = remote_player()
    local calls = with_pipette(player)
    prototypes = { item = { ['iron-plate'] = { name = 'iron-plate' } } }
    player.cursor_ghost = { name = { name = 'pump' }, quality = { name = 'normal' } }
    pipette.defer(player.index, 'iron-plate', 'rare')
    assert_eq(#calls, 0)
    assert_eq(player.cursor_ghost.name.name, 'pump')
    player.cursor_ghost = nil
    pipette.defer(player.index, 'removed-item', 'normal')
    assert_eq(#calls, 0)
    assert_false(pipette.release(player))
  end)

  it('keeps a planet proxy in the remote view on the stack path', function()
    local player = remote_player()
    local called = false
    player.pipette = function() called = true return true end
    pipette.defer(player.index, constants.PIPETTE_ITEM .. 'nauvis')
    assert_false(called)
    assert_eq(player.cursor_stack.name, constants.PIPETTE_ITEM .. 'nauvis')
    assert_nil(pipette.held_item(player))
    assert_true(pipette.release(player))
    assert_false(player.cursor_stack.valid_for_read)
  end)

  it('clears on release only the ghost the mod put', function()
    local player = remote_player()
    with_pipette(player)
    prototypes = { item = { ['iron-plate'] = { name = 'iron-plate' } } }
    player.cursor_ghost = { name = { name = 'pump' }, quality = { name = 'normal' } }
    assert_false(pipette.release(player))
    assert_eq(player.cursor_ghost.name.name, 'pump', 'a foreign ghost is left alone')
    player.cursor_ghost = nil
    pipette.defer(player.index, 'iron-plate', 'epic')
    assert_true(pipette.release(player))
    assert_nil(player.cursor_ghost)
    pipette.defer(player.index, 'iron-plate', 'epic')
    player.cursor_ghost = { name = { name = 'pump' }, quality = { name = 'normal' } }
    game.tick = 31
    pipette.on_tick()
    assert_false(pipette.release(player))
    assert_eq(player.cursor_ghost.name.name, 'pump', 'the ghost that replaced the pair is left alone')
  end)

  it('takes any item ghost as the hand in the remote view and only the own one in the character view', function()
    local player = remote_player()
    local calls = with_pipette(player)
    prototypes = { item = { ['iron-plate'] = { name = 'iron-plate' } } }
    player.cursor_ghost = { name = { name = 'pump' }, quality = { name = 'normal' } }
    assert_eq(pair(pipette.held_item(player)), { 'pump', 'normal' }, 'the remote view has nothing but ghosts to hold')
    player.controller_type = defines.controllers.character
    assert_nil(pipette.held_item(player), 'a foreign ghost is not inserted in the character view')
    player.cursor_ghost = nil
    player.controller_type = defines.controllers.remote
    pipette.defer(player.index, 'iron-plate', 'epic')
    assert_eq(#calls, 1)
    player.controller_type = defines.controllers.character
    assert_eq(pair(pipette.held_item(player)), { 'iron-plate', 'epic' }, 'the own ghost survives the switch to the character view')
    assert_true(pipette.release(player))
    assert_nil(player.cursor_ghost)
  end)

  it('reads the held pair from the stack or the item ghost and ignores planet proxies', function()
    local player = remote_player()
    assert_nil(pipette.held_item(player))
    player.cursor_ghost = { name = { name = 'rocket-fuel' }, quality = { name = 'epic' } }
    assert_eq(pair(pipette.held_item(player)), { 'rocket-fuel', 'epic' })
    player.cursor_ghost = { name = { name = 'rocket-fuel' } }
    assert_eq(pair(pipette.held_item(player)), { 'rocket-fuel', 'normal' })
    player.cursor_ghost = nil
    player.cursor_stack.set_stack({ name = 'pump', quality = 'rare', count = 1 })
    assert_eq(pair(pipette.held_item(player)), { 'pump', 'rare' })
    player.cursor_stack.set_stack({ name = constants.PIPETTE_ITEM .. 'nauvis', count = 1 })
    assert_nil(pipette.held_item(player))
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
