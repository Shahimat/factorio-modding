local OWNER = 'shm-orbital-logistics'
local DRIVER = 'shm-ui-test-engine'

local function blank_gui()
  return { relative = {}, screen = {} }
end

local function sandbox(with_driver, debug_setting)
  local runtime = { calls = {}, logs = {}, events = {}, nth = {}, hooks = {}, player_visits = 0, cleanups = 0 }
  local function record(name)
    return function() runtime.calls[#runtime.calls + 1] = name end
  end
  local env = setmetatable({
    storage = {},
    settings = { startup = { [OWNER .. '-debug'] = debug_setting } },
    game = {
      tick = 0,
      players = { [2] = { index = 2, gui = blank_gui() }, [4] = { index = 4, gui = blank_gui() } },
    },
    defines = { events = setmetatable({}, { __index = function(_, name) return name end }) },
    script = {
      mod_name = OWNER, active_mods = { [DRIVER] = with_driver and '1.0' or nil },
      on_event = function(name, callback)
        assert_nil(runtime.events[name], 'An event can have only one handler')
        runtime.events[name] = callback
      end,
      on_nth_tick = function(tick, callback) runtime.nth[#runtime.nth + 1] = callback end,
      on_init = function(callback) runtime.init = callback end,
      on_load = function(callback) runtime.load = callback end,
      on_configuration_changed = function(callback) runtime.configure = callback end,
    },
    remote = {
      interfaces = { [DRIVER] = with_driver and { register_sim_tick = true } or nil },
      call = function(driver, method, owner, name)
        assert_eq({ driver, method, owner }, { DRIVER, 'register_sim_tick', OWNER })
        runtime.hooks[#runtime.hooks + 1] = name
      end,
      add_interface = function(name, handlers)
        assert_eq(name, OWNER)
        runtime.remote = handlers
      end,
    },
    log = function(line) runtime.logs[#runtime.logs + 1] = line end,
  }, { __index = _G })
  local modules = {
    ['mod-gui'] = {},
    ['tests.ui.adapter'] = { register = function() end },
    ['prototypes.controller'] = {
      SLICE_TICKS = 10, slice = record('slice'), pass = record('pass'), first_tick = record('first-tick'),
      on_platform_changed = record('controller.state'), on_setting_changed = record('setting'),
      on_configuration_changed = record('controller.configure'),
    },
    ['prototypes.filters'] = {}, ['prototypes.items_available'] = {},
    ['src.gui.model'] = { on_platform_changed_state = record('model.state') },
    ['src.gui.engine'] = {
      on_tick = record('gui'), on_sim_tick = record('sim-gui'), on_init = record('init'), on_load = record('load'),
      on_configuration_changed = record('gui.configure'), on_player_changed_force = record('changed-force'),
      on_player_left_game = record('left'), on_player_removed = record('removed'),
    },
    ['src.gui.modal.shared.apply'] = { on_tick = record('focus') },
    ['src.gui.modal.shared.drag'] = { on_tick = record('drag') },
    ['src.gui.modal.shared.pipette'] = { on_tick = record('pipette') },
  }
  env.require = function(name)
    if not modules[name] then
      local path = assert(package.searchpath(name, package.path))
      modules[name] = assert(loadfile(path, 't', env))()
    end
    return modules[name]
  end
  env.require('control')
  local button = modules['src.gui.btn-modal-open.button']
  runtime.ensure_button = button.ensure
  button.ensure = function()
    runtime.player_visits = runtime.player_visits + 1
  end
  local cleanup = modules['src.gui.legacy_cleanup']
  runtime.remove_legacy = cleanup.remove_all
  cleanup.remove_all = function()
    runtime.cleanups = runtime.cleanups + 1
    runtime.remove_legacy()
  end
  runtime.env, runtime.modules = env, modules
  return runtime
end

local function fake_element(owner)
  local element = { destroyed = 0 }
  function element.get_mod()
    return owner
  end
  function element.destroy()
    element.destroyed = element.destroyed + 1
  end
  return element
end

local function fake_gui(owner)
  local button = fake_element(owner)
  local gui = {
    relative = { shm_ol_panel = fake_element(owner) },
    screen = {
      shm_ol_panel = fake_element(owner), shm_ol_lines = fake_element(owner),
      shm_ol_overview = fake_element(owner), shm_ol_amount_1 = fake_element(owner),
    },
    top = { mod_gui_top_frame = { mod_gui_inner_frame = { shm_ol_overview_button = button } } },
  }
  return gui,
    { gui.relative.shm_ol_panel, gui.screen.shm_ol_panel, gui.screen.shm_ol_lines },
    { gui.screen.shm_ol_overview, gui.screen.shm_ol_amount_1, button }
end

local function destruction(elements)
  local counts = {}
  for index, element in ipairs(elements) do
    counts[index] = element.destroyed
  end
  return counts
end

describe('Orbital event registration', function()
  it('expires the last rejection on tick 1800 in the registered game and simulation paths', function()
    for _, simulation in ipairs({ false, true }) do
      local world = sandbox(simulation)
      world.init()
      local function tick(time)
        world.env.game.tick = time
        if simulation then
          for _, hook in ipairs(world.hooks) do world.remote[hook]() end
        else
          world.events.on_tick({ tick = time })
        end
      end
      local notices = world.modules['prototypes.rejection_notices']
      local platform = { force = { name = 'crew' }, index = 4 }
      local refreshed, previews = {}, {}
      world.modules['src.gui.model'].refresh_watched = function(force_name, index)
        refreshed[#refreshed + 1] = { force_name, index }
      end
      world.modules['src.gui.modal.shared.reorder'].expire_rejections = function(force_name, index, ids)
        previews[#previews + 1] = { force_name, index, ids }
      end
      tick(43)
      notices.set(platform, 9, 'iron|normal', 1)
      tick(99)
      notices.set(platform, 9, 'copper|rare', 2, 'kind')
      notices.set(platform, 8, 'steel|normal', 1)
      notices.set(platform, 7, 'iron|normal', 1)
      notices.remove(platform, 7)
      tick(1843)
      tick(1898)
      assert_eq(notices.get(platform, 9), { item = 'copper|rare', other = 2, tick = 99, reason = 'kind' })
      assert_nil(notices.get(platform, 7))
      assert_eq(refreshed, {})
      assert_eq(previews, {})
      tick(1899)
      assert_nil(notices.get(platform, 9))
      assert_nil(notices.get(platform, 8))
      assert_eq(refreshed, {{ 'crew', 4 }})
      assert_eq(previews, {{ 'crew', 4, { [7] = true, [8] = true, [9] = true } }})
      tick(1900)
      assert_eq(#refreshed, 1)
      assert_eq(#previews, 1)
    end
  end)

  it('imports legacy notices once and keeps their original deadline through a cold load', function()
    local world = sandbox(false)
    local saved = world.env.storage
    local platform = { force = { name = 'crew' }, index = 4 }
    saved.v2_notices = { crew = {
      [4] = { [8] = { item = 'iron|rare', other = 1, tick = 40 } },
      [5] = { [9] = { item = 'coal|normal', other = 2, tick = 20 } },
    } }
    local refreshed = {}
    local function refresh(name, index) refreshed[#refreshed + 1] = { name, index } end
    world.modules['src.gui.model'].refresh_watched = refresh
    world.env.game.tick = 1821
    local notices = world.modules['prototypes.rejection_notices']
    assert_nil(notices.get({ force = platform.force, index = 5 }, 9))
    world.events.on_tick({ tick = 1821 })
    assert_eq(refreshed, {{ 'crew', 5 }})
    assert_eq(notices.get(platform, 8), { item = 'iron|rare', other = 1, tick = 40 })
    local loaded = sandbox(false)
    loaded.env.storage = saved
    loaded.modules['src.gui.model'].refresh_watched = refresh
    loaded.load()
    loaded.env.game.tick = 1839
    loaded.remote.on_game_tick()
    assert_eq(loaded.modules['prototypes.rejection_notices'].get(platform, 8).tick, 40)
    loaded.env.game.tick = 1840
    loaded.remote.on_game_tick()
    assert_eq(refreshed, {{ 'crew', 5 }, { 'crew', 4 }})
    assert_nil(next(saved.v2_notices))
  end)

  it('shares one dispatcher with the no-argument E2E probe and visits players only on repair ticks', function()
    local world = sandbox(false)
    assert_eq(world.events.on_tick, world.remote.on_game_tick)
    world.env.game.tick = 1
    assert_eq(world.remote.on_game_tick(), 0)
    assert_eq(world.calls, { 'first-tick', 'gui', 'focus', 'drag', 'pipette' })
    for tick = 2, 60 do
      world.env.game.tick = tick
      world.events.on_tick({ tick = tick })
    end
    local first_ticks = 0
    for _, name in ipairs(world.calls) do
      if name == 'first-tick' then first_ticks = first_ticks + 1 end
    end
    assert_eq({ world.player_visits, world.cleanups, first_ticks }, { 2, 1, 1 })
    world.init()
    world.configure()
    assert_eq(world.player_visits, 6)
    assert_eq(world.cleanups, 1)
    assert_eq(world.hooks, {})
  end)

  it('routes platform changes and player lifecycle events to their owners', function()
    local world = sandbox(false)
    world.events.on_space_platform_changed_state({})
    world.events.on_player_changed_force({ player_index = 1 })
    world.events.on_player_left_game({ player_index = 2 })
    world.events.on_player_removed({ player_index = 2 })
    assert_eq(world.calls, { 'controller.state', 'model.state', 'changed-force', 'left', 'removed' })
  end)

  it('wires native movement and display changes to event handlers without another tick subscription', function()
    local world = sandbox(false)
    local reordering = world.modules['src.gui.modal.shared.reorder']
    local calls = {}
    reordering.cancel = function(index) calls[#calls + 1] = index end
    reordering.location = function(event) calls[#calls + 1] = event.element end
    world.events.on_gui_location_changed({player_index = 2, element = 'raw frame'})
    world.events.on_player_display_resolution_changed({player_index = 2})
    world.events.on_player_display_scale_changed({player_index = 3})
    world.events.on_player_display_density_scale_changed({player_index = 4})
    assert_eq(calls,{'raw frame',2,3,4})
    assert_eq(#world.nth,1)
  end)

  it('refreshes the watched force after group changes, research and completed force merges', function()
    local world = sandbox(false)
    local forces, edited, invalidated = {}, {}, {}
    world.modules['src.gui.model'].refresh_watched = function(name) forces[#forces + 1] = name end
    world.modules['src.gui.engine'].refresh_assignments = function(name) edited[#edited + 1] = name end
    world.modules['prototypes.items_available'].invalidate = function(name) invalidated[#invalidated + 1] = name end
    local force = { valid = true, name = 'crew' }
    local section = { valid = true, owner = { valid = true, force = force } }
    world.modules['prototypes.filters'].on_slot_changed = function() return false end
    local merged = {}
    world.modules['prototypes.filters'].on_forces_merged = function(destination) merged[#merged + 1] = destination end
    world.modules['prototypes.filters'].on_group_changed = function()
      section.valid, section.owner = false, nil
      return true
    end
    world.events.on_entity_logistic_slot_changed({ section = section })
    world.events.on_research_finished({ research = { force = force } })
    world.events.on_forces_merged({ destination = force, source_name = 'old-crew' })
    assert_eq(edited, { 'crew' })
    assert_eq(forces, { 'crew', 'crew' })
    assert_eq(invalidated, { 'crew', 'old-crew', 'crew' })
    assert_eq(merged, { force })
  end)

  it('repairs a drifted menu button in place and removes only its own legacy button', function()
    local world = sandbox(false)
    local button = world.modules['src.gui.btn-modal-open.button']
    button.ensure = world.ensure_button
    local style = { name = 'old-style' }
    local open = setmetatable({}, {
      __index = function(_, key) if key == 'style' then return style end end,
      __newindex = function(self, key, value)
        if key == 'style' then style.name = value else rawset(self, key, value) end
      end,
    })
    local neighbor = {}
    local flow = { [button.NAME] = open, neighbor = neighbor }
    world.modules['mod-gui'].get_button_flow = function() return flow end
    local top = { neighbor = neighbor }
    top[button.NAME] = { get_mod = function() return OWNER end, destroy = function() top[button.NAME] = nil end }
    world.env.game.players = { { index = 1, gui = { top = top, relative = {}, screen = {} } } }
    world.env.game.tick = 60
    world.events.on_tick({ tick = 60 })
    assert_eq({ style.name, style.size, style.padding }, { 'shm_ol_mod_button', 37, -2 })
    assert_nil(top[button.NAME])
    assert_true(flow[button.NAME] == open and flow.neighbor == neighbor and top.neighbor == neighbor)
    style.size, style.minimal_width = nil, 12
    world.env.game.tick = 120
    world.events.on_tick({ tick = 120 })
    assert_eq(style.size, 37)
  end)

  it('removes the roots left by old versions once on the first tick after the mod code was loaded', function()
    local world = sandbox(false)
    local first, roots, kept = fake_gui(OWNER)
    local second, foreign = fake_gui('other-mod')
    world.env.game.players = { [2] = { index = 2, gui = first }, [5] = { index = 5, gui = second } }
    world.env.game.tick = 7
    world.events.on_tick({ tick = 7 })
    assert_eq(world.cleanups, 1)
    assert_eq(destruction(roots), { 1, 1, 1 })
    assert_eq(destruction(kept), { 0, 0, 0 })
    assert_eq(destruction(foreign), { 0, 0, 0 })
    assert_eq(world.calls, { 'first-tick', 'gui', 'focus', 'drag', 'pipette' })
  end)

  it('never reads the old roots again after the first tick', function()
    local world = sandbox(false)
    local player = { index = 3, gui = (fake_gui(OWNER)) }
    world.env.game.players = { [3] = player }
    world.env.game.tick = 1
    world.events.on_tick({ tick = 1 })
    assert_eq(world.cleanups, 1)
    player.gui = setmetatable({}, { __index = function()
      error('the old roots were read after the first tick')
    end })
    for tick = 2, 101 do
      world.env.game.tick = tick
      world.events.on_tick({ tick = tick })
    end
    assert_eq(world.cleanups, 1)
    assert_eq(world.player_visits, 1)
  end)

  it('cleans again once the mod code is loaded afresh, as it is on every save load', function()
    local earlier = sandbox(false)
    earlier.env.game.tick = 1
    earlier.events.on_tick({ tick = 1 })
    assert_eq(earlier.cleanups, 1)
    local reloaded = sandbox(false)
    local gui, roots = fake_gui(OWNER)
    reloaded.env.game.players = { [2] = { index = 2, gui = gui } }
    reloaded.env.game.tick = 4001
    reloaded.events.on_tick({ tick = 4001 })
    assert_eq(reloaded.cleanups, 1)
    assert_eq(destruction(roots), { 1, 1, 1 })
    assert_eq(earlier.cleanups, 1)
  end)

  it('cleans once on the first tick of a new map and keeps the init wiring intact', function()
    local world = sandbox(false)
    local gui, roots = fake_gui(OWNER)
    world.env.game.players = { [6] = { index = 6, gui = gui } }
    world.init()
    assert_eq(world.cleanups, 0)
    assert_eq(world.calls, { 'init' })
    world.env.game.tick = 0
    world.events.on_tick({ tick = 0 })
    assert_eq(world.cleanups, 1)
    assert_eq(destruction(roots), { 1, 1, 1 })
    assert_eq(world.calls, { 'init', 'first-tick', 'gui', 'focus', 'drag', 'pipette' })
    world.env.game.tick = 1
    world.events.on_tick({ tick = 1 })
    assert_eq(world.cleanups, 1)
  end)

  it('cleans before the other passes of the first tick', function()
    local world = sandbox(false)
    world.modules['src.gui.engine'].on_tick = function()
      error('overview pass failed')
    end
    world.env.game.tick = 1
    assert_error(function() world.events.on_tick({ tick = 1 }) end, 'overview pass failed')
    assert_eq(world.cleanups, 1)
  end)

  it('hands the first tick to the controller once, before the other passes', function()
    local world = sandbox(false)
    local order = {}
    world.modules['prototypes.controller'].first_tick = function() order[#order + 1] = 'first-tick' end
    world.modules['src.gui.engine'].on_tick = function() order[#order + 1] = 'gui' end
    world.modules['src.gui.modal.shared.apply'].on_tick = function() order[#order + 1] = 'focus' end
    world.env.game.tick = 5
    world.events.on_tick({ tick = 5 })
    world.env.game.tick = 6
    world.events.on_tick({ tick = 6 })
    assert_eq(order, { 'first-tick', 'gui', 'focus', 'gui', 'focus' })
  end)

  it('does not retry a cleanup that failed and still hands the first tick over', function()
    local world = sandbox(false)
    world.remove_legacy = function()
      error('cleanup failed')
    end
    world.env.game.tick = 1
    assert_error(function() world.events.on_tick({ tick = 1 }) end, 'cleanup failed')
    assert_eq(world.calls, { 'first-tick' })
    world.env.game.tick = 2
    world.events.on_tick({ tick = 2 })
    assert_eq(world.cleanups, 1)
    assert_eq(world.calls, { 'first-tick', 'gui', 'focus', 'drag', 'pipette' })
  end)

  it('cleans the old roots on the next tick when the hand-over of the first tick fails, and does not repeat it', function()
    local world = sandbox(false)
    local gui, roots = fake_gui(OWNER)
    world.env.game.players = { [2] = { index = 2, gui = gui } }
    world.modules['prototypes.controller'].first_tick = function()
      world.calls[#world.calls + 1] = 'first-tick'
      error('hand-over failed')
    end
    world.env.game.tick = 1
    assert_error(function() world.events.on_tick({ tick = 1 }) end, 'hand-over failed')
    assert_eq({ world.cleanups, world.calls, destruction(roots) }, { 0, { 'first-tick' }, { 0, 0, 0 } })
    world.env.game.tick = 2
    world.events.on_tick({ tick = 2 })
    assert_eq({ world.cleanups, world.calls, destruction(roots) },
      { 1, { 'first-tick', 'gui', 'focus', 'drag', 'pipette' }, { 1, 1, 1 } })
  end)

  it('reaches the cleanup only through the tick dispatcher', function()
    local world = sandbox(false)
    local gui, roots = fake_gui(OWNER)
    world.env.game.players = { [3] = { index = 3, gui = gui } }
    local event = { tick = 1, player_index = 3 }
    for name, handler in pairs(world.events) do
      if name ~= 'on_tick' then pcall(handler, event) end
    end
    for _, handler in ipairs(world.nth) do pcall(handler, event) end
    for name, handler in pairs(world.remote) do
      if name ~= 'on_game_tick' then pcall(handler, event) end
    end
    pcall(world.load)
    world.init()
    world.configure()
    assert_eq(destruction(roots), { 0, 0, 0 })
    assert_eq(world.cleanups, 0)
  end)

  it('lets production errors escape immediately and keeps their original cause', function()
    local world = sandbox(false, { value = false })
    local cause = {}
    world.modules['src.gui.engine'].on_tick = function() error(cause) end
    local ok, err = pcall(world.remote.on_game_tick)
    assert_false(ok)
    assert_true(err == cause)
    assert_eq(world.logs, {})
    assert_eq(world.calls, { 'first-tick' })
  end)

  it('runs GUI, focus, drag and pipette through the hooks the simulation actually registers', function()
    local world = sandbox(true, { value = false })
    world.init()
    assert_eq(world.hooks, { 'on_sim_tick', 'on_sim_tick_apply' })
    for _, hook in ipairs(world.hooks) do world.remote[hook]() end
    assert_eq(world.calls, { 'init', 'sim-gui', 'focus', 'drag', 'pipette' })
    assert_eq(world.cleanups, 0)
  end)

  it('logs the originating frame in simulation and debug handlers and propagates the same traceback', function()
    local function broken_slot()
      error('lost slot')
    end
    for _, world in ipairs({ sandbox(true, { value = false }), sandbox(false, { value = true }) }) do
      world.modules['src.gui.engine'].dispatch = function() broken_slot() end
      local ok, err = pcall(world.events.on_gui_elem_changed, {})
      assert_false(ok)
      assert_true(err:find('lost slot', 1, true) ~= nil)
      assert_true(err:find("in function 'broken_slot'", 1, true) ~= nil)
      assert_eq(world.logs, { 'OL-GUI-ERROR on_gui_elem_changed: ' .. err })
    end
  end)

  it('skips an absent simulation method but propagates a failure in an advertised hook', function()
    local world = sandbox(true)
    world.env.remote.interfaces[DRIVER] = {}
    world.init()
    assert_eq(world.hooks, {})
    world.env.remote.interfaces[DRIVER].register_sim_tick = true
    world.env.remote.call = function() error('driver failed') end
    assert_error(world.init, 'driver failed')
    assert_true(world.logs[1]:find('OL-GUI-ERROR on_init:', 1, true) ~= nil)
  end)
end)
