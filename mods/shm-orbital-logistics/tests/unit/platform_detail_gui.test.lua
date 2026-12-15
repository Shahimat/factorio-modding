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

local function mount_editor(engine, host, width)
  engine:mount(host, PlatformDetail.name, {
    key = 'editor',
    props = {
      platform_index = 7, force_name = 'crew', width = width or 900,
      rows = model.detail_ref('crew', 7, 'list'), warnings = model.detail_ref('crew', 7, 'warnings'),
    },
  })
end

local function editor(rows, warnings, width)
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
  mount_editor(engine, host, width)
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

local function with_three_blocks(legacy, run)
  local filters = require('prototypes.filters')
  local force = { name = 'crew', platforms = {}, get_logistic_groups = function() return {} end }
  local platform = { index = 7, valid = true, scheduled_for_deletion = 0, hub = { valid = true, force = force }, force = force }
  force.platforms[7] = platform
  local function row()
    return detail_model.build(platform, { contents = {}, incoming = {} }).assignments[1]
  end
  local view, dialogs = nil, {}
  local saved_storage, saved_settings = storage, settings
  local ok, err = pcall(with_commands, {
    refresh_force = function() view:rows({ row() }) end,
    mount_group = function(_, props) dialogs.group = props end,
  }, function(player)
    player.force = force
    settings = { global = { [filters.SETTING] = { value = false } } }
    local record = { id = 1, name = 'Order', kind = 'reserve', from = {}, to = {}, items = {}, blocks = { {}, {}, {} } }
    if legacy then
      storage = { v2 = { [7] = { filters = { record } } } }
    else
      storage = { v2_block_serial = 30 }
      assert_eq(filters.set(platform, record), 1)
    end
    view = editor({ row() })
    run(view, player, dialogs)
  end)
  storage, settings = saved_storage, saved_settings
  if not ok then error(err, 0) end
end

local function assert_reorder_target(header, grip_name, expected)
  local grip = header.children[4]
  assert_eq(#header.children, 5)
  assert_eq({ header.direction, header.raise_hover_events }, { 'horizontal', true })
  assert_eq({ grip.name, grip.type, grip.style.name }, { grip_name, 'flow', 'shm_ol_reorder_grip_flow' })
  for _, field in ipairs({ 'card', 'assignment', 'reorder_kind', 'block', 'block_guard' }) do
    assert_eq(header.tags[field], expected[field], field)
    assert_eq(grip.tags[field], expected[field], field)
  end
  assert_nil(header.tags.reorder_grip)
  for _, child in ipairs(header.children) do
    assert_true(child.raise_hover_events)
    assert_eq(child.tags.reorder_grip == true, child == grip)
  end
  assert_true(grip.enabled ~= false and not grip.ignored_by_interaction)
end

describe('Orbital assignment editor', function()
  it('uses a zero-spacing grip and a lifted frame with the game’s dark inset background', function()
    local dark = { base = { center = 'game inset' }, shadow = 'inner shadow' }
    local styles = { draggable_space = { graphical_set = {} }, inside_deep_frame = { graphical_set = dark } }
    local environment = { data = { raw = { ['gui-style'] = { default = styles } } } }
    local path = assert(package.searchpath('src.gui.styles', package.path))
    assert(loadfile(path, 't', environment))()
    assert_eq(styles.shm_ol_reorder_grip.type, 'button_style')
    local grip = styles.shm_ol_reorder_grip_flow
    assert_eq(grip.type, 'vertical_flow_style')
    assert_eq(grip.vertical_spacing, 0)
    assert_eq(styles.shm_ol_reorder_card.graphical_set, { base = dark.base })
  end)

  it('keeps both grips before their trash buttons even for a single long name, while renaming or with the group off', function()
    local row = assignment(42)
    row.name = string.rep('Assignment ', 50)
    row.caption = row.name
    local block = row.blocks[1]
    block.group, block.active = string.rep('Group ', 80), false
    block.guard = { group = block.group, token = 9 }
    local group_help = { 'shm-orbital-logistics.block-group-tooltip' }
    for _, width in ipairs({ 532, 732 }) do
      local view = editor({ row }, nil, width)
      local header = view:find('shm_ol_assignment_row_7_42')
      local left = header.children
      assert_reorder_target(header, 'shm_ol_assignment_grip_7_42', { reorder_kind = 'assignment', card = 7, assignment = 42 })
      assert_eq({ left[1].name, left[2].name, left[3].name, left[5].style.name },
        { 'shm_ol_assignment_name_7_42', 'shm_ol_assignment_kind_7_42', 'shm_ol_assignment_pencil_7_42', 'red_slot_button' })
      local grip = left[4]
      assert_eq(grip.style.size, 24)
      local name_width = left[1].style.width
      local buttons = left[2].style.size + left[3].style.size + left[4].style.size + left[5].style.size
      assert_eq(name_width + buttons + 4 * header.style.horizontal_spacing, header.style.width)

      local group = view:find('shm_ol_v2_block_7_42_1')
      local right = group.children
      assert_reorder_target(group, 'shm_ol_v2_block_grip_7_42_1',
        { reorder_kind = 'block', card = 7, assignment = 42, block = 1, block_guard = block.guard })
      assert_eq({ right[1].type, right[2].caption, right[3].name, right[5].style.name },
        { 'checkbox', block.group, 'shm_ol_v2_block_pencil_7_42_1', 'red_slot_button' })
      assert_eq(right[2].tooltip, { '', block.group, '\n', group_help })
      assert_eq({ right[4].style.minimal_width, right[4].style.horizontally_stretchable }, { 24, true })
      assert_true(right[2].style.single_line)
      assert_eq(right[1].style.width + right[2].style.maximal_width + right[3].style.size + right[4].style.minimal_width
        + right[5].style.size + 4 * group.style.horizontal_spacing, group.style.width)

      with_commands({ focus = function() end }, function()
        view:send('shm_ol_assignment_pencil_7_42')
        assert_eq({ header.children[1].type, header.children[1].style.width }, { 'textfield', name_width })
        assert_true(header.children[4] == grip)
      end)
      view:rows({ assignment(42) })
      assert_eq(view:find('shm_ol_v2_block_name_7_42_1').tooltip, group_help)
    end
  end)

  it('keeps the physical block index, guard and native grip when blocks change display order', function()
    local row = assignment(42)
    local first = row.blocks[1]
    first.guard = { group = '' }
    local other = { index = 2, group = 'Iron', guard = { token = 81 }, active = true, items = {}, live = {} }
    row.blocks[2] = other
    local view = editor({ row })
    local grip = view:find('shm_ol_v2_block_grip_7_42_2')
    row.blocks = { other, first }
    view:rows({ row })
    assert_true(view:find('shm_ol_v2_block_grip_7_42_2') == grip)
    assert_reorder_target(grip.parent, grip.name,
      { reorder_kind = 'block', card = 7, assignment = 42, block = 2, block_guard = { group = 'Iron', token = 81 } })
    assert_reorder_target(view:find('shm_ol_v2_block_7_42_1'), 'shm_ol_v2_block_grip_7_42_1',
      { reorder_kind = 'block', card = 7, assignment = 42, block = 1, block_guard = { group = '', token = -1 } })
    local block_body = grip.parent.parent
    assert_eq({ block_body.name, block_body.tags.block }, { 'shm_ol_v2_block_body_7_42_81', 2 })
    assert_nil(block_body.tags.reorder_kind)
    assert_true(block_body.parent.children[2] == block_body)
  end)

  it('deletes A through its trash after moving C onto A and keeps the remaining block instances through two index shifts', function()
    for _, legacy in ipairs({ false, true }) do
      with_three_blocks(legacy, function(view, player, dialogs)
        local function header(index) return assert(view:find('shm_ol_v2_block_7_1_' .. index)) end
        local a, b, c = header(1).parent, header(2).parent, header(3).parent
        local function order()
          local indices = {}
          for _, sibling in ipairs(c.parent.children) do
            if sibling.tags.block then indices[#indices + 1] = sibling.tags.block end
          end
          return indices
        end
        local c_guard = header(3).tags.block_guard
        assert_eq(c_guard.token, legacy and -3 or 33)
        assert_eq(order(), { 1, 2, 3 })
        local trash_a = view:find('shm_ol_v2_block_trash_7_1_1')
        local old_trash_b = view:find('shm_ol_v2_block_trash_7_1_2')
        view:send('shm_ol_v2_block_pencil_7_1_2')
        local popup = assert(dialogs.group)
        assert_true(apply.block_move(player, 7, 1, 3, c_guard, 1, header(1).tags.block_guard))
        assert_eq(order(), { 3, 1, 2 })
        assert_true(view:find(trash_a.name) == trash_a)
        view:send(trash_a.name)
        assert_eq(order(), { 2, 1 })
        assert_false(a.valid)
        assert_true(header(1).parent == b and header(2).parent == c)
        assert_eq(header(2).tags.block_guard, c_guard)
        assert_false(view.engine:dispatch('on_gui_click', { element = old_trash_b, player_index = 1 }))
        assert_false(apply.group_set(player, 7, 1, popup.block, '', false, popup.block_guard, popup.groups))
        view:send('shm_ol_v2_block_trash_7_1_1')
        assert_eq(order(), { 1 })
        assert_false(b.valid)
        assert_true(header(1).parent == c)
        assert_eq(header(1).tags.block_guard, c_guard)
      end)
    end
  end)

  it('releases cached physical body names before restoring a token that needs a sibling’s old name', function()
    local row = assignment(1)
    row.blocks[1].guard = { group = '', token = 2 }
    row.blocks[2] = { index = 2, guard = { group = '', token = 3 }, active = true, items = {}, live = {} }
    local view = editor({ row })
    local saved = view.engine.state
    local owner = saved.instances[view:find('shm_ol_assignment_config_7').tags.shm_gui_engine.id]
    owner.cache.version = 1
    local groups = owner.view.children[2]
    for _, link in ipairs(groups.children) do
      if link.kind == 'component' then
        local group = saved.instances[link.id]
        local block = group.props.block
        local name = 'shm_ol_v2_block_body_7_1_' .. block.index
        link.key, group.key = 'number:' .. block.guard.token, block.guard.token
        group.view.options.name, group.view.element.name = name, name
        group.props.body_name, group.props.block_guard, group.cache.version = nil, nil, 3
      end
    end
    local restored = gui.new(saved, view.engine.store:get({}), view.adapter)
    restored:refresh()
    for _, block in ipairs(row.blocks) do
      local body = view:find('shm_ol_v2_block_7_1_' .. block.index).parent
      assert_eq(body.name, 'shm_ol_v2_block_body_7_1_' .. block.guard.token)
      assert_eq(body.tags.block, block.index)
    end
  end)

  it('pins the displayed assignment separately for both players when the first row or the fallback moves', function()
    local first, second, third = assignment(42), assignment(3), assignment(17)
    local view = editor({ first, second, third })
    local _, other_host = fake.new(2)
    mount_editor(view.engine, other_host)
    local pane_name = 'shm_ol_v2_group_add_7_42'
    local pane, other_pane = view:find(pane_name), find(other_host, pane_name)
    assert(pane and other_pane)
    view:rows({ second, third, first })
    assert_true(view:find(pane_name) == pane)
    assert_true(find(other_host, pane_name) == other_pane)
    assert_true(view.engine:dispatch('on_gui_click', { element = find(other_host, 'shm_ol_assignment_name_7_3'), player_index = 2 }))
    view:rows({ third, second, first })
    assert_true(view:find(pane_name) == pane)
    assert_true(find(other_host, 'shm_ol_assignment_name_7_3').toggled)
    view:rows({ third, second })
    local fallback = assert(view:find('shm_ol_v2_group_add_7_17'))
    view:rows({ second, third })
    assert_true(view:find('shm_ol_v2_group_add_7_17') == fallback)
    assert_true(find(other_host, 'shm_ol_v2_group_add_7_3') ~= nil)
  end)

  it('restores a cached version-three card and mode even when the first publication already reorders it', function()
    for _, legacy_selection in ipairs({ {}, { id = 80, mode = 'kind' }, { id = 3, mode = 'name' } }) do
      local first, other = assignment(3), assignment(17)
      local view = editor({ first, other })
      local saved = view.engine.state
      local root = saved.instances[view.engine:find_window('editor')]
      root.state.selection, root.cache.state.selection, root.cache.version = legacy_selection, legacy_selection, 3
      local pane = root.view.children[1].children[2]
      local link = pane.children[1]
      local saved_editor = saved.instances[link.id]
      saved_editor.key, saved_editor.outputs, link.key = first.index, {}, 'number:' .. first.index

      local restored = gui.new(saved, view.engine.store:get({}), view.adapter)
      assert_eq(root.state.selection, legacy_selection, 'attaching a save must not mutate it')
      if not legacy_selection.id then
        restored:refresh()
        assert_eq(root.state.selection, { id = first.index, pinned = true })
      end
      restored.store:set(model.row_ref('crew', 7, 'detail').path, detail_model.project({ other, first }, {}))
      local mode = legacy_selection.id == first.index and legacy_selection.mode or nil
      assert_eq(root.state.selection, { id = first.index, pinned = true, mode = mode })
      if mode then
        assert_true(view:find('shm_ol_assignment_edit_7_3') ~= nil)
      else
        assert_true(view:find('shm_ol_assignment_name_7_3').toggled)
      end
      assert_true(view:find('shm_ol_v2_group_add_7_3') ~= nil)
    end
  end)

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

  it('names the specific incompatible setting using the same label as the editor', function()
    local row = assignment(2)
    local notice = { kind = 'rejected', item = 'iron-plate', other_caption = 'Cargo' }
    row.notices = { notice }
    local view = editor({ row })
    for _, setting in ipairs({
      { 'reserve', 'kind', 'kind' }, { 'reserve', 'from', 'from' }, { 'reserve', 'source', 'source' },
      { 'transport', 'to', 'to' }, { 'transport', 'sink', 'sink' }, { 'depot', 'from', 'where' },
      { 'depot', 'supply', 'supply' }, { 'depot', 'proxy', 'proxy' },
    }) do
      row.kind, notice.reason = setting[1], setting[2]
      view:rows({ row })
      assert_eq(view:find('shm_ol_assignment_notice').caption[4], {
        'shm-orbital-logistics.warning-conflict-field', { 'shm-orbital-logistics.pane-' .. setting[3] },
      })
    end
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
