local stubs = require('stubs.factorio')

stubs.install()

defines.controllers = { character = 1, remote = 7 }

local constants = require('src.gui.modal.shared.constants')
local item = require('prototypes.item')
local pipette = require('src.gui.modal.shared.pipette')
local previous_log = log

local function pair(...)
  return { ... }
end

local function player_with_cursor()
  local player = { index = 3, stock = {}, calls = {}, lines = {}, set_stack_calls = 0, clear_cursor_calls = 0 }
  local stack = { valid_for_read = false }
  stack.clear = function() stack.valid_for_read = false end
  stack.set_stack = function(value)
    player.set_stack_calls = player.set_stack_calls + 1
    stack.valid_for_read = true
    stack.name, stack.quality, stack.count = value.name, { name = value.quality or 'normal' }, value.count
    return true
  end
  player.clear_cursor = function()
    player.clear_cursor_calls = player.clear_cursor_calls + 1
    if not stack.valid_for_read then
      return false
    end
    local key = item.key(stack.name, stack.quality.name)
    player.stock[key] = (player.stock[key] or 0) + stack.count
    stack.valid_for_read = false
    return true
  end
  player.pipette = function(prototype, quality, allow_ghost)
    local key = item.key(prototype.name, quality)
    player.calls[#player.calls + 1] = { prototype, quality, allow_ghost }
    if player.controller_type ~= defines.controllers.remote and player.stock[key] then
      stack.name, stack.quality, stack.count = prototype.name, { name = quality }, player.stock[key]
      player.stock[key] = nil
      stack.valid_for_read = true
    else
      player.cursor_ghost = { name = prototype, quality = { name = quality } }
    end
    return true
  end
  player.cursor_stack = stack
  player.is_cursor_empty = function() return not stack.valid_for_read and player.cursor_ghost == nil end
  player.controller_type = defines.controllers.character
  game.get_player = function(index) return index == player.index and player or nil end
  game.tick = 20
  log = function(line) player.lines[#player.lines + 1] = line end
  pipette.release(player)
  return player
end

local function remote_player()
  local player = player_with_cursor()
  player.controller_type = defines.controllers.remote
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

  it('cancels retries after release even when the hand still holds the requested pair that the mod did not take', function()
    local player = player_with_cursor()
    prototypes = { item = { ['iron-plate'] = { name = 'iron-plate' } } }
    player.stock['iron-plate|rare'] = 4
    player.pipette(prototypes.item['iron-plate'], 'rare', true)
    player.calls = {}
    pipette.defer(player.index, 'iron-plate', 'rare')
    assert_eq(#player.calls, 0, 'a hand that already holds the pair is left alone')
    assert_false(pipette.release(player))
    assert_eq(player.cursor_stack.count, 4, 'the stack the mod did not take is not returned by release')
    player.cursor_stack.clear()
    game.tick = 21
    pipette.on_tick()
    assert_eq(#player.calls, 0, 'release cancelled the retry')
    assert_false(player.cursor_stack.valid_for_read)
  end)

  it('takes the own stack of the player in the character view through the game pipette and returns it on release', function()
    local player = player_with_cursor()
    player.stock['pump|rare'] = 7
    prototypes = { item = { ['pump'] = { name = 'pump' } } }
    pipette.defer(player.index, 'pump', 'rare')
    assert_eq(player.calls, { { prototypes.item['pump'], 'rare', true } })
    assert_eq(player.set_stack_calls, 0, 'no piece is written into the cursor')
    assert_eq(player.cursor_stack.name, 'pump')
    assert_eq(player.cursor_stack.quality.name, 'rare')
    assert_eq(player.cursor_stack.count, 7, 'the whole stack leaves the inventory')
    assert_eq(player.stock, {})
    assert_eq(pair(pipette.held_item(player)), { 'pump', 'rare' })
    assert_eq(player.lines, { 'OL-PIPETTE pipette pump|rare ok=true hand=stack pump|rare x7 tick=20' })
    assert_true(pipette.release(player))
    assert_eq(player.clear_cursor_calls, 1)
    assert_false(player.cursor_stack.valid_for_read)
    assert_eq(player.stock, { ['pump|rare'] = 7 })
  end)

  it('gives a ghost of the requested quality in the character view when the inventory has no such pair and takes nothing', function()
    local player = player_with_cursor()
    player.stock['iron-plate|normal'] = 30
    prototypes = { item = { ['iron-plate'] = { name = 'iron-plate' } } }
    pipette.defer(player.index, 'iron-plate', 'rare')
    assert_eq(player.calls, { { prototypes.item['iron-plate'], 'rare', true } })
    assert_eq(player.set_stack_calls, 0, 'no piece is written into the cursor')
    assert_false(player.cursor_stack.valid_for_read)
    assert_eq(pair(pipette.ghost_of(player)), { 'iron-plate', 'rare' }, 'the ghost carries the requested quality, not the stored one')
    assert_eq(pair(pipette.held_item(player)), { 'iron-plate', 'rare' }, 'the own ghost is inserted in the character view')
    assert_eq(player.stock, { ['iron-plate|normal'] = 30 }, 'the stack of another quality stays in the inventory')
    assert_eq(player.lines, { 'OL-PIPETTE pipette iron-plate|rare ok=true hand=ghost iron-plate|rare tick=20' })
    assert_true(pipette.release(player))
    assert_nil(player.cursor_ghost)
    assert_eq(player.clear_cursor_calls, 0)
    assert_eq(player.stock, { ['iron-plate|normal'] = 30 }, 'the removed ghost adds nothing to the inventory')
  end)

  it('takes the own stack again inside the retry window after the game emptied the hand', function()
    local player = player_with_cursor()
    player.stock['pump|rare'] = 7
    prototypes = { item = { ['pump'] = { name = 'pump' } } }
    pipette.defer(player.index, 'pump', 'rare')
    player.clear_cursor()
    assert_eq(player.stock, { ['pump|rare'] = 7 })
    game.tick = 21
    pipette.on_tick()
    assert_eq(#player.calls, 2, 'the retry asks the game again')
    assert_eq(player.set_stack_calls, 0, 'the retry writes no piece')
    assert_eq(player.cursor_stack.count, 7)
    assert_eq(player.stock, {})
    player.cursor_ghost = nil
    player.clear_cursor()
    for now = 32, 40 do
      game.tick = now
      pipette.on_tick()
    end
    assert_eq(#player.calls, 2, 'the retry window is closed after ten ticks')
    assert_eq(player.stock, { ['pump|rare'] = 7 })
  end)

  it('puts a ghost of the pair into the remote view through the game pipette and never a stack', function()
    local player = remote_player()
    player.stock['iron-plate|rare'] = 20
    prototypes = { item = { ['iron-plate'] = { name = 'iron-plate' } } }
    pipette.defer(player.index, 'iron-plate', 'rare')
    assert_eq(player.calls, { { prototypes.item['iron-plate'], 'rare', true } })
    assert_eq(player.set_stack_calls, 0, 'no piece is written into the cursor')
    assert_false(player.cursor_stack.valid_for_read)
    assert_eq(pair(pipette.held_item(player)), { 'iron-plate', 'rare' })
    assert_eq(player.stock, { ['iron-plate|rare'] = 20 }, 'the stack stays in the inventory of the character')
    game.tick = 21
    pipette.on_tick()
    assert_eq(#player.calls, 1, 'the retry must not lay the ghost over a hand that already holds it')
    player.cursor_ghost = nil
    game.tick = 22
    pipette.on_tick()
    assert_eq(#player.calls, 2, 'a hand emptied inside the retry window gets the ghost again')
    player.cursor_ghost = nil
    for now = 33, 40 do
      game.tick = now
      pipette.on_tick()
    end
    assert_eq(#player.calls, 2, 'the retry window is closed after ten ticks')
  end)

  it('lays no ghost over a foreign one and no ghost without the item prototype', function()
    local player = remote_player()
    prototypes = { item = { ['iron-plate'] = { name = 'iron-plate' } } }
    player.cursor_ghost = { name = { name = 'pump' }, quality = { name = 'normal' } }
    pipette.defer(player.index, 'iron-plate', 'rare')
    assert_eq(#player.calls, 0)
    assert_eq(player.cursor_ghost.name.name, 'pump')
    player.cursor_ghost = nil
    pipette.defer(player.index, 'removed-item', 'normal')
    assert_eq(#player.calls, 0)
    assert_eq(player.lines, {})
    assert_false(pipette.release(player))
  end)

  it('keeps a planet proxy in the remote view on the stack path', function()
    local player = remote_player()
    pipette.defer(player.index, constants.PIPETTE_ITEM .. 'nauvis')
    assert_eq(#player.calls, 0)
    assert_eq(player.set_stack_calls, 1, 'the hidden stub is the only stack the mod writes itself')
    assert_eq(player.cursor_stack.name, constants.PIPETTE_ITEM .. 'nauvis')
    assert_nil(pipette.held_item(player))
    assert_true(pipette.release(player))
    assert_false(player.cursor_stack.valid_for_read)
  end)

  it('clears on release only the ghost the mod put', function()
    local player = remote_player()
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

  it('returns on release the own stack the game made from the ghost on the switch to the character view', function()
    local player = remote_player()
    prototypes = { item = { ['iron-plate'] = { name = 'iron-plate' } } }
    pipette.defer(player.index, 'iron-plate', 'epic')
    assert_eq(player.cursor_ghost.quality.name, 'epic')
    player.controller_type = defines.controllers.character
    player.cursor_ghost = nil
    player.cursor_stack.set_stack({ name = 'iron-plate', quality = 'epic', count = 10 })
    assert_eq(pair(pipette.held_item(player)), { 'iron-plate', 'epic' })
    assert_true(pipette.release(player))
    assert_eq(player.clear_cursor_calls, 1, 'the stack goes back to the inventory')
    assert_false(player.cursor_stack.valid_for_read)
  end)

  it('takes any item ghost as the hand in the remote view and only the own one in the character view', function()
    local player = remote_player()
    prototypes = { item = { ['iron-plate'] = { name = 'iron-plate' } } }
    player.cursor_ghost = { name = { name = 'pump' }, quality = { name = 'normal' } }
    assert_eq(pair(pipette.held_item(player)), { 'pump', 'normal' }, 'the remote view has nothing but ghosts to hold')
    player.controller_type = defines.controllers.character
    assert_nil(pipette.held_item(player), 'a foreign ghost is not inserted in the character view')
    player.cursor_ghost = nil
    player.controller_type = defines.controllers.remote
    pipette.defer(player.index, 'iron-plate', 'epic')
    assert_eq(#player.calls, 1)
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

  it('owns the ghost written for the drag and takes it back once without asking the game', function()
    local player = player_with_cursor()
    assert_nil(pipette.held_item(player))
    assert_true(pipette.set_ghost(player, 'rocket-fuel', 'epic'))
    assert_eq(player.cursor_ghost.quality, 'epic')
    assert_eq(pair(pipette.held_item(player)), { 'rocket-fuel', 'epic' }, 'the drag ghost is inserted in the character view inside its window')
    assert_eq(#player.calls, 0, 'the drag never asks the game for a pipette')
    assert_true(pipette.take_back(player, 'rocket-fuel', 'epic', false))
    assert_nil(player.cursor_ghost)
    assert_nil(pipette.held_item(player), 'after the take-back the hand is nobody\'s')
    assert_false(pipette.take_back(player, 'rocket-fuel', 'epic', false), 'a second take-back has nothing of its own')
    assert_true(pipette.set_ghost(player, 'pump'))
    assert_eq(player.cursor_ghost.quality, 'normal', 'a pair without a quality is the normal one')
    assert_true(pipette.take_back(player, 'pump', nil, false))
    assert_nil(player.cursor_ghost)
  end)

  it('leaves a replacement stack alone and returns the one the game made from the ghost', function()
    local player = player_with_cursor()
    assert_true(pipette.set_ghost(player, 'pump', 'rare'))
    player.cursor_ghost = nil
    player.cursor_stack.set_stack({ name = 'pump', quality = 'rare', count = 5 })
    assert_false(pipette.take_back(player, 'pump', 'rare', false), 'a stack of the same view is not the ghost the mod wrote')
    assert_eq(player.clear_cursor_calls, 0)
    assert_true(player.cursor_stack.valid_for_read)
    assert_true(pipette.set_ghost(player, 'pump', 'rare'))
    player.cursor_ghost = nil
    player.cursor_stack.set_stack({ name = 'pump', quality = 'rare', count = 5 })
    assert_true(pipette.take_back(player, 'pump', 'rare', true))
    assert_eq(player.stock, { ['pump|rare'] = 5 }, 'the converted stack goes back to the inventory')
    assert_false(player.cursor_stack.valid_for_read)
    assert_false(pipette.take_back(player, 'pump', 'rare', true), 'nothing is owned any more')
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
