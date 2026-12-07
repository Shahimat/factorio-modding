local ADAPTER = 'shm-orbital-ui-tests'
local options = require('run-options')
local first_tick

local function mark(phase, kind)
  log('ORBITAL_SAVE ' .. options.run_id .. ' ' .. kind .. ' ' .. phase)
end

local function check(close_after)
  assert(remote.call(ADAPTER, 'persistence_check', storage.player, storage.platform, close_after),
    'Assignment and editor checks did not complete')
end

local function prepare(kind, player)
  assert(kind == 'manual' or kind == 'autosave', 'Unexpected save scenario: ' .. kind)
  storage.player = player.index
  storage.platform = remote.call(ADAPTER, 'persistence_setup', player.index)
  storage.run_id, storage.kind = options.run_id, kind
end

local function request_save(kind)
  check(kind == 'manual')
  if options.negative then
    remote.call(ADAPTER, 'debug_assignment', storage.player, storage.platform, { id = 1, to = { gleba = true } })
  end
  mark('ready', kind)
  if kind == 'autosave' then game.auto_save('orbital') end
end

script.on_configuration_changed(function()
  assert(not storage.run_id, 'Mod configuration changed between writing and reading the save')
end)

script.on_event(defines.events.on_tick, function(event)
  local kind = script.test_arg
  if not kind then
    if not first_tick then
      local player = game.connected_players[1]
      if not player then return end
      assert(not game.simulation and not game.is_multiplayer(), 'Expected an ordinary single-player map')
      assert(not storage.run_id, 'Refusing to seed a saved world')
      first_tick = event.tick
      prepare(script.level.level_name, player)
    elseif event.tick == first_tick + 60 then
      request_save(storage.kind)
    end
  elseif not first_tick then
    first_tick = event.tick
    assert(storage.run_id == options.run_id and storage.kind == kind, 'Loaded the wrong save or lost its fixture')
    local frame = assert(game.get_player(storage.player)).gui.screen.shm_ol_overview
    assert((frame and frame.visible or false) == (kind == 'autosave'), 'Overview visibility changed across save/load')
    check(false)
  elseif event.tick == first_tick + 60 then
    check(false)
    mark('verified', kind)
    script.finish_test(true)
  end
end)
