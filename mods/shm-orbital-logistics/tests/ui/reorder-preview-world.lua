local ADAPTER = 'shm-orbital-ui-tests'
local OWNER = 'shm-orbital-logistics'
local SELECTED = 2
local options = require('run-options')
local support = require('__shm-orbital-logistics__/tests/e2e/support/reorder')
local last_press, last_click = {}, ''
local presses = 0
local writes, clears = 0, 0
local read_tick, requested, reached
local idle_samples = {}
local hovered, hover_events = nil, 0

local function find(node, name)
  if node.name == name then return node end
  for _, child in ipairs(node.children) do
    local found = find(child, name)
    if found then return found end
  end
end

local function linked(hub, name, entries)
  local sections = hub.get_logistic_sections()
  local section = assert(sections.add_section(name))
  for _, entry in ipairs(entries) do
    section.set_slot(entry[1], {value = {type = 'item', name = entry[2], quality = entry[3], comparator = '='}, min = entry[4]})
  end
  assert(sections.remove_section(section.index))
  assert(hub.force.get_logistic_group(name))
  return name
end

local function seed(player)
  assert(not game.simulation and not game.is_multiplayer())
  player.force.research_all_technologies()
  local platform = assert(player.force.create_space_platform{
    name = 'Drag acceptance', planet = 'nauvis', starter_pack = 'space-platform-starter-pack',
  })
  platform.apply_starter_pack()
  platform.paused = true
  local hub = platform.hub
  hub.request_missing_construction_materials = false
  storage.player, storage.platform = player.index, platform.index
  for i = 1, options.parked do
    local parked = assert(player.force.create_space_platform{
      name = 'Parked ' .. i, planet = 'nauvis', starter_pack = 'space-platform-starter-pack',
    })
    parked.apply_starter_pack()
    parked.paused = true
    parked.hub.request_missing_construction_materials = false
  end
  for id, name in ipairs({'[color=#00ffff]Atlas[/color]', '[color=#ff00ff]Borealis long freight assignment[/color]', 'Cygnus'}) do
    assert(remote.call(ADAPTER, 'debug_assignment_add', player.index, platform.index) == id)
    remote.call(ADAPTER, 'debug_assignment', player.index, platform.index, {id = id, name = name})
  end
  local blocks = {}
  for i = 1, 8 do blocks[i] = {active = true, items = {}} end
  blocks[3].group = linked(hub, '[color=#3188ff]A inbound supplies[/color]', {{1, 'iron-plate', 'normal', 33}})
  blocks[4] = {active = false, group = linked(hub, '[color=#45ff83]B construction stock for the outer planets[/color]', {
    {1, 'steel-plate', 'uncommon', 71}, {11, 'copper-cable', 'rare', 19},
  })}
  blocks[5].group = linked(hub, '[color=#ff7143]C other cargo[/color]', {{1, 'stone', 'normal', 55}})
  remote.call(ADAPTER, 'debug_assignment', player.index, platform.index, {id = SELECTED, from = {nauvis = true}, blocks = blocks})
  remote.call(ADAPTER, 'debug_slot_writes', hub.unit_number)
  remote.call(ADAPTER, 'debug_reorder_profile', options.negative, options.scale, options.parked)
  remote.call(ADAPTER, 'debug_reorder_probe', player.index, 'start')
  log('REORDER_ACCEPT ready')
end

local function layers(player, frame)
  local names, visible = {}, {}
  for _, child in ipairs(player.gui.screen.children) do
    if child ~= frame and child.get_mod() == OWNER and child.name ~= 'shm_ol_group' and child.name ~= 'shm_ol_amount' then
      names[#names + 1] = child.name
      if child.visible then visible[#visible + 1] = child.name end
    end
  end
  table.sort(names)
  table.sort(visible)
  return table.concat(names, ','), table.concat(visible, ',')
end

local function native_hover(frame)
  local node = hovered
  if not (node and node.valid and frame and frame.visible) then return '', '', 0 end
  local name, row = node.name, nil
  while node and node ~= frame do
    local tags = node.tags
    if not row and tags.reorder_kind and not tags.reorder_grip then row = tags end
    node = node.parent
  end
  if node == frame and row then return name, row.reorder_kind, row.block or row.assignment end
  return name, '', 0
end

local function state(player)
  local index = storage.platform
  local orders = remote.call(ADAPTER, 'debug_reorder_orders', player.index, index, SELECTED)
  local probe = remote.call(ADAPTER, 'debug_reorder_probe', player.index)
  local count = remote.call(ADAPTER, 'debug_overview_counts', player.index)
  local frame = player.gui.screen.shm_ol_overview
  local hover_name, hover_kind, hover_id = native_hover(frame)
  local names, visible = layers(player, frame)
  local passive = player.gui.screen.shm_ol_reorder_preview
  local receiver = player.gui.screen.shm_ol_reorder_receiver
  local card = passive and passive.visible and find(passive, 'shm_ol_reorder_floating')
  local suffix = '_' .. index .. '_' .. SELECTED .. '_4'
  local item = card and find(card, 'shm_ol_v2_quota' .. suffix .. '__slot_1')
  local minimum = item and find(card, 'shm_ol_v2_quota' .. suffix .. '__count_1')
  local selected_copy = card and find(passive, 'shm_ol_assignment_name_' .. index .. '_' .. SELECTED)
  local selected = 0
  if frame then
    for id = 1, 3 do
      local button = find(frame, 'shm_ol_assignment_name_' .. index .. '_' .. id)
      if button and button.toggled then selected = id end
    end
  end
  local hub = player.force.platforms[index].hub
  local w = remote.call(ADAPTER, 'debug_slot_writes', hub.unit_number)
  writes, clears = writes + w.set, clears + w.clear
  local root = frame and frame.location or {x = 0, y = 0}
  return {
    tick = game.tick, scale = player.display_scale, root = root, root_id = frame and frame.index or 0,
    width = frame and frame.style.minimal_width or 0, height = frame and frame.style.minimal_height or 0,
    visible = frame ~= nil and frame.visible, open = orders.open, focused = frame ~= nil and player.opened == frame,
    layers = names, visible_layers = visible, armed = probe.armed, calls = probe.calls, renders = count.renders,
    assignments = orders.assignments, groups = orders.blocks, selected = selected, presses = presses,
    assignment_moves = probe.assignment_moves, group_moves = probe.block_moves, writes = writes, clears = clears, hub = support.hub_state(hub),
    cursor_empty = player.is_cursor_empty(), last_kind = last_press.kind or '', last_id = last_press.id or 0,
    last_target = last_press.name or '', last_point = last_press.point or {x = 0, y = 0}, last_click = last_click,
    bound_press = last_press.bound == true, passive_point = passive and passive.location or {x = 0, y = 0},
    passive_visible = card ~= nil and card ~= false and card.valid, passive_selected = selected_copy and selected_copy.toggled or false,
    receiver = receiver ~= nil and receiver.valid and receiver.visible, passive_children = passive and #passive.children or 0,
    passive_slot = item and minimum and (item.sprite .. '/' .. (item.quality and item.quality.name or 'normal') .. '/' .. minimum.caption) or '',
    group_open = player.gui.screen.shm_ol_group ~= nil and player.opened == player.gui.screen.shm_ol_group,
    configured = storage.expanded == true, saved = storage.held_save ~= nil,
    hover_name = hover_name, hover_kind = hover_kind, hover_id = hover_id, hover_events = hover_events,
  }
end

script.on_event(defines.events.on_gui_hover, function(e)
  if e.player_index == storage.player then
    hovered = e.element
    hover_events = hover_events + 1
  end
end)

script.on_event(defines.events.on_gui_leave, function(e)
  if e.player_index == storage.player and e.element == hovered then
    hovered = nil
    hover_events = hover_events + 1
  end
end)

script.on_event('shm-test-reorder-press', function(e)
  presses = presses + 1
  local element, kind, id = e.element, '', 0
  local name = element and element.valid and element.name or ''
  local bound = element and element.valid and (element.type == 'empty-widget' or element.type == 'flow' or element.type == 'frame')
    and element.drag_target == game.get_player(e.player_index).gui.screen.shm_ol_overview
  while element and element.valid do
    local tags = element.tags
    if tags.reorder_grip then
      kind, id = tags.reorder_kind, tags.block or tags.assignment
      break
    end
    element = element.parent
  end
  last_press = {name = name, kind = kind, id = id, tick = e.tick, point = e.cursor_display_location, bound = bound}
end)

script.on_event(defines.events.on_gui_click, function(e)
  if e.element and e.element.valid then last_click = e.element.name end
end)

script.on_event('shm-test-reorder-scroll', function(e)
  local frame = game.get_player(e.player_index).gui.screen.shm_ol_overview
  local header = assert(find(frame, 'shm_ol_v2_block_' .. storage.platform .. '_' .. SELECTED .. '_3'))
  find(frame, 'shm_ol_modal_scroll').scroll_to_element(header, 'top-third')
end)

script.on_event('shm-test-reorder-top', function(e)
  find(game.get_player(e.player_index).gui.screen.shm_ol_overview, 'shm_ol_modal_scroll').scroll_to_top()
end)

local function schedule(e)
  assert(not requested)
  local player = game.get_player(e.player_index)
  local before = state(player)
  assert(before.visible and before.focused and before.open and not before.armed)
  requested = {kind = e.input_name, home = before.root, layers = before.layers}
end

script.on_event('shm-test-reorder-stale', schedule)
script.on_event('shm-test-reorder-save', schedule)

local function while_held(s)
  if not requested or not s.armed or s.visible or s.visible_layers == '' then return end
  if math.abs(s.root.y - requested.home.y) < 10 then return end
  reached = reached or s.tick
  if s.tick - reached < 24 then return end
  if requested.kind == 'shm-test-reorder-stale' then
    remote.call(ADAPTER, 'debug_assignment_remove', storage.player, storage.platform, 1)
  else
    storage.held_save = {assignments = s.assignments, groups = s.groups, layers = requested.layers,
      selected = SELECTED, preview = s.visible_layers, tick = s.tick, home = requested.home, root = s.root}
    log('REORDER_ACCEPT saving held preview ' .. helpers.table_to_json(storage.held_save))
    game.auto_save('held-preview')
  end
  requested, reached = nil, nil
end

local function cold_load(player)
  local saved = assert(storage.held_save, 'Expected a save written while holding a moving preview')
  if not read_tick then
    read_tick = game.tick
    remote.call(ADAPTER, 'debug_reorder_probe', player.index, 'start')
  end
  if game.tick ~= read_tick and game.tick ~= read_tick + 60 then return end
  local s = state(player)
  log('REORDER_ACCEPT cold ' .. helpers.table_to_json(s))
  assert(s.assignments == saved.assignments and s.groups == saved.groups, 'Loading committed the unfinished drag')
  assert(not s.armed and s.layers == saved.layers and s.visible_layers == '', 'Temporary drag objects survived the cold load')
  assert(not s.receiver and s.passive_children == 0, 'Cold-loaded receiver or an uncleared passive tree')
  assert(s.visible and s.open and s.focused and s.selected == saved.selected, 'The original editor did not recover its owner or selection')
  assert(s.root.x == saved.home.x and s.root.y == saved.home.y, 'The editor kept the moving sensor position')
  assert(s.assignment_moves == 0 and s.group_moves == 0 and s.cursor_empty)
  if game.tick > read_tick then
    local frame = player.gui.screen.shm_ol_overview
    local holder = assert(find(frame, 'shm_ol_v2_block_grip_' .. storage.platform .. '_' .. SELECTED .. '_4'))
    local band = support.hit_band(holder)
    assert(band.valid and band.drag_target == frame, 'The reloaded grip lost its native drag target')
    log('REORDER_ACCEPT cold verified')
    script.finish_test(true)
  end
end

script.on_event(defines.events.on_tick, function(e)
  if script.test_arg == 'held-preview' then
    cold_load(game.get_player(storage.player))
    return
  end
  if not storage.player then
    local player = game.connected_players[1]
    if player then seed(player) end
    return
  end
  if e.tick % 3 ~= 0 then return end
  local player = game.get_player(storage.player)
  local frame = player.gui.screen.shm_ol_overview
  if not storage.expanded and frame and frame.visible and player.opened == frame then
    assert(last_click == 'shm_ol_overview_button', 'Fixture expected a native click on the overview button')
    remote.call(ADAPTER, 'debug_stock_widgets', player.index, storage.platform, SELECTED)
    assert(remote.call(ADAPTER, 'debug_click', player.index, 'shm_ol_assignment_name_' .. storage.platform .. '_' .. SELECTED))
    storage.expanded = true
  end
  local s = state(player)
  local earlier = idle_samples[e.tick - 60]
  idle_samples[e.tick - 60] = nil
  idle_samples[e.tick] = {calls = s.calls, renders = s.renders}
  s.window_ticks = earlier and 60 or 0
  s.idle_calls = earlier and s.calls - earlier.calls or 0
  s.idle_renders = earlier and s.renders - earlier.renders or 0
  while_held(s)
  helpers.write_file('reorder-preview/sample.json', helpers.table_to_json(s), false)
end)
