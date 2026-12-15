local ROOT = 'shm_ol_modal1'
local GROUP = 'shm_ol_group_1'
local stubs = require('stubs.factorio')
local fake = require('gui-engine.tests.unit.support.fake_adapter')
local gui = require('gui-engine.init')
local model = require('src.gui.model')
local apply = require('src.gui.modal.shared.apply')
local filters = require('prototypes.filters')
local reorder = require('src.gui.modal.shared.reorder')

local function saved_windows(with_group, install_grip)
  stubs.install()
  script.mod_name = 'shm-orbital-logistics'
  defines.gui_type = {none = 'none', custom = 'custom', entity = 'entity', controller = 'controller'}
  local adapter, host = fake.new(1)
  local create = adapter.create
  adapter.create = function(parent, options)
    local element, style = create(parent, options)
    element.visible = true
    return element, style
  end
  local runtime_adapter
  local library = setmetatable({new = function(state, data, renderer)
    runtime_adapter = renderer
    return gui.new(state, data, renderer or adapter)
  end}, {__index = gui})
  local env = setmetatable({require = function(name)
    if name == 'gui-engine.render' then return adapter end
    if name == 'gui-engine.init' then return library end
    if name == 'src.gui.modal.shared.reorder_view' and install_grip then return {install_grip = install_grip} end
    return require(name)
  end}, {__index = _G})
  local api = assert(loadfile(assert(package.searchpath('src.gui.engine', package.path)), 't', env))()
  storage = {gui_engine = gui.create_state(), model = model.create()}
  local windows = gui.new(storage.gui_engine, storage.model, adapter)
  windows:mount(host, 'Modal', {key = ROOT})
  if with_group then windows:mount(host, 'Group', {key = GROUP}) end
  local player = {index = 1, opened_gui_type = defines.gui_type.none}
  game.players, game.connected_players = {player}, {}
  game.get_player = function(index) return game.players[index] end
  game.is_multiplayer = function() return false end
  local runtime = game
  game = nil
  api.on_load()
  game = runtime
  assert_nil(storage.model.focus_requests, 'on_load must only attach the saved GUI')
  return {api = api, windows = windows, player = player, host = host, renderer = runtime_adapter, destroy = adapter.destroy, tick = function(tick)
    game.tick = tick
    api.on_tick()
  end}
end

local function held_window(s)
  local id = s.windows:find_window(ROOT)
  local frame = s.windows:window_element(ROOT)
  local preview = {valid = true, visible = true, clears = 0, type = 'frame', name = 'shm_ol_reorder_preview'}
  function preview.get_mod() return script.mod_name end
  function preview.clear() preview.clears = preview.clears + 1 end
  local receiver = {valid = true}
  function receiver.destroy() receiver.valid = false end
  local session = {frame = frame, preview = preview, origin = {x = 25, y = 12}, root_record = storage.gui_engine.instances[id]}
  frame.visible, frame.location = false, {x = 49, y = 71}
  storage.row_drags = {[1] = {native = true, frame = frame, hit = {valid = false}, session = session, receiver = receiver}}
  return frame, preview, receiver
end

describe('overview keyboard focus after loading or repairing native windows', function()
  it('installs raw input strips only when the canonical native grip is created', function()
    local installations = {}
    local s = saved_windows(false, function(element, options)
      installations[#installations + 1] = element
      assert_true(options.tags.reorder_grip)
    end)
    local options = {type = 'frame', tags = {reorder_grip = true}}
    local grip = s.renderer.create(s.host, options)
    s.renderer.create(s.host, {type = 'flow', tags = {reorder_offset = 2}})
    s.renderer.patch(grip, {}, options, {}, {}, 'frame')
    s.tick(1)
    s.tick(60)
    assert_eq(#installations, 1)
    assert_true(installations[1] == grip)
  end)

  it('restores a hidden, logically open native root and disposes its glass on the first writable SP tick', function()
    local s = saved_windows(false)
    local frame, preview, receiver = held_window(s)
    local runtime = game
    game = nil
    s.api.on_load()
    game = runtime
    assert_true(receiver.valid and preview.visible and not frame.visible)
    s.tick(1)
    assert_true(frame.visible and s.player.opened == frame)
    assert_eq(frame.location,{x = 25,y = 12})
    assert_false(preview.visible or receiver.valid)
    assert_eq(preview.clears,1)
    assert_nil(storage.row_drags)
  end)

  it('does not resurrect the hidden overview on a genuine close, but preserves an entity opened in its place', function()
    for _, open_hub in ipairs({false,true}) do
      local s = saved_windows(false)
      s.tick(1)
      local frame, preview, receiver = held_window(s)
      assert_true(s.player.opened == frame)
      s.player.opened = nil
      s.api.gui_closed(s.player,frame)
      assert_false(frame.visible or receiver.valid or preview.visible)
      local hub
      if open_hub then
        hub = {valid = true, type = 'space-platform-hub'}
        s.player.opened, s.player.opened_gui_type = hub, defines.gui_type.entity
      end
      s.tick(2)
      assert_eq(frame.visible,open_hub)
      assert_eq(s.api.modal_open(1),open_hub)
      assert_true(s.player.opened == hub)
    end
  end)

  it('clears a saved grip on SP load or owner disconnect without cancelling another player’s hold on a late join', function()
    local solo = saved_windows()
    storage.row_drags = {[1] = {}}
    solo.tick(1)
    assert_nil(storage.row_drags)
    local peer = saved_windows()
    storage.row_drags = {[1] = {}, [2] = {}}
    game.is_multiplayer = function() return true end
    peer.tick(1)
    peer.api.on_player_joined_game({player_index = 2})
    assert_eq(storage.row_drags, {[1] = {}})
    peer.api.on_player_left_game({player_index = 1})
    assert_nil(storage.row_drags)
  end)

  it('adopts an unbound SP overview on the first writable tick without polling for focus afterwards', function()
    local s = saved_windows()
    s.tick(1)
    assert_true(s.player.opened == s.windows:window_element(ROOT))
    s.player.opened = nil
    s.tick(2)
    s.tick(60)
    assert_nil(s.player.opened)
  end)

  it('adopts a saved open popup but leaves a saved closed popup hidden', function()
    local open = saved_windows(true)
    open.tick(1)
    assert_true(open.player.opened == open.windows:window_element(GROUP))
    local closed = saved_windows(true)
    closed.windows:close_window(GROUP)
    closed.tick(1)
    assert_false(closed.windows:window_element(GROUP).visible)
    assert_true(closed.player.opened == closed.windows:window_element(ROOT))
  end)

  it('respects a native owner, a saved close request, and the multiplayer join boundary', function()
    for _, kind in ipairs({'entity', 'custom', 'controller'}) do
      local s = saved_windows(true)
      local foreign
      if kind ~= 'controller' then foreign = {valid = true} end
      s.player.opened, s.player.opened_gui_type = foreign, kind
      s.tick(1)
      assert_true(s.player.opened == foreign)
    end
    local closing = saved_windows()
    storage.model.focus_requests = {[1] = closing.windows:window_element(ROOT)}
    closing.tick(1)
    closing.tick(2)
    assert_false(closing.api.modal_open(1))
    assert_nil(closing.player.opened)
    local peer = saved_windows()
    game.is_multiplayer = function() return true end
    peer.tick(1)
    assert_nil(peer.player.opened)
    peer.api.on_player_joined_game({player_index = 1})
    peer.tick(2)
    assert_true(peer.player.opened == peer.windows:window_element(ROOT))
  end)

  it('recovers a main frame rebuilt between regular refresh ticks without a GUI close event', function()
    local s = saved_windows()
    local old = s.windows:window_element(ROOT)
    s.player.opened = old
    s.tick(1)
    s.destroy(old)
    s.player.opened = nil
    s.api.refresh()
    local replacement = s.windows:window_element(ROOT)
    assert_true(not old.valid and replacement.valid and replacement ~= old)
    s.tick(2)
    assert_true(s.player.opened == replacement)
  end)

  it('never assigns a destroyed popup while focus is pending and gives its rebuilt frame the key', function()
    local s = saved_windows(true)
    local root, old = s.windows:window_element(ROOT), s.windows:window_element(GROUP)
    s.player.opened = root
    storage.model.focus_requests = {[1] = true}
    s.destroy(old)
    s.tick(1)
    assert_true(s.player.opened == root, 'The invalid popup must not become the native GUI')
    s.tick(60)
    local replacement = s.windows:window_element(GROUP)
    assert_true(replacement.valid and replacement ~= old and s.player.opened == replacement)
  end)
end)

local original_settings, recovered_hook, move_block = settings, filters.recovered_hook, apply.block_move
describe('assignment edits during a native hold', function()
  it('disarms a stationary preview on peer reorder, lost group recovery or target deletion before a shifted block can receive the drop', function()
    local s = saved_windows()
    s.tick(1)
    local groups = {Cargo = {filters = {}}}
    local force = {name = 'crew', index = 1, platforms = {},
      get_logistic_group = function(name) return groups[name] end,
      get_logistic_groups = function() return filters.sorted_names(groups) end}
    local platform = {index = 4, valid = true, force = force, hub = {valid = true}, scheduled_for_deletion = 0}
    force.platforms[platform.index] = platform
    game.forces, s.player.force = {crew = force}, force
    local peer = {index = 2, force = force}
    game.players[2] = peer
    local commands = 0
    apply.block_move = function(player, ...)
      assert_true(player == peer, 'the cancelled hold must never submit a move')
      commands = commands + 1
      return move_block(player, ...)
    end
    settings = {global = {[filters.SETTING] = {value = false}}}
    filters.recovered_hook = s.api.groups_recovered
    local id = filters.set(platform, {kind = 'reserve', blocks = {
      {items = {{name = 'ore', pos = 1, min = 5}}}, {group = 'Cargo'}, {},
    }})
    for _, edit in ipairs({'reorder','recover','remove'}) do
      local frame, preview, receiver = held_window(s)
      local gesture = storage.row_drags[1]
      local blocks = filters.blocks_of(filters.reorder_source(platform, id))
      local order, by_index = {}, {}
      for index, block in ipairs(blocks) do
        local row = {reorder_kind = 'block', card = platform.index, assignment = id, block = index, block_guard = filters.block_guard(block, index)}
        by_index[index], order[block.editor_position or index] = row, row
      end
      local source, target, sibling = by_index[1], by_index[2], by_index[3]
      gesture.source, gesture.target, gesture.force, gesture.session.order = source, target, force.index, order
      local pressed = {valid = true, tags = {reorder_grip = true}}
      function pressed.destroy()
        assert_true(preview.visible and not frame.visible, 'break the physical capture before restoring the root')
        pressed.valid = false
      end
      gesture.hit, gesture.grip, gesture.last = pressed, pressed, frame.location

      if edit == 'reorder' then
        assert_true(apply.board_min(peer.index, platform.index, id, 1, 1, 17, 'ore', 'normal', source.block_guard))
        assert_eq(apply.assignment_patch(peer, platform.index, id, {name = 'Renamed'}), id)
        assert_true(preview.visible and receiver.valid and pressed.valid and not frame.visible)
        assert_true(apply.block_move(peer, platform.index, id, 2, target.block_guard, 3, sibling.block_guard))
        assert_eq(filters.block(platform, id, 2).editor_position, 3)
      elseif edit == 'recover' then
        groups.Cargo = nil
        assert_true(filters.recover(platform))
        assert_nil(filters.block(platform, id, 2).group)
      else
        assert_true(apply.block_remove(peer, platform.index, id, 2))
        assert_eq(filters.block_guard(filters.block(platform, id, 2), 2), sibling.block_guard)
      end
      assert_false(preview.visible, edit .. ' left the preview visible before the next mouse event')
      assert_nil(storage.row_drags)
      assert_false(pressed.valid or receiver.valid)
      assert_true(frame.visible and s.player.opened == frame)
      assert_eq(frame.location, {x = 25, y = 12})
      assert_false(reorder.hover({player_index = 1, element = receiver}))
      assert_eq(filters.block(platform, id, 1).editor_position, 1)
    end
    assert_eq(commands, 1)
  end)
end)
settings, filters.recovered_hook, apply.block_move = original_settings, recovered_hook, move_block
stubs.remove()
