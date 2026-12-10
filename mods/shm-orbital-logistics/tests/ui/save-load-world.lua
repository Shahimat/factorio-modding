local ADAPTER = 'shm-orbital-ui-tests'
local LEGACY_ROOTS = { { 'relative', 'shm_ol_panel' }, { 'screen', 'shm_ol_panel' }, { 'screen', 'shm_ol_lines' } }
local SAVE_PROBE = { 'relative', 'shm_ol_save_probe' }
local options = require('run-options')
local first_tick

local function mark(phase, kind)
  log('ORBITAL_SAVE ' .. options.run_id .. ' ' .. kind .. ' ' .. phase)
end

local function check(close_after)
  assert(remote.call(ADAPTER, 'persistence_check', storage.player, storage.platform, close_after),
    'Assignment and editor checks did not complete')
end

local function present(player, place)
  return player.gui[place[1]][place[2]] ~= nil
end

local function probe(player)
  local probe = assert(player.gui[SAVE_PROBE[1]][SAVE_PROBE[2]], 'The relative GUI probe did not survive the save/load')
  local owner = probe.get_mod()
  assert(owner == 'shm-orbital-logistics', 'The relative GUI probe lost its owner: ' .. tostring(owner))
end

local function legacy_roots(player, expected)
  probe(player)
  for _, place in ipairs(LEGACY_ROOTS) do
    assert(present(player, place) == expected,
      'Legacy root ' .. place[1] .. '/' .. place[2] .. ' was expected to be ' .. (expected and 'present' or 'removed'))
  end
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
    elseif event.tick == first_tick + 1 then
      legacy_roots(game.get_player(storage.player), true)
    elseif event.tick == first_tick + 60 then
      request_save(storage.kind)
    end
  elseif not first_tick then
    first_tick = event.tick
    assert(storage.run_id == options.run_id and storage.kind == kind, 'Loaded the wrong save or lost its fixture')
    local player = game.get_player(storage.player)
    local frame = assert(player.gui.screen.shm_ol_overview)
    assert((frame and frame.visible or false) == (kind == 'autosave'), 'Overview visibility changed across save/load')
    probe(player)
    local panel = present(player, LEGACY_ROOTS[1])
    log('ORBITAL_SAVE ' .. options.run_id .. ' ' .. kind .. ' first tick: legacy panel '
      .. (panel and 'restored' or 'already removed'))
    check(false)
  elseif event.tick == first_tick + 1 then
    legacy_roots(game.get_player(storage.player), false)
  elseif event.tick == first_tick + 60 then
    legacy_roots(game.get_player(storage.player), false)
    check(false)
    mark('verified', kind)
    script.finish_test(true)
  end
end)
