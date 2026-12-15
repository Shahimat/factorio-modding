local gui = require('gui-engine.init')
local render = require('gui-engine.render')
local view = require('src.gui.modal.shared.reorder_view')
local reorder = require('src.gui.modal.shared.reorder')
local notices = require('prototypes.rejection_notices')
local model = require('src.gui.model')
local detail_model = require('src.gui.modal.shared.detail_model')
local Modal = require('src.gui.modal.modal_gui')

local function style(name)
  local values = {name = name}
  return setmetatable({}, {
    __index = values,
    __newindex = function(_, k, v)
      values[k] = v
      if k == 'size' then
        local w, h = v, v
        if type(v) == 'table' then w, h = v[1], v[2] end
        values.minimal_width, values.maximal_width = w, w
        values.minimal_height, values.maximal_height = h, h
      elseif k == 'width' or k == 'height' then
        values['minimal_' .. k], values['maximal_' .. k] = v, v
      elseif k == 'margin' then
        values.left_margin, values.right_margin, values.top_margin, values.bottom_margin = v, v, v, v
      end
    end,
  })
end

local function native(player, parent, options)
  local node = {player_index = player.index, gui = player.gui, parent = parent, valid = true, visible = true, tags = {}, children = {}}
  local appearance = style(options.style or options.type)
  setmetatable(node, {
    __index = function(_, k)
      if k == 'style' then return appearance end
      for _, child in ipairs(node.children) do if child.name == k then return child end end
    end,
    __newindex = function(_, k, v)
      if k == 'style' then appearance = style(v) else rawset(node, k, v) end
    end,
  })
  for k, v in pairs(options) do if k ~= 'style' and k ~= 'index' then node[k] = v end end
  function node.get_mod() return script.mod_name end
  function node.add(params)
    if params.name then assert(not node[params.name], 'duplicate child ' .. params.name) end
    local child = native(player, node, params)
    table.insert(node.children, params.index or #node.children + 1, child)
    return child
  end
  function node.get_index_in_parent()
    for i, child in ipairs(parent.children) do if node == child then return i end end
  end
  function node.clear() for i = #node.children, 1, -1 do node.children[i].destroy() end end
  function node.destroy()
    node.clear()
    if parent then table.remove(parent.children, node.get_index_in_parent()) end
    node.valid = false
  end
  function node.swap_children(i, j) node.children[i], node.children[j] = node.children[j], node.children[i] end
  function node.scroll_to_element(marker, mode) node.scrolled_to, node.scroll_mode = marker, mode end
  function node.bring_to_front() end
  return node
end

local function find(node, name)
  if node.name == name then return node end
  for _, child in ipairs(node.children) do
    local found = find(child, name)
    if found then return found end
  end
end

local function cached_node(node, element)
  if node.kind ~= 'element' then return nil end
  if node.element == element then return node end
  for _, child in ipairs(node.children) do
    local found = cached_node(child, element)
    if found then return found end
  end
end

local function open_player(engine, index)
  local player = {index = index, valid = true, gui = {}, display_scale = 1, display_resolution = {width = 1280, height = 720}}
  player.gui.screen = native(player, nil, {type = 'empty-widget', name = 'screen'})
  engine.store:set(model.expanded_ref(index, 'crew', 7).path, true)
  local id = engine:mount(player.gui.screen, Modal.name, {key = 'test', props = {width = 760, height = 520, force_name = 'crew'}})
  local frame = engine:element(id)
  frame.location = {x = 100, y = 40}
  local function start(name, x, y, on_holder)
    local holder = assert(find(frame, name))
    local hit = on_holder and holder or holder.shm_ol_reorder_hits.children[2].children[1]
    return assert(view.begin(engine, player, frame, hit, holder.tags, {x = x, y = y}))
  end
  return {engine = engine, frame = frame, player = player, start = start}
end

local function fixture(run)
  local saved_game, saved_script, saved_storage = game, script, storage
  game, script = {tick = 15}, {mod_name = 'shm-orbital-logistics'}
  local adapter = setmetatable({}, {__index = render})
  function adapter.create(parent, options)
    local element, default = render.create(parent, options)
    view.install_grip(element, options)
    return element, default
  end
  local rows = {}
  for i = 1, 4 do
    rows[i] = {index = i, kind = 'reserve', caption = tostring(i), tooltip = 'Order', name = tostring(i), from_names = {}, to_names = {},
      incoming = 0, intake_open = true, status_icon = '', status_caption = 'Ready', blocks = {
        {index = 1, guard = {group = '', token = -1}, active = true, items = {}, live = {}},
        {index = 2, guard = {group = 'Ore', token = 52}, group = 'Ore', active = false,
          items = {{pos = 12, name = 'iron-plate', quality = 'rare', min = 71}}, live = {}},
        {index = 3, guard = {group = '', token = 63}, active = true, items = {}, live = {}},
      }}
  end
  local data = model.create()
  data.forces.crew = {ids = {7}, rows = {[7] = {header = {index = 7, name = 'Ship', route = {stops = {}}}}}}
  local engine = gui.new(gui.create_state(), data, adapter)
  engine.store:set(model.row_ref('crew', 7, 'detail').path, detail_model.project(rows, {}))
  local f = open_player(engine, 1)
  f.rows = rows
  local ok, err = pcall(run, f)
  game, script, storage = saved_game, saved_script, saved_storage
  if not ok then error(err, 0) end
end

local function move(session, dx, dy)
  session.frame.location = {x = session.origin.x + dx, y = session.origin.y + dy}
  return view.move(session, session.frame.location)
end

describe('visible row reorder', function()
  it('expires only the addressed rejection in stationary assignment and group previews at the last refusal’s deadline', function()
    fixture(function(f)
      storage = {}
      local crew, other = { name = 'crew', index = 1 }, { name = 'other', index = 2 }
      game.forces = { crew = crew, other = other }
      local p, neighbour = { force = crew, index = 7 }, { force = crew, index = 8 }
      local rejected = 'shm_ol_assignment_notice_rejected-iron-plate|normal'
      for _, row in ipairs(f.rows) do
        row.broken = true
        row.notices = {
          { kind = 'duplicate', key = 'coal|normal', item = 'coal', other_caption = 'Fuel' },
          { kind = 'rejected', key = 'iron-plate|normal', item = 'iron-plate', other_caption = 'Reserve' },
        }
      end
      local detail = detail_model.project(f.rows)
      f.engine.store:set(model.row_ref('crew', 7, 'detail').path, detail)
      f.engine.store:set(model.row_ref('crew', 8, 'header').path, { index = 8, name = 'Other ship', route = { stops = {} } })
      f.engine.store:set(model.row_ref('crew', 8, 'detail').path, detail)
      f.engine.store:set(model.force_ref('crew', 'ids').path, { 7, 8 })
      f.engine.store:set(model.expanded_ref(1, 'crew', 8).path, true)
      local peer = open_player(f.engine, 2)
      assert_true(f.engine:dispatch('on_gui_click', { player_index = 2, element = find(peer.frame, 'shm_ol_assignment_name_7_2') }))
      local a = f.start('shm_ol_assignment_grip_7_1', 350, 155)
      local b = peer.start('shm_ol_v2_block_grip_7_2_2', 650, 250)
      assert_eq(move(a, 0, 68).assignment, 3)
      local gap = a.placeholder
      local card, adjacent, peer_card = find(a.preview, 'shm_ol_row_7'), find(a.preview, 'shm_ol_row_8'), find(b.preview, 'shm_ol_row_7')
      local first, second, third = find(card, rejected), find(peer_card, rejected), find(adjacent, rejected)
      local duplicate = find(card, 'shm_ol_assignment_notice')
      local status, broken = find(card, 'shm_ol_assignment_status'), find(card, 'shm_ol_assignment_warning')
      local holds = { { force = 1, session = a }, { force = 1, session = b } }
      storage.row_drags = holds
      local function expire(tick)
        game.tick = tick
        notices.expire(tick, function(_, index)
          assert_eq(index, 7, 'An already resolved notice must not rebuild its hub')
        end, reorder.expire_rejections)
      end
      game.tick = 20
      notices.set(p, 1, 'iron-plate|normal', 4)
      notices.set({ force = other, index = 7 }, 1, 'iron-plate|normal', 4)
      game.tick = 30
      notices.set(p, 1, 'iron-plate|normal', 4)
      game.tick = 45
      notices.set(p, 2, 'iron-plate|normal', 4)
      game.tick = 65
      notices.set(neighbour, 1, 'iron-plate|normal', 4)
      expire(1820)
      expire(1829)
      assert_true(first.valid and second.valid and third.valid)
      expire(1830)
      assert_false(first.valid)
      assert_nil(find(card, rejected))
      assert_true(second.valid and third.valid)
      assert_true(duplicate.valid and broken.valid and status.valid)
      expire(1845)
      assert_false(second.valid)
      assert_true(third.valid and a.preview.visible and b.preview.visible)
      notices.remove(neighbour, 1)
      expire(1865)
      assert_false(third.valid)
      assert_true(storage.row_drags == holds and a.placeholder == gap and gap.valid)
      assert_true(find(card, 'shm_ol_assignment_notice') == duplicate and find(card, 'shm_ol_assignment_status') == status)
      assert_eq(move(a, 0, 68).assignment, 3)
      assert_eq(move(b, 0, 60).block, 3)
      view.restore(a)
      view.restore(b)
    end)
  end)

  it('leaves a hidden foreign frame or incompatible shell untouched on press and during old-session cleanup', function()
    fixture(function(f)
      local name = 'shm_ol_reorder_preview'
      local screen = f.player.gui.screen
      local holder = find(f.frame, 'shm_ol_assignment_grip_7_1')
      local hit = holder.shm_ol_reorder_hits.children[1]
      screen[name].destroy()
      for _, kind in ipairs({'frame', 'flow'}) do
        local conflict = screen.add{type = kind, name = name, visible = false, direction = 'horizontal'}
        if kind == 'frame' then function conflict.get_mod() return 'another-mod' end end
        local child = conflict.add{type = 'label', name = 'keep'}
        local style_before = conflict.style
        local s = view.begin(f.engine, f.player, f.frame, hit, holder.tags, {x = 350, y = 155})
        assert_true(s == nil and f.frame.visible, 'a reserved name alone must not grant ownership')
        view.restore({preview = conflict, frame = f.frame, origin = f.frame.location, root_record = {open = true, view = {element = f.frame}}})
        assert_true(screen[name] == conflict and conflict.keep == child and child.valid and not conflict.visible and conflict.style == style_before)
        conflict.destroy()
      end
    end)
  end)

  it('prepares hit regions before any hover, outside the reactive children, and reads current block guards from their parent', function()
    fixture(function(f)
      local name = 'shm_ol_v2_block_grip_7_1_2'
      local holder = find(f.frame, name)
      assert_eq(holder.shm_ol_reorder_ribs.style.name, 'draggable_space')
      local bands = holder.shm_ol_reorder_hits.children
      assert_eq(#bands, 6)
      for index, pair in ipairs(bands) do
        local lower = pair.children[1]
        assert_eq({pair.tags.reorder_offset, lower.tags.reorder_offset}, {(index - 1) * 4, (index - 1) * 4 + 2})
        assert_eq(lower.style.height, 2)
        assert_true(pair.drag_target == f.frame and lower.drag_target == f.frame)
        assert_nil(lower.tags.block_guard)
      end
      local hit = bands[2].children[1]
      local old_tags = holder.tags
      f.rows[1].blocks[2].group, f.rows[1].blocks[2].guard = 'Moved ore', {group = 'Moved ore', token = 52}
      f.engine.store:set(model.row_ref('crew', 7, 'detail').path, detail_model.project(f.rows, {}))
      assert_true(find(f.frame, name) == holder and holder.shm_ol_reorder_hits.children[2].children[1] == hit)
      assert_true(view.begin(f.engine, f.player, f.frame, hit, old_tags, {x = 650, y = 250}) == nil, 'old group guard must not arm')
      local session = f.start(name, 650, 250)
      assert_eq(session.order[2].block_guard, {group = 'Moved ore', token = 52})
      assert_eq(session.heights, {68, 110, 68})
      local slot = find(session.row, 'shm_ol_v2_quota_7_1_2__slot_12')
      assert_eq({slot.sprite, slot.quality, slot.enabled}, {'item/iron-plate', 'rare', false})
      assert_eq(find(session.row, 'shm_ol_v2_quota_7_1_2__count_12').caption, '71')
      assert_nil(find(session.row, 'shm_ol_v2_quota_7_1_2__hit_12'))
      assert_nil(find(session.preview, 'shm_ol_reorder_band_6'))
      assert_nil(find(session.row, 'shm_ol_v2_quota_7_1_2__slot_1_0').elem_filters)
      view.restore(session)
      local fallback = f.start(name, 650, 250, true)
      assert_true(fallback.grip == holder and holder.drag_target == f.frame)
      view.restore(fallback)
    end)
  end)

  it('moves one opaque copy over its full-height gap and shifts neighbours without reordering the original list', function()
    fixture(function(f)
      assert_true(f.engine:dispatch('on_gui_click', {player_index = 1, element = find(f.frame, 'shm_ol_assignment_kind_7_2')}))
      local s = f.start('shm_ol_assignment_grip_7_1', 350, 155)
      assert_eq(s.heights, {38, 78, 38, 38})
      assert_false(f.frame.visible)
      assert_true(s.preview.visible)
      assert_eq(s.floating.style.name, 'shm_ol_reorder_card')
      assert_true(find(s.preview, 'shm_ol_assignment_kind_7_2').toggled)
      assert_eq(s.scroll.scroll_mode, 'top-third')
      local anchor = s.scroll.scrolled_to
      assert_nil(move(s, 0, 43))
      assert_eq(move(s, 7, 44).assignment, 2)
      assert_eq(move(s, 7, 110).assignment, 3)
      local siblings, gap = s.floating.parent.children, s.placeholder
      assert_eq({siblings[1].name, siblings[2].name, siblings[3].name, siblings[4].name, siblings[5].name},
        {'shm_ol_assignment_7_2', 'shm_ol_assignment_7_3', 'shm_ol_reorder_gap', 'shm_ol_assignment_7_4', 'shm_ol_reorder_floating'})
      assert_eq(gap.style.minimal_height, 38)
      assert_true(anchor.valid)
      assert_true(move(s, 7, 110) == s.order[3] and s.placeholder == gap)
      assert_true(s.original_row.parent.children[1] == s.original_row)
      assert_nil(move(s, 0, 0))
      assert_false(gap.valid)
      assert_eq(s.floating.get_index_in_parent(), 1)
      assert_eq(s.floating.style.top_margin, 0)
      view.restore(s)
      assert_eq(f.frame.location, {x = 100, y = 40})
      assert_true(f.frame.visible)
      assert_false(s.preview.visible)
      assert_eq(#s.preview.children, 0)
      assert_false(anchor.valid)
    end)
  end)

  it('upgrades a saved sprite grip in place without losing the rename field, then binds replacements to a repaired modal', function()
    fixture(function(f)
      local field_owner = find(f.frame, 'shm_ol_row_detail_root').tags.shm_gui_engine.id
      f.engine:context(field_owner):set('selection', {id = 1, mode = 'name', pinned = true})
      local field = find(f.frame, 'shm_ol_assignment_edit_7_1')
      local trash = find(f.frame, 'shm_ol_assignment_trash_7_1')
      local old = {}
      for i, name in ipairs({'shm_ol_assignment_grip_7_1', 'shm_ol_v2_block_grip_7_1_2'}) do
        local holder = find(f.frame, name)
        old[i] = holder
        local owner = f.engine.state.instances[holder.tags.shm_gui_engine.id]
        local node = assert(cached_node(owner.view, holder))
        owner.cache.version = i == 1 and 2 or 4
        node.options.type, node.options.direction, node.options.style = 'sprite-button', nil, 'shm_ol_reorder_grip'
        holder.clear()
        holder.type, holder.direction, holder.drag_target, holder.style = 'sprite-button', nil, nil, 'shm_ol_reorder_grip'
      end
      local engine = gui.new(f.engine.state, f.engine.store:get({}), f.engine.adapter)
      assert_true(old[1].valid and old[2].valid)
      engine:refresh()
      assert_true(find(f.frame, field.name) == field and find(f.frame, trash.name) == trash)
      for _, previous in ipairs(old) do
        assert_false(previous.valid)
        local new = find(f.frame, previous.name)
        assert_true(new.type == 'flow' and new.shm_ol_reorder_hits.children[1].drag_target == f.frame)
      end
      f.frame.destroy()
      engine:refresh()
      local repaired = f.player.gui.screen.shm_ol_overview
      assert_true(repaired ~= f.frame and find(repaired, field.name) ~= nil)
      assert_true(find(repaired, old[1].name).shm_ol_reorder_hits.children[1].children[1].drag_target == repaired)
    end)
  end)

  it('lets two players hold different rows and restore their own screen independently', function()
    fixture(function(f)
      local peer = open_player(f.engine, 2)
      local name = 'shm_ol_assignment_grip_7_3'
      local grip = find(peer.frame, name)
      assert_nil(view.begin(f.engine, f.player, peer.frame, grip, grip.tags, {x = 360, y = 240}))
      local a = f.start('shm_ol_assignment_grip_7_1', 350, 155)
      local b = peer.start(name, 360, 240)
      assert_true(a.preview ~= b.preview)
      assert_eq(move(a, 0, 68).assignment, 3)
      assert_eq(move(b, 0, -40).assignment, 2)
      view.restore(b, false)
      assert_false(peer.frame.visible)
      assert_false(b.preview.visible)
      assert_true(a.preview.visible and a.placeholder.valid)
      assert_eq(move(a, 0, 70).assignment, 3)
      view.restore(a)
      assert_true(f.frame.visible)
      assert_false(peer.frame.visible)
    end)
  end)

  it('interrupts the captured native element and re-arms bands or the bare grip without replacing neighbouring controls', function()
    fixture(function(f)
      local name = 'shm_ol_assignment_grip_7_1'
      local edit = find(f.frame, 'shm_ol_assignment_pencil_7_1')
      local trash = find(f.frame, 'shm_ol_assignment_trash_7_1')
      for _, which in ipairs({'upper', 'lower', 'layer', 'holder'}) do
        local holder = find(f.frame, name)
        local hits = holder.shm_ol_reorder_hits
        local pair = hits.children[2]
        local hit = ({upper = pair, lower = pair.children[1], layer = hits, holder = holder})[which]
        if which == 'holder' then hits.destroy() elseif which == 'layer' then hits.clear() end
        local s = assert(view.begin(f.engine, f.player, f.frame, hit, holder.tags, {x = 350, y = 155}))
        assert_eq(move(s, 0, 40).assignment, 2)
        view.interrupt_grip(hit, f.engine)
        assert_false(hit.valid)
        view.interrupt_grip(hit, f.engine)
        view.restore(s)
        assert_true(f.frame.visible)
        assert_eq(f.frame.location, {x = 100, y = 40})
        local fresh = find(f.frame, name)
        assert_eq(fresh == holder, which ~= 'holder')
        assert_true(fresh.shm_ol_reorder_hits.children[2].children[1].drag_target == f.frame)
        assert_true(find(f.frame, edit.name) == edit and find(f.frame, trash.name) == trash)
      end
      local normal = f.start(name, 350, 155)
      view.restore(normal)
      assert_true(normal.grip.valid)
    end)
  end)

  it('anchors different scroll positions to the native viewport top third at 100% and 150%', function()
    fixture(function(f)
      local root = f.frame.tags.shm_gui_engine.id
      for _, case in ipairs({
        {scale = 1, height = 590, third = 219},
        {scale = 1, height = 591, third = 219},
        {scale = 1.5, height = 393, third = 230},
      }) do
        f.player.display_scale = case.scale
        f.engine:set_props(root, {width = 760, height = case.height, force_name = 'crew'})
        local holder = find(f.frame, 'shm_ol_v2_block_grip_7_1_2')
        local band = holder.shm_ol_reorder_hits.shm_ol_reorder_band_12
        for _, offset in ipairs({-36, 0, 48}) do
          local row_top = f.frame.location.y + case.third - offset * case.scale
          local press = {x = 800, y = row_top + math.floor(13 * case.scale)}
          local s = assert(view.begin(f.engine, f.player, f.frame, band, holder.tags, press))
          assert_eq(s.scroll.scrolled_to.style.top_margin, offset)
          view.restore(s)
        end
      end
    end)
  end)

  it('uses the pointer and the intersection of viewport and list, on all four sides, at fractional scale', function()
    fixture(function(f)
      f.player.display_scale = 1.5
      local s = f.start('shm_ol_v2_block_grip_7_1_2', 850, 165)
      assert_eq(move(s, 0, 70).block, 3)
      assert_nil(move(s, 0, -57))
      assert_eq(move(s, 0, -58).block, 1)
      assert_nil(move(s, s.left - s.press.x - 1, 70))
      assert_nil(move(s, s.right - s.press.x, 70))
      assert_nil(move(s, 0, s.top - s.press.y - 1))
      assert_nil(move(s, 0, s.bottom - s.press.y))
      assert_eq(s.top, 100)
      assert_eq(s.gap_index, s.source_index)
      f.player.display_scale = 1
      assert_nil(move(s, 0, 70))
      view.restore(s, false)
      view.restore(s)
      assert_false(f.frame.visible)
      assert_eq(f.frame.location, {x = 100, y = 40})
    end)
  end)

  it('accepts precisely the native header width in side-by-side and stacked editor columns', function()
    fixture(function(f)
      local root = f.frame.tags.shm_gui_engine.id
      local function check_header(name, field, left, right, scale)
        local press_x = right - 54 * scale
        local s = f.start(name, press_x, 260)
        local function at(x) return move(s, x - press_x, 60) end
        assert_nil(at(left - 1))
        assert_eq(at(left)[field], 3)
        assert_eq(at(right - 1)[field], 3)
        assert_nil(at(right))
        view.restore(s)
      end
      for _, case in ipairs({
        {width = 760, scale = 1, x = 260, assignments = {288, 600}, groups = {624, 988}},
        {width = 760, scale = 1.5, x = 70, assignments = {112, 580}, groups = {616, 1162}},
        {width = 761, scale = 1.5, x = 13, assignments = {55, 523}, groups = {559, 1106}},
        {width = 560, scale = 1, x = 360, assignments = {388, 888}, groups = {388, 888}},
        {width = 560, scale = 1.5, x = 220, assignments = {262, 1012}, groups = {262, 1012}},
      }) do
        f.player.display_scale = case.scale
        f.engine:set_props(root, {width = case.width, height = 520, force_name = 'crew'})
        f.frame.location = {x = case.x, y = 40}
        check_header('shm_ol_assignment_grip_7_2', 'assignment', case.assignments[1], case.assignments[2], case.scale)
        check_header('shm_ol_v2_block_grip_7_1_2', 'block', case.groups[1], case.groups[2], case.scale)
      end
    end)
  end)

  it('rejects stale targets on the final unchanged coordinate, and never resurrects a closed or destroyed window', function()
    fixture(function(f)
      local s = f.start('shm_ol_v2_block_grip_7_1_1', 660, 200)
      assert_eq(move(s, 0, 65).block, 2)
      local blocks = f.rows[1].blocks
      blocks[2], blocks[3] = blocks[3], blocks[2]
      f.engine.store:set(model.row_ref('crew', 7, 'detail').path, detail_model.project(f.rows, {}))
      assert_nil(view.move(s, f.frame.location))
      f.engine:close(s.root_record.id)
      view.restore(s)
      assert_false(f.frame.visible)
      f.engine:open(s.root_record.id)
      local next_session = f.start('shm_ol_assignment_grip_7_1', 350, 155)
      f.frame.destroy()
      assert_nil(view.move(next_session, {x = 200, y = 200}))
      view.restore(next_session)
      assert_nil(f.player.gui.screen.shm_ol_overview)
    end)
  end)

  it('rejects a native target removed between the last movement and release, even before another render', function()
    fixture(function(f)
      local s = f.start('shm_ol_assignment_grip_7_1', 350, 155)
      assert_eq(move(s, 0, 40).assignment, 2)
      find(f.frame, 'shm_ol_assignment_row_7_2').destroy()
      assert_nil(view.move(s, f.frame.location))
      view.restore(s)
      assert_true(f.frame.visible)
    end)
  end)
end)
