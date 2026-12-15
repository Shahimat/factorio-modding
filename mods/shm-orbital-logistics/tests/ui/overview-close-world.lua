local ADAPTER = 'shm-orbital-ui-tests'
local MARK_COLOR = {r = 1, g = 0, b = 1}
local options = require('run-options')
local player, platform, assignment, name_field, remote_surface
local step_index, requested_at, prepared_at = 1, nil, nil

local function mark(message)
  log('OVERVIEW_KEY ' .. options.run_id .. ' ' .. message)
end

local function overview()
  return player.gui.screen.shm_ol_overview
end

local function active()
  return overview().visible and player.opened == overview()
end

local function no_gui()
  local kind = player.opened_gui_type
  return not player.opened and (not kind or kind == defines.gui_type.none)
end

local function closed_in_remote()
  return not overview().visible and no_gui() and player.controller_type == defines.controllers.remote
    and player.surface == remote_surface
end

local function show()
  remote.call(ADAPTER, 'debug_modal_open', player.index, true)
  assert(active(), 'Reopening did not activate the overview')
end

local function click(name)
  assert(remote.call(ADAPTER, 'debug_click', player.index, name), 'Setup did not open ' .. name)
end

local function owner(element)
  return element and element.valid and element.visible and player.opened == element
end

local function find(node, name)
  if node.name == name then return node end
  for _, child in pairs(node.children) do
    local found = find(child, name)
    if found then return found end
  end
end

local function seed()
  assert(not game.simulation and not game.is_multiplayer(), 'Expected an ordinary single-player map')
  platform = assert(player.force.create_space_platform{
    name = 'Keyboard close', planet = 'nauvis', starter_pack = 'space-platform-starter-pack',
  })
  platform.apply_starter_pack()
  platform.paused = true
  assignment = remote.call(ADAPTER, 'debug_assignment_add', player.index, platform.index)
  remote.call(ADAPTER, 'debug_assignment', player.index, platform.index, {id = assignment, name = 'Cargo'})
  remote.call(ADAPTER, 'debug_board_set', player.index, platform.index, assignment, 1, {{name = 'iron-plate', min = 5}})
  remote_surface = player.surface
end

local function show_in_remote()
  player.set_controller{type = defines.controllers.remote, surface = remote_surface, position = player.position}
  show()
  overview().children[1].children[1].style.font_color = MARK_COLOR
end

local function back_in_character()
  return not overview().visible and no_gui() and player.controller_type == defines.controllers.character
end

local function open_hub_first()
  remote.call(ADAPTER, 'debug_modal_open', player.index, false)
  local hub = platform.hub
  player.set_controller{type = defines.controllers.remote, surface = hub.surface, position = hub.position}
  player.opened = hub
  remote.call(ADAPTER, 'debug_modal_open', player.index, true)
  assert(overview().visible and player.opened == hub and overview().style.minimal_width == 560)
  remote.call(ADAPTER, 'debug_modal_open', player.index, false)
  remote.call(ADAPTER, 'debug_modal_open', player.index, true)
end

local function beside_hub()
  return overview().visible and player.opened == platform.hub and overview().style.minimal_width == 560
end

local function after_hub()
  return active() and player.controller_type == defines.controllers.remote and player.surface == platform.surface
end

local function open_amount()
  click('shm_ol_v2_quota_' .. platform.index .. '_' .. assignment .. '_1__slot_1')
end

local function amount_active()
  return owner(player.gui.screen.shm_ol_amount)
end

local function amount_closed()
  return not player.gui.screen.shm_ol_amount and active()
end

local steps = {
  {name = 'overview-escape', key = 'Escape', prepare = show_in_remote, ready = active, done = closed_in_remote},
  {name = 'leave-after-escape', key = 'Escape', ready = closed_in_remote, done = back_in_character},
  {name = 'overview-e', key = 'e', prepare = show_in_remote, ready = active, done = closed_in_remote},
  {name = 'leave-after-e', key = 'Escape', ready = closed_in_remote, done = back_in_character},
  {name = 'assignment-name', key = 'e', prepare = function()
    show()
    overview().children[1].children[1].style.font_color = {r = 1, g = 1, b = 1}
    click('shm_ol_row_toggle')
    local suffix = '_' .. platform.index .. '_' .. assignment
    click('shm_ol_assignment_pencil' .. suffix)
    name_field = assert(find(overview(), 'shm_ol_assignment_edit' .. suffix))
    name_field.style.font_color = MARK_COLOR
  end, ready = function() return active() and name_field.text == 'Cargo' end, done = function()
    return active() and name_field.valid and name_field.text:find('e', 1, true) ~= nil
  end},
  {name = 'group-name', key = 'e', prepare = function()
    name_field.style.font_color = {r = 0, g = 0, b = 0}
    remote.call(ADAPTER, 'debug_group', player.index, platform.index, assignment, 1, 'Stock', false)
    click('shm_ol_v2_block_pencil_' .. platform.index .. '_' .. assignment .. '_1')
  end, ready = function()
    local group = player.gui.screen.shm_ol_group
    group.shm_ol_group_name.style.font_color = MARK_COLOR
    return owner(group) and group.shm_ol_group_name.text == 'Stock'
  end, done = function()
    local group = player.gui.screen.shm_ol_group
    return owner(group) and group.shm_ol_group_name.text:find('e', 1, true) ~= nil and overview().visible
  end},
  {name = 'group-escape', key = 'Escape', ready = function() return owner(player.gui.screen.shm_ol_group) end,
    done = function() return not player.gui.screen.shm_ol_group and active() end},
  {name = 'amount-e', key = 'e', prepare = open_amount, ready = amount_active, done = amount_closed},
  {name = 'amount-confirm', key = 'Return', prepare = open_amount, ready = amount_active, done = amount_closed},
  {name = 'hub-from-row', key = 'Escape', prepare = function() click('shm_ol_row_name') end,
    ready = beside_hub, done = after_hub},
  {name = 'overview-beside-hub', key = 'e', prepare = open_hub_first, ready = beside_hub, done = after_hub},
  {name = 'overview-after-hub', key = 'Escape', ready = active, done = function()
    return not overview().visible and no_gui() and player.controller_type == defines.controllers.remote
      and player.surface == platform.surface
  end},
  {name = 'ordinary-inventory', key = 'e', prepare = function()
    player.set_controller{type = defines.controllers.remote, surface = player.physical_surface, position = player.physical_position}
    player.exit_remote_view()
  end, ready = function() return not overview().visible and player.controller_type == defines.controllers.character end,
    done = function() return not overview().visible and player.opened_gui_type == defines.gui_type.controller end},
  {name = 'ordinary-close-inventory', key = 'e', done = function() return not overview().visible and no_gui() end},
}

local seed_unbound_save
if options.restore then
  local loaded, configured, joined = false, false, false
  local old, old_index, destroyed_at, controller, surface
  script.on_load(function() loaded = true end)
  script.on_configuration_changed(function() configured = true end)
  script.on_event(defines.events.on_player_joined_game, function() joined = true end)

  local function check_load(phase)
    assert(overview() and overview().visible, 'The input save must have a visible overview')
    local detail = phase .. ' first tick=' .. game.tick .. ' version=' .. script.active_mods['shm-orbital-logistics']
      .. ' loaded=' .. tostring(loaded) .. ' configured=' .. tostring(configured) .. ' joined=' .. tostring(joined)
      .. ' native owner=' .. tostring(active())
    log('OVERVIEW_RESTORE ' .. detail)
    assert(loaded and not game.is_multiplayer() and not joined, 'Expected a cold SP load without a join: ' .. detail)
    assert(active(), 'The visible legacy overview has no keyboard focus: ' .. detail)
  end

  local seeding, seed_tick
  seed_unbound_save = function()
    if seeding == nil then seeding = storage.overview_close_seed ~= options.run_id end
    if not seeding then return false end
    if not seed_tick then
      check_load('archive')
      remote.call(ADAPTER, 'debug_seed_unbound_overview', player.index)
      seed_tick = game.tick
    elseif game.tick == seed_tick + 65 then
      assert(overview().visible and no_gui(), 'Expected a visible unbound overview after a full refresh interval')
      storage.overview_close_seed = options.run_id
      log('OVERVIEW_SEED ' .. options.run_id .. ' visible without native owner')
      game.auto_save('overview-unbound')
    end
    return true
  end

  local function destroy(frame)
    assert(frame and frame.valid and frame.get_mod() == 'shm-orbital-logistics', 'Missing production frame')
    old, old_index, destroyed_at = frame, frame.index, game.tick
    log('OVERVIEW_RESTORE destroying ' .. frame.name .. ' #' .. old_index .. ' at ' .. game.tick
      .. ', native owner=' .. tostring(player.opened == frame))
    frame.destroy()
    assert(not old.valid)
  end

  local function replacement(name)
    local frame = player.gui.screen[name]
    if not (old and not old.valid and frame and frame.valid and frame ~= old) then return false end
    log('OVERVIEW_RESTORE rebuilt ' .. name .. ' #' .. old_index .. ' -> #' .. frame.index .. ' at ' .. game.tick
      .. ', native owner=' .. tostring(player.opened == frame))
    return frame.visible
  end

  local function overview_closed()
    return not overview().visible and no_gui() and player.controller_type == controller and player.surface == surface
  end

  steps = {
    {name = 'legacy-overview', key = 'Escape', prepare = function()
      check_load('unbound save')
      assert(not configured, 'The unbound save changed configuration before the focus check')
      controller, surface = player.controller_type, player.surface
      overview().children[1].children[1].style.font_color = MARK_COLOR
    end, ready = active, done = overview_closed},
    {name = 'rebuilt-overview', key = 'e', prepare = function()
      seed()
      show()
      remote.call(ADAPTER, 'debug_stock_widgets', player.index, platform.index, assignment)
      destroy(overview())
    end, wait = function() return replacement('shm_ol_overview') end, ready = active, done = overview_closed},
    {name = 'rebuilt-group', key = 'Escape', prepare = function()
      show()
      click('shm_ol_v2_block_pencil_' .. platform.index .. '_' .. assignment .. '_1')
      old = nil
    end, wait = function()
      local group = player.gui.screen.shm_ol_group
      if not old and owner(group) then destroy(group) end
      return replacement('shm_ol_group')
    end, ready = function() return owner(player.gui.screen.shm_ol_group) end,
      done = function() return not player.gui.screen.shm_ol_group and active() end},
    {name = 'rebuilt-amount', key = 'e', prepare = function()
      open_amount()
      destroy(player.gui.screen.shm_ol_amount)
    end, wait = function() return replacement('shm_ol_amount') end, ready = amount_active, done = amount_closed},
    {name = 'hub-during-rebuild', key = 'Escape', prepare = function()
      local hub = platform.hub
      player.set_controller{type = defines.controllers.remote, surface = hub.surface, position = hub.position}
      player.opened = hub
      assert(player.opened == hub)
      destroy(overview())
    end, wait = function() return replacement('shm_ol_overview') end, ready = beside_hub, done = after_hub},
    {name = 'closed-stays-closed', key = 'e', prepare = function()
      remote.call(ADAPTER, 'debug_modal_open', player.index, false)
      assert(not overview().visible)
      destroy(overview())
      player.set_controller{type = defines.controllers.remote, surface = player.physical_surface, position = player.physical_position}
      player.exit_remote_view()
    end, wait = function() return game.tick > destroyed_at + 60 end,
      ready = function() return not overview() and no_gui() end,
      done = function() return not overview() and player.opened_gui_type == defines.gui_type.controller end},
    {name = 'close-normal-inventory', key = 'e', done = function() return not overview() and no_gui() end},
  }
end

script.on_event(defines.events.on_tick, function()
  if not player then
    if options.restore then
      player = assert(game.get_player(1), 'Missing saved player')
    else
      player = game.connected_players[1]
      if not player then return end
      seed()
    end
  end
  if seed_unbound_save and seed_unbound_save() then return end
  local step = steps[step_index]
  if not step then
    if not requested_at then
      mark('ordinary-menu Escape')
      requested_at = game.tick
    end
    return
  end
  if not prepared_at then
    if step.prepare then step.prepare() end
    prepared_at = game.tick
  elseif not requested_at and game.tick >= prepared_at + 3 then
    if step.wait and not step.wait() then
      assert(game.tick - prepared_at < 180, 'No native frame recovery before ' .. step.name)
      return
    end
    assert(not step.ready or step.ready(), 'Wrong active GUI before ' .. step.name)
    mark(step.name .. ' ' .. step.key)
    requested_at = game.tick
  elseif requested_at and step.done() then
    mark('passed ' .. step.name)
    step_index, prepared_at, requested_at = step_index + 1, nil, nil
  elseif requested_at and game.tick - requested_at > 600 then
    error('No expected effect of ' .. step.name .. ': opened_gui_type=' .. tostring(player.opened_gui_type)
      .. ', controller=' .. player.controller_type .. ', overview visible=' .. tostring(overview().visible)
      .. ', assignment name field=' .. tostring(name_field and name_field.valid and name_field.text))
  end
end)
