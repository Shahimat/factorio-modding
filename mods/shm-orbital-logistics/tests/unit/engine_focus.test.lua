local ROOT = 'shm_ol_modal1'
local GROUP = 'shm_ol_group_1'
local stubs = require('stubs.factorio')
local fake = require('gui-engine.tests.unit.support.fake_adapter')
local gui = require('gui-engine.init')
local model = require('src.gui.model')

local function saved_windows(with_group)
  stubs.install()
  defines.gui_type = {none = 'none', custom = 'custom', entity = 'entity', controller = 'controller'}
  local adapter, host = fake.new(1)
  local create = adapter.create
  adapter.create = function(parent, options)
    local element, style = create(parent, options)
    element.visible = true
    return element, style
  end
  local library = setmetatable({new = function(state, data, renderer)
    return gui.new(state, data, renderer or adapter)
  end}, {__index = gui})
  local env = setmetatable({require = function(name)
    if name == 'gui-engine.render' then return adapter end
    if name == 'gui-engine.init' then return library end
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
  return {api = api, windows = windows, player = player, destroy = adapter.destroy, tick = function(tick)
    game.tick = tick
    api.on_tick()
  end}
end

describe('overview keyboard focus after loading or repairing native windows', function()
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

stubs.remove()
