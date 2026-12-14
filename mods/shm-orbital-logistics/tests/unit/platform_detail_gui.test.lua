local gui = require('gui-engine.init')
local fake = require('gui-engine.tests.unit.support.fake_adapter')
local model = require('src.gui.model')
local detail_model = require('src.gui.modal.shared.detail_model')
local apply = require('src.gui.modal.shared.apply')
local pipette = require('src.gui.modal.shared.pipette')
local PlatformDetail = require('src.gui.modal.feat.platform_detail_gui')

local function assignment(id, kind)
  local name = 'Order ' .. id
  return {
    index = id, kind = kind or 'reserve', name = name, caption = name, tooltip = name .. ' tooltip',
    status_caption = 'Ready', status_icon = '', incoming = 0, intake_open = true,
    blocks = { { index = 1, active = true, items = {}, live = {} } },
  }
end

local function find(node, name)
  if node.name == name then return node end
  for _, child in ipairs(node.children) do
    local found = find(child, name)
    if found then return found end
  end
end

local function assert_iron_tooltip(slot, title, stored, incoming, planet)
  assert_eq(slot.tooltip, {
    '', '[img=item/iron-plate] ', title, '\n',
    { 'description.logistic-request-tooltip-satisfaction' }, { 'colon' }, ' ' .. stored .. '\n',
    { 'entity-status.on-the-way' }, { 'colon' }, ' ' .. incoming .. '\n',
    { 'description.logistic-request-tooltip-on-planet' }, { 'colon' }, ' ' .. planet .. '\n',
    { 'shm-orbital-logistics.board-slot-tooltip' },
  })
  assert_eq({ slot.elem_tooltip.type, slot.elem_tooltip.name }, { 'item', 'iron-plate' })
end

local function picker_at(view, board, pos)
  local found
  local function walk(node)
    if type(node.name) == 'string' and string.match(node.name, '^' .. board .. '__slot_' .. pos .. '_%d+$') then found = node end
    for _, child in ipairs(node.children) do walk(child) end
  end
  walk(view:find(board))
  return found
end

local function text_writes(element)
  local stored, count = { text = element.text }, 0
  rawset(element, 'text', nil)
  setmetatable(element, {
    __index = stored,
    __newindex = function(_, key, item)
      if key == 'text' then count = count + 1 end
      stored[key] = item
    end,
  })
  return function() return count end
end

local function mount_editor(engine, host)
  engine:mount(host, PlatformDetail.name, {
    key = 'editor',
    props = {
      platform_index = 7, force_name = 'crew', width = 900,
      rows = model.detail_ref('crew', 7, 'list'), warnings = model.detail_ref('crew', 7, 'warnings'),
    },
  })
end

local function editor(rows, warnings)
  local adapter, host = fake.new()
  local create = adapter.create
  function adapter.create(parent, options)
    for _, child in ipairs(parent.children) do
      assert(child.name ~= options.name, 'Duplicate native name: ' .. options.name)
    end
    return create(parent, options)
  end
  local engine = gui.new(gui.create_state(), {}, adapter)
  local detail_path = model.row_ref('crew', 7, 'detail').path
  local view = { engine = engine, adapter = adapter }
  function view:find(name)
    return find(host, name)
  end
  function view:send(name, event, fields)
    local input = fields or {}
    input.element = assert(self:find(name), 'Missing control: ' .. name)
    input.player_index = 1
    assert_true(engine:dispatch(event or 'on_gui_click', input))
  end
  function view:rows(updated)
    return engine.store:set(detail_path, detail_model.project(updated, warnings or {}))
  end
  view:rows(rows)
  mount_editor(engine, host)
  return view
end

local function with_commands(commands, run)
  local saved_game, saved_defines = game, defines
  local player = { index = 1, cursor_stack = { valid_for_read = false } }
  game = { get_player = function(index) assert_eq(index, 1); return player end }
  defines = { mouse_button_type = { left = 1, right = 2 } }
  local saved = {}
  for name, action in pairs(commands) do
    saved[name] = apply[name]
    apply[name] = action
  end
  local ok, err = pcall(run, player)
  for name in pairs(commands) do apply[name] = saved[name] end
  game, defines = saved_game, saved_defines
  if not ok then error(err, 0) end
end

describe('Orbital assignment editor', function()
  it('mounts only the open row mode and retains the native textfield through typing without rewriting it, refresh and reorder', function()
    local first, other = assignment(3), assignment(42, 'depot')
    local view = editor({ first, other })
    local field_name = 'shm_ol_assignment_edit_7_42'
    local pencil, kind = 'shm_ol_assignment_pencil_7_42', 'shm_ol_assignment_kind_7_42'
    local name, strip = 'shm_ol_assignment_name_7_42', 'shm_ol_assignment_kinds_7_42'
    local patches, focused = {}, nil
    with_commands({
      focus = function(player, target) assert_eq(player, 1); focused = target end,
      assignment_patch = function(player, platform, id, patch)
        assert_eq({ player.index, platform, id }, { 1, 7, 42 })
        patches[#patches + 1] = patch
        if patch.name then other.name, other.caption = patch.name, patch.name end
        if patch.kind then other.kind = patch.kind end
        view:rows({ first, other })
      end,
    }, function()
      assert_nil(view:find(field_name))
      assert_nil(view:find(strip))
      local pencil_element = view:find(pencil)
      view:send(pencil)
      local field = view:find(field_name)
      assert_eq(focused, field_name)
      assert_nil(view:find(name))
      assert_nil(view:find(strip))
      assert_true(view:find(pencil) == pencil_element)
      local writes = text_writes(field)
      field.text = 'New name'
      local typed = writes()
      view:send(field_name, 'on_gui_text_changed')
      assert_eq(patches, { { name = 'New name' } })
      assert_eq(writes(), typed, 'typing must not rewrite the name field: a script write moves the caret to the end')
      other.name, other.caption = 'External edit', 'External edit'
      view:rows({ other, first })
      assert_true(view:find(field_name) == field)
      assert_eq(field.text, 'External edit')
      assert_eq(writes(), typed + 1, 'an external rename must reach the name field')
      view:send(field_name, 'on_gui_confirmed')
      assert_eq(#patches, 1)
      assert_nil(view:find(field_name))
      assert_eq(view:find(name).caption, 'External edit')
      view:send(kind)
      assert_nil(view:find(field_name))
      assert_true(view:find('shm_ol_assignment_pick_7_42_depot').toggled)
      view:send('shm_ol_assignment_pick_7_42_transport')
      assert_eq(patches[2], { kind = 'transport' })
      assert_nil(view:find(strip))
    end)
  end)

  it('selects the returned assignment ID only on success and falls back when the selected row disappears', function()
    local first, last, added = assignment(2), assignment(80), assignment(17)
    local view = editor({ first, last })
    local _, other_host = fake.new(2)
    mount_editor(view.engine, other_host)
    local create = false
    with_commands({
      assignment_add = function(player, platform)
        assert_eq({ player.index, platform }, { 1, 7 })
        if create then
          view:rows({ first, added, last })
          return 17
        end
      end,
    }, function()
      view:send('shm_ol_assignment_kind_7_80')
      view:send('shm_ol_assignment_add_7')
      assert_true(view:find('shm_ol_assignment_kind_7_80').toggled)
      create = true
      view:send('shm_ol_assignment_add_7')
      assert_true(view:find('shm_ol_assignment_name_7_17').toggled)
      assert_nil(view:find('shm_ol_assignment_kinds_7_80'))
      assert_true(view:find('shm_ol_v2_group_add_7_17') ~= nil)
      assert_true(find(other_host, 'shm_ol_assignment_name_7_2').toggled)
      view:rows({ first, last })
      assert_true(view:find('shm_ol_assignment_name_7_2').toggled)
      assert_nil(view:find('shm_ol_v2_group_add_7_17'))
    end)
  end)

  it('skips an unselected stock change, shows it on selection and updates a planet-only change in the same slot', function()
    local first, other = assignment(3), assignment(42)
    local title = { 'item-name.iron-plate' }
    local live = { label = title, stored = 10, incoming = 12300, on_planet = 1000000 }
    other.blocks[1].items = { { name = 'iron-plate', pos = 1, min = 50 } }
    other.blocks[1].live['iron-plate|normal'] = live
    local view = editor({ first, other })
    local slot = 'shm_ol_v2_quota_7_42_1__slot_1'
    assert_true(view:find('shm_ol_assignment_name_7_3').toggled)
    assert_nil(view:find(slot))

    local function renders()
      local counts = {}
      for id, record in pairs(view.engine.state.instances) do counts[id] = record.renders end
      return counts
    end
    local before, creates = renders(), view.adapter.creates
    live.stored = 1500
    assert_true(view:rows({ first, other }))
    assert_eq(renders(), before)
    assert_eq(view.adapter.creates, creates)

    view:send('shm_ol_assignment_name_7_42')
    local shown = view:find(slot)
    assert_iron_tooltip(shown, title, '1.5k', '12.3k', '1.0M')
    live.on_planet = nil
    assert_true(view:rows({ first, other }))
    assert_true(view:find(slot) == shown)
    assert_iron_tooltip(shown, title, '1.5k', '12.3k', '—')
  end)

  it('uses the place presentation in the assignment and sends the chosen places, supply and false proxy', function()
    local row = assignment(5, 'depot')
    row.from_names = { 'lost', 'nauvis' }
    row.place_options = { nauvis = { sprite = 'space-location/nauvis', label = { 'custom.label' } } }
    row.proxy = true
    local view = editor({ row })
    local picker = 'shm_ol_v2_from_7_5'
    local planet = view:find(picker .. '__nauvis')
    assert_eq({ planet.sprite, planet.tooltip[2] }, { 'space-location/nauvis', { 'custom.label' } })
    assert_eq(view:find(picker .. '__lost').sprite, 'utility/questionmark')
    local patches = {}
    with_commands({
      assignment_patch = function(player, platform, id, patch)
        assert_eq({ player.index, platform, id }, { 1, 7, 5 })
        patches[#patches + 1] = patch
        if patch.from then row.from_names = { 'nauvis' } end
        if patch.supply then row.supply = patch.supply end
        if patch.proxy ~= nil then row.proxy = patch.proxy end
        view:rows({ row })
      end,
    }, function()
      view:send(picker .. '__lost', 'on_gui_click', { button = 2 })
      assert_true(planet == view:find(picker .. '__nauvis'))
      view:send('shm_ol_v2_supply_7_5__2', 'on_gui_checked_state_changed')
      local proxy = 'shm_ol_v2_proxy_7_5'
      view:find(proxy).state = false
      view:send(proxy, 'on_gui_checked_state_changed')
      assert_eq(patches, { { from = { nauvis = true } }, { supply = 'planet' }, { proxy = false } })
      assert_false(view:find('shm_ol_v2_supply_7_5__1').state)
      assert_true(view:find('shm_ol_v2_supply_7_5__2').state)
    end)
  end)

  it('replaces only the targeted empty picker on refused and accepted picks and keeps the click anchor', function()
    local row = assignment(42)
    local view = editor({ row })
    local prefix = 'shm_ol_v2_quota_7_42_1__slot_'
    local first, target, third = view:find(prefix .. '1_0'), view:find(prefix .. '2_0'), view:find(prefix .. '3_0')
    local picks, cursor = {}, { x = 340, y = 55 }
    with_commands({
      board_pick = function(player, platform, id, block, name, quality, pos, anchor)
        picks[#picks + 1] = { player.index, platform, id, block, name, quality, pos, anchor }
        if name == 'copper-plate' then
          row.blocks[block].items = { { name = name, quality = quality, pos = pos, min = 0 } }
          view:rows({ row })
        end
      end,
    }, function(player)
      local before = view.adapter.creates
      view:send(target.name, 'on_gui_click', { button = 1, cursor_display_location = cursor })
      target.elem_value = { name = 'iron-plate', quality = 'rare' }
      view:send(target.name, 'on_gui_elem_changed')
      assert_eq(picks[1], { 1, 7, 42, 1, 'iron-plate', 'rare', 2, cursor })
      assert_false(target.valid)
      local replacement = view:find(prefix .. '2_1')
      assert_true(replacement ~= nil)
      assert_true(view:find(first.name) == first and view:find(third.name) == third)
      assert_eq(view.adapter.creates - before, 1)
      player.cursor_stack = { valid_for_read = true, name = 'copper-plate', quality = { name = 'normal' } }
      view:send(first.name, 'on_gui_click', { button = 1, cursor_display_location = cursor })
      assert_eq(picks[2], { 1, 7, 42, 1, 'copper-plate', 'normal', 1, cursor })
      assert_eq(view:find(prefix .. '1').sprite, 'item/copper-plate')
      assert_true(view:find(replacement.name) == replacement)
      assert_true(view:find(third.name) == third)
      assert_eq(view.adapter.creates - before, 3)
    end)
  end)

  it('picks the pair held as an item ghost in the remote view into the targeted empty picker', function()
    local view = editor({ assignment(9) })
    local board = 'shm_ol_v2_quota_7_9_1'
    local before = picker_at(view, board, 2)
    local picks, cursor = {}, { x = 340, y = 55 }
    with_commands({
      board_pick = function(player, platform, id, block, name, quality, pos, anchor)
        picks[#picks + 1] = { player.index, platform, id, block, name, quality, pos, anchor }
      end,
    }, function(player)
      defines.controllers = { character = 1, remote = 7 }
      player.controller_type = defines.controllers.remote
      view:send(before.name, 'on_gui_click', { button = 1, cursor_display_location = cursor })
      assert_eq(picks, {}, 'an empty hand only arms the picker')
      assert_true(picker_at(view, board, 2) == before)
      player.cursor_ghost = { name = { name = 'iron-plate' }, quality = { name = 'epic' } }
      view:send(before.name, 'on_gui_click', { button = 1, cursor_display_location = cursor })
      assert_eq(picks[1], { 1, 7, 9, 1, 'iron-plate', 'epic', 2, cursor })
      assert_false(before.valid)
      local replacement = picker_at(view, board, 2)
      assert_true(replacement ~= nil and replacement ~= before)
      assert_eq(player.cursor_ghost.name.name, 'iron-plate', 'the pick leaves the ghost in the hand')
    end)
  end)

  it('inserts the own ghost in the character view and leaves a foreign ghost alone', function()
    local view = editor({ assignment(11) })
    local board = 'shm_ol_v2_quota_7_11_1'
    local before = picker_at(view, board, 2)
    local picks, cursor = {}, { x = 340, y = 55 }
    local saved_log, saved_prototypes = log, prototypes
    log, prototypes = function() end, { item = { ['iron-plate'] = { name = 'iron-plate' } } }
    local ok, err = pcall(with_commands, {
      board_pick = function(player, platform, id, block, name, quality, pos, anchor)
        picks[#picks + 1] = { player.index, platform, id, block, name, quality, pos, anchor }
      end,
    }, function(player)
      defines.controllers = { character = 1, remote = 7 }
      player.controller_type = defines.controllers.character
      player.is_cursor_empty = function() return player.cursor_ghost == nil end
      player.pipette = function(prototype, quality, allow_ghost)
        player.cursor_ghost = { name = prototype, quality = { name = quality } }
        return true
      end
      player.cursor_ghost = { name = { name = 'pump' }, quality = { name = 'normal' } }
      view:send(before.name, 'on_gui_click', { button = 1, cursor_display_location = cursor })
      assert_eq(picks, {}, 'a foreign ghost, for example from the pipette of the game, is not inserted in the character view')
      assert_true(picker_at(view, board, 2) == before)
      player.cursor_ghost = nil
      player.controller_type = defines.controllers.remote
      pipette.defer(player.index, 'iron-plate', 'epic')
      player.controller_type = defines.controllers.character
      view:send(before.name, 'on_gui_click', { button = 1, cursor_display_location = cursor })
      assert_eq(picks[1], { 1, 7, 11, 1, 'iron-plate', 'epic', 2, cursor })
      assert_false(before.valid)
      assert_true(pipette.release(player))
    end)
    log, prototypes = saved_log, saved_prototypes
    if not ok then error(err, 0) end
  end)

  it('sends the displayed slot and expected pair from the inactive hit target without rewriting the board', function()
    local row = assignment(3)
    row.blocks[2] = { index = 2, active = false, items = { { pos = 4, name = 'iron-plate', quality = 'rare', min = 5 } },
      live = { ['iron-plate|rare'] = { stored = 7, incoming = 3 } } }
    local view = editor({ row })
    local prefix = 'shm_ol_v2_quota_7_3_2'
    local slot = view:find(prefix .. '__slot_4')
    local overlay = view:find(prefix .. '__hit_4')
    row.blocks[2].items[1].min = 15
    view:rows({ row })
    assert_eq(view:find(prefix .. '__count_4').caption, '15')
    assert_true(view:find(slot.name) == slot and view:find(overlay.name) == overlay)
    assert_false(slot.enabled)
    assert_true(overlay.raise_hover_events)
    assert_iron_tooltip(overlay, '[item=iron-plate,quality=rare]', '7', '3', '—')
    assert_eq(slot.tooltip, overlay.tooltip)
    assert_eq(slot.elem_tooltip, overlay.elem_tooltip)
    local removed, opened
    with_commands({
      board_remove = function(player, platform, id, block, pos, name, quality)
        removed = { player.index, platform, id, block, pos, name, quality }
      end,
      open_amount = function(player, platform, id, block, pos, anchor, name, quality)
        opened = { player.index, platform, id, block, pos, anchor, name, quality }
      end,
    }, function()
      local anchor = { x = 70, y = 81 }
      view:send(overlay.name, 'on_gui_click', { button = 1, cursor_display_location = anchor })
      assert_eq(opened, { 1, 7, 3, 2, 4, anchor, 'iron-plate', 'rare' })
      view:send(overlay.name, 'on_gui_click', { button = 2 })
      assert_eq(removed, { 1, 7, 3, 2, 4, 'iron-plate', 'rare' })
    end)
  end)

  it('binds availability at the board and applies force filter versions in place, including the first version zero', function()
    local row = assignment(2)
    local view = editor({ row })
    local name = 'shm_ol_v2_quota_7_2_1__slot_1_0'
    local slot = view:find(name)
    assert_eq(slot.elem_filters, {})
    row.force_name = 'crew'
    view:rows({ row })
    local renders, board_id = {}, nil
    for id, record in pairs(view.engine.state.instances) do
      if record.type == 'AssignmentBoard' then board_id = id else renders[id] = record.renders end
    end
    local filters = { { filter = 'name', name = { 'iron-plate' } } }
    view.engine.store:set({ 'catalogs', 'crew' }, { filters = filters, version = 0 })
    assert_eq(slot.elem_filters, filters)
    filters[1].name[2] = 'copper-plate'
    view.engine.store:set({ 'catalogs', 'crew' }, { filters = filters, version = 1 })
    assert_true(view:find(name) == slot)
    assert_eq(slot.elem_filters, filters)
    for id, count in pairs(renders) do
      assert_eq(view.engine.state.instances[id].renders, count, view.engine.state.instances[id].type)
    end
    local get = view.engine.store.get
    local reads = 0
    function view.engine.store:get(path)
      if path[1] == 'catalogs' and path[3] == 'filters' then reads = reads + 1 end
      return get(self, path)
    end
    view.engine:refresh()
    view.engine:context(assert(board_id)):set('pressed', { pos = 1 })
    assert_eq(reads, 0, 'Unchanged catalog content must not be copied on cache checks or a board render')
  end)

  it('keeps warning names unique while the first assignment notice changes', function()
    local row = assignment(2)
    local first = { kind = 'duplicate', item = 'iron-plate', quality = 'normal', other_caption = 'Iron' }
    local second = { kind = 'duplicate', item = 'iron-plate', quality = 'rare', other_caption = 'Rare iron' }
    row.notices = { second }
    local view = editor({ row }, { { name = 'alert', caption = 'One' }, { name = 'alert', caption = 'Two' } })
    assert_eq(view:find('alert').caption, 'One')
    assert_eq(view:find('alert_2').caption, 'Two')
    local notice = 'shm_ol_assignment_notice'
    assert_eq(view:find(notice).caption[2][3], 'Rare iron')
    row.notices = { first, second }
    view:rows({ row })
    assert_eq(view:find(notice).caption[2][3], 'Iron')
    assert_eq(view:find(notice .. '_duplicate-iron-plate|rare').caption[2][3], 'Rare iron')
    row.notices = { second }
    view:rows({ row })
    assert_eq(view:find(notice).caption[2][3], 'Rare iron')
  end)

  it('gives every assignment row a tooltip that names the assignment and its kind, never a section', function()
    local kinds = { 'reserve', 'transport', 'depot' }
    local filters = {}
    for id, kind in ipairs(kinds) do
      filters[id] = { id = id, kind = kind, name = 'Order ' .. id, from = {}, to = {}, items = {}, blocks = {} }
    end
    storage = { v2 = { [7] = { next_id = 4, filters = filters } } }
    local rows = detail_model.build({ index = 7, force = { name = 'crew' } }, { location = nil, contents = {}, incoming = {} })
    local tooltips = {}
    for id, kind in ipairs(kinds) do
      tooltips[id] = { 'shm-orbital-logistics.assignment-tooltip-' .. kind, { 'shm-orbital-logistics.kind-' .. kind } }
      assert_eq(rows.assignments[id].tooltip, tooltips[id])
      assert_eq(rows.list[id].tooltip, tooltips[id])
    end
    storage = nil
  end)

  it('titles a block that lost its group as unassigned in the plain colour with its flag and board once the mod recovered it', function()
    local filters = require('prototypes.filters')
    local saved_prototypes = prototypes
    prototypes = { item = {} }
    local function registered(block)
      storage = { v2 = { [7] = { next_id = 4, filters = { [3] = { id = 3, kind = 'reserve', name = 'Order', from = {}, to = {},
        items = {}, duplicates = {}, blocks = { block } } } } } }
    end
    local platform = { index = 7, force = { name = 'crew', get_logistic_groups = function() return {} end, get_logistic_group = function() return nil end } }
    local function rows()
      return detail_model.build(platform, { location = nil, contents = {}, incoming = {} }).assignments[3]
    end
    registered({ active = false, group = 'Gone', snapshot = { { name = 'iron-plate', quality = 'normal', min = 50, pos = 4 } }, token = 1 })
    local gone = rows()
    local gone_view = editor({ gone })
    local gone_label = gone_view:find('shm_ol_v2_block_name_7_3_1')
    local lost = { gone.blocks[1].group, gone.blocks[1].missing, gone.blocks[1].items, gone_label.caption, gone_label.style.font_color,
      gone_view:find('shm_ol_v2_block_active_7_3_1').state, gone_view:find('shm_ol_v2_quota_7_3_1__slot_4') }
    local recovered, again = filters.recover(platform), filters.recover(platform)
    local back = rows()
    local kept_view = editor({ back })
    local kept_label = kept_view:find('shm_ol_v2_block_name_7_3_1')
    local slot = kept_view:find('shm_ol_v2_quota_7_3_1__slot_4')
    local kept = { recovered, again, back.blocks[1].group, back.blocks[1].missing, back.blocks[1].active, back.blocks[1].items,
      kept_label.caption, kept_label.style.font_color, kept_view:find('shm_ol_v2_block_active_7_3_1').state, slot.sprite, slot.enabled,
      kept_view:find('shm_ol_v2_quota_7_3_1__count_4').caption }
    storage, prototypes = nil, saved_prototypes
    assert_eq(lost, { 'Gone', true, {}, { 'shm-orbital-logistics.block-missing' }, { 1, 0.3, 0.3 }, false, nil })
    assert_eq(kept, { true, false, nil, false, false, { { name = 'iron-plate', quality = 'normal', min = 50, pos = 4 } },
      { 'shm-orbital-logistics.block-unassigned' }, nil, false, 'item/iron-plate', false, '50' })
  end)
end)
