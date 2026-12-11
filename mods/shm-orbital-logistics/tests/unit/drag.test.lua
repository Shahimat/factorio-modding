local stubs = require('stubs.factorio')

stubs.install()

defines.controllers = { character = 1, remote = 7 }

local apply = require('src.gui.modal.shared.apply')
local drag = require('src.gui.modal.shared.drag')
local hover = require('src.gui.modal.shared.hover')
local pipette = require('src.gui.modal.shared.pipette')
local board_move = apply.board_move

local function pair(...)
  return { ... }
end

local function slot(row, name, quality)
  return {
    valid = true, name = 'quota__slot_' .. row, type = name and 'sprite-button' or 'choose-elem-button',
    tags = { card = 7, assignment = 3, block = 1, board_slot = true, board_row = row,
      board_filled = name ~= nil, board_item = name, board_quality = quality },
    toggled = false, tooltip = { 'original-tooltip' },
  }
end

local function fixture()
  drag.cancel(1)
  local player = { index = 1, set_stack_calls = 0, pipette_calls = 0, returned = {} }
  local stack = { valid_for_read = false }
  stack.set_stack = function(value)
    player.set_stack_calls = player.set_stack_calls + 1
    stack.valid_for_read = true
    stack.name, stack.quality, stack.count = value.name, { name = value.quality or 'normal' }, value.count
    return true
  end
  stack.clear = function() stack.valid_for_read = false end
  player.clear_cursor = function()
    if not stack.valid_for_read then
      return false
    end
    player.returned[#player.returned + 1] = stack.name .. '|' .. stack.quality.name .. ' x' .. stack.count
    stack.valid_for_read = false
    return true
  end
  player.pipette = function()
    player.pipette_calls = player.pipette_calls + 1
    return true
  end
  player.cursor_stack = stack
  player.is_cursor_empty = function() return not stack.valid_for_read and player.cursor_ghost == nil end
  player.controller_type = defines.controllers.character
  game.get_player = function(index) return index == 1 and player or nil end
  game.tick = 100
  local moves = {}
  apply.board_move = function(owner, ...)
    assert_true(owner == player)
    moves[#moves + 1] = { ... }
    return true
  end
  return player, slot(2, 'iron-plate', 'rare'), slot(5), moves
end

describe('deferred board drag', function()
  it('follows the cursor as a ghost of the pair, never a stack, and ends the whole gesture at 60 ticks even if the next hover is a valid drop target', function()
    local player, source, target, moves = fixture()
    drag.press(1, source)
    assert_true(source.toggled)
    assert_eq(player.cursor_ghost, { type = 'item', name = 'iron-plate', quality = 'rare' })
    assert_false(player.cursor_stack.valid_for_read)
    assert_eq(player.set_stack_calls, 0, 'the drag writes no piece into the hand')
    assert_eq(player.pipette_calls, 0, 'the drag moves no stack of the player into the hand')
    assert_eq(pair(pipette.held_item(player)), { 'iron-plate', 'rare' })
    game.tick = 159
    drag.on_tick()
    assert_true(source.toggled)
    assert_eq(player.cursor_ghost.name, 'iron-plate')
    game.tick = 160
    drag.on_tick()
    assert_nil(player.cursor_ghost)
    assert_false(player.cursor_stack.valid_for_read)
    assert_false(source.toggled)
    assert_eq(source.tooltip, { 'original-tooltip' })
    assert_nil(pipette.held_item(player), 'after the gesture the hand is nobody\'s')
    drag.hover(1, target)
    assert_eq(moves, {})
    assert_false(drag.swallows_click(1, target))
  end)

  it('rejects an expired hover before the tick handler even when no ghost was put in the hand', function()
    local player, source, target, moves = fixture()
    player.cursor_stack.set_stack({ name = 'copper-plate', count = 10 })
    drag.press(1, source)
    assert_nil(player.cursor_ghost, 'a hand with the player\'s own stack is not touched')
    game.tick = 160
    drag.hover(1, target)
    assert_eq(moves, {})
    assert_eq(source.tooltip, { 'original-tooltip' })
    assert_eq(player.cursor_stack.count, 10)
    assert_eq(player.cursor_stack.name, 'copper-plate')
  end)

  it('passes the pair from mouse-down on an inactive slot through the overlay and suppresses only the trailing click', function()
    local player, source, target, moves = fixture()
    local overlay = slot(2, 'iron-plate', 'rare')
    overlay.name, overlay.parent = 'quota__hit_2', { children = { source } }
    drag.press(1, overlay)
    assert_true(source.toggled)
    assert_false(overlay.toggled)
    assert_eq(player.cursor_ghost.name, 'iron-plate')
    source.tags.board_quality = 'epic'
    drag.hover(1, target)
    assert_eq(moves, { { 7, 3, 1, 2, 5, 'iron-plate', 'rare' } })
    assert_false(source.toggled)
    assert_eq(source.tooltip, '')
    assert_nil(player.cursor_ghost)
    assert_false(player.cursor_stack.valid_for_read)
    assert_eq(player.returned, {}, 'a ghost is removed, nothing is returned to the inventory')
    assert_true(drag.swallows_click(1, target))
    assert_false(drag.swallows_click(1, target))
    drag.hover(1, target)
    assert_eq(#moves, 1)
  end)

  it('arms the gesture without touching a hand that already holds something', function()
    local player, source, target, moves = fixture()
    player.cursor_ghost = { name = 'copper-plate', quality = 'normal' }
    drag.press(1, source)
    assert_eq(player.cursor_ghost.name, 'copper-plate', 'the foreign ghost stays as it was')
    drag.hover(1, target)
    assert_eq(moves, { { 7, 3, 1, 2, 5, 'iron-plate', 'rare' } })
    assert_eq(player.cursor_ghost.name, 'copper-plate')
    assert_eq(player.returned, {})
  end)

  it('leaves a refreshed tooltip and a replacement stack alone when cancelling', function()
    local player, source, target, moves = fixture()
    drag.press(1, source)
    player.cursor_ghost = nil
    player.cursor_stack.set_stack({ name = 'iron-plate', quality = 'rare', count = 8 })
    source.tooltip = { 'new-tooltip' }
    drag.cancel(1)
    assert_eq(source.tooltip, { 'new-tooltip' })
    assert_false(source.toggled)
    assert_eq(player.returned, {}, 'a stack of the same view is not the ghost the mod wrote')
    assert_eq(player.cursor_stack.count, 8)
    drag.hover(1, target)
    assert_eq(moves, {})
  end)

  it('stops owning the hand once the player emptied it', function()
    local player, source = fixture()
    drag.press(1, source)
    game.tick = 101
    player.cursor_ghost = nil
    drag.cursor_changed(player)
    player.cursor_stack.set_stack({ name = 'iron-plate', quality = 'rare', count = 1 })
    drag.cancel(1)
    assert_eq(player.returned, {})
    assert_true(player.cursor_stack.valid_for_read)
  end)

  it('keeps the same content owned across the event the game raises for an unchanged hand', function()
    local player, source, target, moves = fixture()
    drag.press(1, source)
    game.tick = 100
    drag.cursor_changed(player)
    game.tick = 104
    drag.cursor_changed(player)
    assert_eq(player.cursor_ghost.name, 'iron-plate')
    drag.hover(1, target)
    assert_eq(moves, { { 7, 3, 1, 2, 5, 'iron-plate', 'rare' } })
    assert_nil(player.cursor_ghost)
  end)

  it('returns the player\'s stack the game made from its ghost on the switch to the character view', function()
    local player, source = fixture()
    player.controller_type = defines.controllers.remote
    drag.press(1, source)
    assert_eq(player.cursor_ghost.name, 'iron-plate')
    player.controller_type = defines.controllers.character
    player.cursor_ghost = nil
    player.cursor_stack.set_stack({ name = 'iron-plate', quality = 'rare', count = 5 })
    drag.cancel(1)
    assert_eq(player.returned, { 'iron-plate|rare x5' }, 'the game raises no event for this switch, the view tells it')
    assert_false(player.cursor_stack.valid_for_read)
  end)

  it('returns the stack after the event of the switch and after a round trip of the view', function()
    local player, source = fixture()
    player.controller_type = defines.controllers.remote
    drag.press(1, source)
    game.tick = 101
    player.controller_type = defines.controllers.character
    player.cursor_ghost = nil
    player.cursor_stack.set_stack({ name = 'iron-plate', quality = 'rare', count = 5 })
    drag.cursor_changed(player)
    drag.cancel(1)
    assert_eq(player.returned, { 'iron-plate|rare x5' })
    drag.cancel(1)
    player.controller_type = defines.controllers.character
    drag.press(1, source)
    game.tick = 201
    player.controller_type = defines.controllers.remote
    drag.cursor_changed(player)
    player.controller_type = defines.controllers.character
    player.cursor_ghost = nil
    player.cursor_stack.set_stack({ name = 'iron-plate', quality = 'rare', count = 5 })
    drag.cancel(1)
    assert_eq(player.returned, { 'iron-plate|rare x5', 'iron-plate|rare x5' })
  end)
end)

describe('the last hovered element', function()
  it('clears only that player on close and tolerates a stale element whose valid property raises', function()
    local live = { valid = true }
    local stale = setmetatable({}, { __index = function() error('unavailable element') end })
    hover.enter(1, live)
    hover.enter(2, live)
    hover.clear(1)
    assert_nil(hover.last(1))
    assert_true(hover.last(2) == live)
    hover.enter(2, stale)
    assert_nil(hover.last(2))
  end)
end)

apply.board_move = board_move
stubs.remove()
