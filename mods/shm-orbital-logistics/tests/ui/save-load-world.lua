local ADAPTER = 'shm-orbital-ui-tests'
local LEGACY_ROOTS = { { 'relative', 'shm_ol_panel' }, { 'screen', 'shm_ol_panel' }, { 'screen', 'shm_ol_lines' } }
local SAVE_PROBE = { 'relative', 'shm_ol_save_probe' }
local HUB_OPEN_AT, HUB_SHOWN_AT, HUB_TIP_AT, SAVE_AT = 20, 26, 400, 760
local LOST_AT, LOST_DONE_AT = 10, 90
local UPGRADE_WRITES = '4/2'
local RUNS_AFTER_LOAD = { manual = '0', autosave = '0', upgrade = '1:2/1/3/0/0' }
local RELAY_COPY = 'copper-plate|uncommon@1/43'
local LOST_BLOCK = '-/false/' .. RELAY_COPY .. '/'
local LOST_WINDOW = 'shm-orbital-logistics.block-unassigned/false/item/copper-plate/43'
local options = require('run-options')
local request_minimum = require('request-minimum')
local first_tick

local function mark(phase, kind)
  log('ORBITAL_SAVE ' .. options.run_id .. ' ' .. kind .. ' ' .. phase)
end

local function check(close_after)
  local ok, order = remote.call(ADAPTER, 'persistence_check', storage.player, storage.platform, close_after, storage.kind == 'upgrade')
  assert(ok, 'Assignment and editor checks did not complete')
  log('ORBITAL_SAVE ' .. options.run_id .. ' ' .. storage.kind .. ' display order: ' .. order)
end

local function probe_sections(phase)
  local text, expected, same, places = remote.call(ADAPTER, 'persistence_probe', storage.player, storage.platform)
  log('ORBITAL_SAVE ' .. options.run_id .. ' ' .. storage.kind .. ' probe sections ' .. phase .. ': '
    .. (same and 'same' or 'different') .. ' expected=' .. expected .. ' got=' .. text .. ' section indexes=' .. places)
end

local function cleanup_runs(phase)
  local runs = remote.call(ADAPTER, 'debug_cleanup_runs')
  local parts = {}
  for _, count in ipairs(runs) do
    parts[#parts + 1] = table.concat({ count.unlinked, count.removed, count.groups, count.left, count.failed }, '/')
  end
  local text = #runs .. (#parts > 0 and ':' .. table.concat(parts, ',') or '')
  local expected = RUNS_AFTER_LOAD[storage.kind]
  log('ORBITAL_SAVE ' .. options.run_id .. ' ' .. storage.kind .. ' cleanup runs ' .. phase .. ': ' .. text)
  if text == expected then return nil end
  return 'The section cleanup after the cold load by ' .. phase .. ': ' .. text
    .. ' [runs: per run sections unlinked/removed, groups deleted, names left, failed], expected ' .. expected
end

local function service_sections(phase)
  local ok, text = pcall(remote.call, ADAPTER, 'persistence_after_load', storage.player, storage.platform)
  log('ORBITAL_SAVE ' .. options.run_id .. ' ' .. storage.kind .. ' service sections ' .. phase .. ': '
    .. (ok and tostring(text) or 'refused: ' .. tostring(text)))
  if ok then return nil end
  return 'Service sections at ' .. phase .. ': ' .. tostring(text)
end

local function upgrade_sections(phase)
  local ok, text, expected, same = pcall(remote.call, ADAPTER, 'persistence_upgrade_state',
    storage.player, storage.platform, storage.neighbour)
  log('ORBITAL_SAVE ' .. options.run_id .. ' ' .. storage.kind .. ' 1.0.3 sections ' .. phase .. ': '
    .. (ok and (same and 'same' or 'different') or 'refused: ' .. tostring(text)) .. ' expected=' .. tostring(expected) .. ' got=' .. tostring(text))
  if ok and same then return nil end
  return 'Sections of the 1.0.3 state at ' .. phase .. ': expected ' .. tostring(expected) .. ', got ' .. tostring(text)
end

local function lose_group()
  local hub = game.get_player(storage.player).force.platforms[storage.platform].hub
  remote.call(ADAPTER, 'debug_slot_writes', hub.unit_number)
  local deleted = remote.call(ADAPTER, 'persistence_lose_group', storage.player, storage.platform)
  log('ORBITAL_SAVE ' .. options.run_id .. ' ' .. storage.kind .. ' lost group deleted: ' .. tostring(deleted))
  if deleted then return nil end
  return 'The group of the fixture was not deleted after the cold load'
end

local function lost(phase, step, expected)
  local ok, text = pcall(remote.call, ADAPTER, 'persistence_' .. step, storage.player, storage.platform)
  log('ORBITAL_SAVE ' .. options.run_id .. ' ' .. storage.kind .. ' lost group ' .. phase .. ': ' .. (ok and tostring(text) or 'refused: ' .. tostring(text)))
  if ok and text == expected then return nil end
  return 'The ' .. phase .. ' after the cold load: expected ' .. expected .. ', got ' .. tostring(text)
end

local function hub_window(step, ...)
  local ok, value = pcall(remote.call, ADAPTER, 'persistence_hub_' .. step, storage.player, ...)
  log('ORBITAL_SAVE ' .. options.run_id .. ' ' .. storage.kind .. ' hub window ' .. step .. ': '
    .. (ok and tostring(value) or 'refused: ' .. tostring(value)))
  return ok, value
end

local function slot_writes(phase, allowed)
  local hub = game.get_player(storage.player).force.platforms[storage.platform].hub
  local writes = remote.call(ADAPTER, 'debug_slot_writes', hub.unit_number)
  local text, expected = writes.set .. '/' .. writes.clear, allowed or '0/0'
  log('ORBITAL_SAVE ' .. options.run_id .. ' ' .. storage.kind .. ' slot writes ' .. phase .. ': ' .. text)
  if text == expected then return nil end
  return 'The cold-loaded game wrote slots of the hub before ' .. phase .. ': ' .. text .. ', expected ' .. expected
end

local function tooltip_shot(event)
  if storage.tip_done then return end
  local hovered = remote.call(ADAPTER, 'debug_hover_tick')
  if hovered then storage.tip_tick = hovered end
  if storage.tip_tick and event.tick >= storage.tip_tick + 40 then
    storage.tip_done = true
    game.take_screenshot{ player = game.get_player(storage.player), path = 'ui-test/assignment-tooltip-' .. storage.kind .. '.png',
      show_gui = true, force_render = true, anti_alias = false }
    game.set_wait_for_screenshots_to_finish()
    log('ORBITAL_SAVE ' .. options.run_id .. ' ' .. storage.kind .. ' tooltip captured')
  end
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

local function prepare_quota(player)
  local function platform(name)
    local platform = assert(player.force.create_space_platform{
      name = name, planet = 'nauvis', starter_pack = 'space-platform-starter-pack',
    })
    platform.apply_starter_pack()
    platform.hub.request_missing_construction_materials = false
    platform.hub.get_inventory(defines.inventory.hub_main).clear()
    return platform
  end
  local function assignment(platform, patch)
    patch.id = remote.call(ADAPTER, 'debug_assignment_add', player.index, platform.index)
    remote.call(ADAPTER, 'debug_assignment', player.index, platform.index, patch)
    return patch.id
  end
  local function block(minimum)
    return {active = true, items = {{name = 'iron-plate', min = minimum}}}
  end
  local receiver, donor = platform('Old shared reserve'), platform('Quota supplier')
  local last = options.negative and 19 or 20
  assignment(receiver, {name = 'A', kind = 'reserve', from = {nauvis = true}, source = 'any', blocks = {block(60), block(40)}})
  local function empty(name)
    return assignment(receiver, {name = name, kind = 'reserve', from = {nauvis = true}, source = 'any', blocks = {{active = true, items = {}}}})
  end
  local b, rejected = empty('B'), empty('Refused pick')
  local group = 'Old shared iron input'
  local sections = donor.hub.get_logistic_sections()
  local member = assert(sections.add_section(group))
  member.active = false
  remote.call(ADAPTER, 'debug_group', player.index, receiver.index, b, 1, group, false)
  member.set_slot(1, {value = {type = 'item', name = 'iron-plate', quality = 'normal', comparator = '='}, min = last})
  remote.call(ADAPTER, 'debug_group', player.index, receiver.index, b, 1, '', false)
  assert(sections.remove_section(member.index))
  player.force.delete_logistic_group(group)
  remote.call(ADAPTER, 'debug_board_set', player.index, receiver.index, rejected, 1, {{name = 'iron-plate', min = 15}})
  assignment(donor, {kind = 'transport', from = {fulgora = true}, to = {nauvis = true}, source = 'platforms',
    sink = 'platforms', blocks = {block(200)}})
  local board = remote.call(ADAPTER, 'debug_blocks', receiver.index)
  for _, min in ipairs({60, 40, last}) do
    assert(board:find('iron-plate|normal@1/' .. min, 1, true), 'Missing input quota in the old editor: ' .. board)
  end
  assert(receiver.hub.get_inventory(defines.inventory.hub_main).insert{name = 'iron-plate', count = 25} == 25)
  storage.quota_receiver, storage.quota_donor, storage.quota_rejected = receiver.index, donor.index, rejected
end

local function quota_hub(index)
  return game.get_player(storage.player).force.platforms[index].hub
end

local function quota_error(phase, expected)
  local active, prepared = request_minimum(quota_hub(storage.quota_receiver), 'iron-plate', 'normal', 'nauvis')
  local text = phase .. ' planetary iron minimum: expected ' .. expected .. ', active=' .. active .. ', prepared=' .. prepared
  mark(text, 'upgrade')
  if active ~= expected or prepared ~= expected then return text end
  local boards = remote.call(ADAPTER, 'debug_blocks', storage.quota_receiver)
  for row in boards:gmatch('[^\n]+') do
    if row == storage.quota_rejected .. ':-|true|false|' then return nil end
  end
  return phase .. ': the old refused pick should leave its editor block empty; got ' .. boards
end

local function prepare(kind, player)
  assert(kind == 'manual' or kind == 'autosave' or kind == 'upgrade', 'Unexpected save scenario: ' .. kind)
  storage.player = player.index
  storage.platform = remote.call(ADAPTER, 'persistence_setup', player.index, kind == 'upgrade')
  storage.run_id, storage.kind = options.run_id, kind
  if kind == 'upgrade' then
    storage.neighbour = remote.call(ADAPTER, 'persistence_neighbour', player.index)
    prepare_quota(player)
  end
end

local function request_save(kind)
  if kind == 'upgrade' then
    local wrong = quota_error('before saving the old max and suppressed duplicate', 60)
    assert(not wrong, wrong)
    local seeded = remote.call(ADAPTER, 'persistence_upgrade_seed', storage.player, storage.platform, storage.neighbour, options.negative == true)
    log('ORBITAL_SAVE ' .. options.run_id .. ' ' .. kind .. ' seeded: ' .. seeded)
  else
    remote.call(ADAPTER, 'persistence_reorder', storage.player, storage.platform)
    check(kind == 'manual')
  end
  if options.negative and kind ~= 'upgrade' then
    remote.call(ADAPTER, 'debug_assignment', storage.player, storage.platform, { id = 1, to = { gleba = true } })
    remote.call(ADAPTER, 'persistence_perturb', storage.player, storage.platform)
    if kind == 'autosave' then remote.call(ADAPTER, 'persistence_unmark', storage.player, storage.platform) end
    if kind == 'manual' then remote.call(ADAPTER, 'persistence_deref', storage.player, storage.platform) end
    remote.call(ADAPTER, 'persistence_drop_copy', storage.player, storage.platform)
  end
  probe_sections('before save')
  mark('ready', kind)
  if kind == 'autosave' then game.auto_save('orbital') end
  if kind == 'upgrade' then game.auto_save('upgrade') end
end

script.on_configuration_changed(function()
  assert(not storage.run_id or storage.kind == 'upgrade', 'Mod configuration changed between writing and reading the save')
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
      probe_sections('written')
    elseif event.tick == first_tick + 1 then
      legacy_roots(game.get_player(storage.player), true)
    elseif event.tick == first_tick + HUB_OPEN_AT then
      hub_window('open', storage.platform)
    elseif event.tick == first_tick + HUB_SHOWN_AT then
      hub_window('capture')
      log('ORBITAL_SAVE ' .. options.run_id .. ' ' .. storage.kind .. ' hub window shown')
    elseif event.tick == first_tick + HUB_TIP_AT then
      game.take_screenshot{ player = game.get_player(storage.player), path = 'ui-test/hub-' .. storage.kind .. '.png',
        show_gui = true, force_render = true, anti_alias = false }
      game.set_wait_for_screenshots_to_finish()
      hub_window('close')
      hub_window('back')
      log('ORBITAL_SAVE ' .. options.run_id .. ' ' .. storage.kind .. ' tooltip shown')
    elseif event.tick > first_tick + HUB_TIP_AT and event.tick < first_tick + SAVE_AT then
      tooltip_shot(event)
    elseif event.tick == first_tick + SAVE_AT then
      request_save(storage.kind)
    end
  elseif not first_tick then
    first_tick = event.tick
    assert(storage.run_id == options.run_id and storage.kind == kind, 'Loaded the wrong save or lost its fixture')
    local player = game.get_player(storage.player)
    local frame = assert(player.gui.screen.shm_ol_overview)
    assert((frame and frame.visible or false) == (kind ~= 'manual'), 'Overview visibility changed across save/load')
    probe(player)
    local panel = present(player, LEGACY_ROOTS[1])
    log('ORBITAL_SAVE ' .. options.run_id .. ' ' .. kind .. ' first tick: legacy panel '
      .. (panel and 'restored' or 'already removed'))
    probe_sections('first tick')
    storage.first_sections = service_sections('first tick')
    storage.first_slots = slot_writes('the first tick', kind == 'upgrade' and UPGRADE_WRITES or nil)
    if kind == 'upgrade' then storage.first_upgrade = upgrade_sections('first tick') end
    local checked, failure = pcall(check, false)
    storage.first_check = not checked and failure or nil
  elseif event.tick == first_tick + 1 then
    legacy_roots(game.get_player(storage.player), false)
  elseif event.tick == first_tick + 60 then
    legacy_roots(game.get_player(storage.player), false)
    probe_sections('tick 60')
    service_sections('tick 60')
    local slots = slot_writes('tick 60')
    local upgraded = kind == 'upgrade' and upgrade_sections('tick 60') or nil
    local runs = cleanup_runs('tick 60')
    local checked, failure = pcall(check, false)
    local problems = {}
    local function add(text)
      if text then problems[#problems + 1] = tostring(text) end
    end
    add(slots)
    add(upgraded)
    add(runs)
    add(storage.first_slots)
    add(storage.first_sections)
    add(storage.first_upgrade)
    if kind == 'upgrade' then add(quota_error('after cold loading the three contributions', 120)) end
    add(not checked and failure or nil)
    add(storage.first_check)
    assert(#problems == 0, table.concat(problems, ' | '))
    storage.lost_at = event.tick + LOST_AT
    if kind == 'upgrade' then
      assert(quota_hub(storage.quota_donor).get_inventory(defines.inventory.hub_main).insert{name = 'iron-plate', count = 200} == 200)
    end
  elseif storage.lost_at and event.tick == storage.lost_at then
    storage.lost = lose_group()
  elseif storage.lost_at and event.tick == storage.lost_at + LOST_DONE_AT then
    local problems = {}
    local function add(text)
      if text then problems[#problems + 1] = tostring(text) end
    end
    add(storage.lost)
    add(lost('block of the deleted group', 'lost_group', LOST_BLOCK))
    add(lost('window of the deleted group', 'lost_window', LOST_WINDOW))
    add(slot_writes('after the lost group'))
    assert(#problems == 0, table.concat(problems, ' | '))
    if kind == 'upgrade' then storage.quota_settle = event.tick + 1200
    else
      mark('verified', kind)
      script.finish_test(true)
    end
  elseif storage.quota_settle and event.tick == storage.quota_settle then
    local received = quota_hub(storage.quota_receiver).get_inventory(defines.inventory.hub_main).get_item_count('iron-plate')
    local left = quota_hub(storage.quota_donor).get_inventory(defines.inventory.hub_main).get_item_count('iron-plate')
    mark('cold quota delivery: receiver=' .. received .. ', donor=' .. left, kind)
    assert(received == 120 and left == 105, 'Cold reserve should receive exactly 95 of the 200 plates above its saved 25')
    mark('verified', kind)
    script.finish_test(true)
  end
end)
