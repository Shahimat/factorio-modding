local GAP_NAME = 'shm_ol_reorder_gap'
local HITS_NAME = 'shm_ol_reorder_hits'
local BAND_PREFIX = 'shm_ol_reorder_band_'
local FRAME_GRAPHIC_INSET = 4
local DEFAULT_TOP_PADDING = 4
local DEFAULT_BOTTOM_PADDING = 8

local gui_constants = require('gui-engine.shared.constants')
local constants = require('src.gui.modal.shared.constants')
local layout = require('src.gui.overview_layout')
local reorder_layout = require('src.gui.modal.shared.reorder_layout')
local snapshot = require('src.gui.modal.shared.reorder_snapshot')

local view = {}

local function round(n) return math.floor(n + 0.5) end

local function install_bands(holder, frame, tooltip)
  local hits = holder.add{
    type = 'flow', name = HITS_NAME, direction = 'vertical', style = 'shm_ol_reorder_grip_flow',
    tags = {reorder_offset = 0, reorder_height = layout.REORDER_GRIP}, tooltip = tooltip, raise_hover_events = true,
  }
  hits.style.height, hits.style.top_margin = layout.REORDER_GRIP, -layout.REORDER_GRIP
  hits.style.horizontally_stretchable = true
  hits.drag_target = frame
  for y = 0, layout.REORDER_GRIP - 1, 2 * layout.REORDER_BAND do
    local upper = hits.add{
      type = 'flow', direction = 'vertical', name = BAND_PREFIX .. y, style = 'shm_ol_reorder_band_pair',
      tags = {reorder_offset = y, reorder_height = layout.REORDER_BAND}, tooltip = tooltip, raise_hover_events = true,
    }
    upper.style.height = 2 * layout.REORDER_BAND
    upper.drag_target = frame
    local lower = upper.add{
      type = 'empty-widget', name = BAND_PREFIX .. (y + layout.REORDER_BAND),
      tags = {reorder_offset = y + layout.REORDER_BAND, reorder_height = layout.REORDER_BAND},
      tooltip = tooltip, raise_hover_events = true,
    }
    lower.style.height = layout.REORDER_BAND
    lower.style.horizontally_stretchable = true
    lower.drag_target = frame
  end
end

function view.install_grip(element, options)
  if options.type ~= 'flow' or not (options.tags and options.tags.reorder_grip) then return end
  local frame = element.parent
  while frame and frame.name ~= constants.NAME do frame = frame.parent end
  if not frame then return end
  element.drag_target = frame
  snapshot.shell(frame.gui.screen)
  local art = element.add{type = 'empty-widget', name = 'shm_ol_reorder_ribs', style = 'draggable_space', ignored_by_interaction = true}
  art.style.height, art.style.horizontally_stretchable = layout.REORDER_GRIP, true
  install_bands(element, frame, options.tooltip)
end

function view.interrupt_grip(hit, engine)
  if not (hit and hit.valid) then return end
  if hit.tags.reorder_grip then
    hit.destroy()
    engine:refresh()
    return
  end
  local hits = hit
  while hits and hits.name ~= HITS_NAME do hits = hits.parent end
  if not hits then return end
  local holder = hits.parent
  local frame = holder.drag_target
  hits.destroy()
  if frame and frame.valid then install_bands(holder, frame, holder.tooltip) end
end

local function same_row(a, b)
  if not (a and b and a.reorder_kind == b.reorder_kind and a.card and a.card == b.card and a.assignment and a.assignment == b.assignment) then
    return false
  end
  if a.reorder_kind == 'assignment' then return true end
  return a.reorder_kind == 'block' and a.block and a.block == b.block and a.block_guard and b.block_guard
    and a.block_guard.token ~= nil and a.block_guard.token == b.block_guard.token
    and a.block_guard.group ~= nil and a.block_guard.group == b.block_guard.group
end

local function row_tags(tags)
  return {
    reorder_kind = tags.reorder_kind, card = tags.card, assignment = tags.assignment, block = tags.block,
    block_guard = tags.block_guard and {group = tags.block_guard.group, token = tags.block_guard.token},
  }
end

local function height_of(children, kind)
  if kind == 'assignment' then
    return layout.assignment_height(children[2] and children[2].visible)
  end
  local grid = children[2] and children[2].children[1]
  if grid and grid.type == 'table' and grid.column_count > 0 then return layout.block_height(#grid.children, grid.column_count) end
end

local function inspect_rows(session, initialize)
  local source = session.source
  local n = 0
  local list = session.original_row.parent
  for slot, body in ipairs(list.children) do
    local children = body.children
    local tags = children[1] and children[1].tags
    if tags and tags.reorder_kind == source.reorder_kind and tags.card == source.card
      and (source.reorder_kind == 'assignment' or tags.assignment == source.assignment) then
      n = n + 1
      local height = height_of(children, source.reorder_kind)
      if not height then return false end
      if initialize then
        if n == 1 then session.first_slot = slot end
        session.order[n], session.heights[n], session.headers[n] = row_tags(tags), height, children[1]
        if body == session.original_row then session.source_index = n end
      elseif not same_row(tags, session.order[n]) or height ~= session.heights[n] then
        return false
      end
      if slot ~= session.first_slot + n - 1 then return false end
    end
  end
  return session.source_index ~= nil and n == #session.order
end

local function measure(session, grip, press)
  local scale, origin = session.scale, session.origin
  local group = session.source.reorder_kind == 'block'
  local header = group and layout.BLOCK_PENCIL or layout.ASSIGNMENT_HEADER
  local hit = grip.tags
  local grab = math.floor((header - layout.REORDER_GRIP) * scale / 2)
    + round((hit.reorder_offset or 0) * scale) + math.floor((hit.reorder_height or layout.REORDER_GRIP) * scale / 2)
  local source_top = press.y - grab
  local top, tail = source_top, 0
  for index, height in ipairs(session.heights) do
    if index < session.source_index then
      top = top - (height + session.gap) * scale
    else
      tail = tail + height + session.gap
    end
  end
  local style = session.frame.style
  local inset = style.name == 'frame' and FRAME_GRAPHIC_INSET or 0
  local columns = layout.detail_columns(layout.widths(session.frame_width).cards)
  local left = inset + (style.left_padding or layout.FRAME_PADDING) + 2 * layout.CARD_PADDING
  if group and not columns.below then left = left + columns.list + layout.SECTION_GAP end
  local x = origin.x + math.floor(left * scale)
  local above_scroll = inset + (style.top_padding or DEFAULT_TOP_PADDING) + layout.HEADER_BUTTON + layout.GAP
  local below_scroll = inset + (style.bottom_padding or DEFAULT_BOTTOM_PADDING)
  local viewport_top = origin.y + math.floor(above_scroll * scale)
  local viewport_bottom = origin.y + math.floor(session.frame_height * scale) - math.floor(below_scroll * scale)
  local resolution = session.player.display_resolution
  session.left, session.right = math.max(0, x), math.min(resolution.width, x + math.floor(session.width * scale))
  session.top = math.max(0, top, viewport_top)
  session.bottom = math.min(resolution.height, source_top + (tail - session.gap) * scale, viewport_bottom)
  session.tail = tail + (group and (layout.SLOT + session.gap) or 0)
  local top_third = viewport_top + math.floor((viewport_bottom - viewport_top) / 3)
  return round((top_third - source_top) / scale)
end

function view.restore(session, show)
  if not session or session.restored then return end
  session.restored = true
  if snapshot.owns_shell(session.preview) then
    session.preview.visible = false
    session.preview.clear()
  end
  local frame = session.frame
  if frame.valid then
    frame.location = session.origin
    if frame.auto_center ~= session.auto_center then frame.auto_center = session.auto_center end
    local root = session.root_record
    frame.visible = show ~= false and root.open == true and root.view ~= nil and root.view.element == frame
  end
end

function view.begin(engine, player, frame, grip, source, press_point)
  if not (frame and frame.valid and frame.visible and grip and grip.valid and press_point) then return nil end
  if grip.type ~= 'frame' and grip.type ~= 'flow' and grip.type ~= 'empty-widget' then return nil end
  if grip.drag_target ~= frame or type(press_point.x) ~= 'number' or type(press_point.y) ~= 'number' then return nil end
  local holder = grip
  while holder and holder ~= frame and not holder.tags.reorder_grip do holder = holder.parent end
  if not holder or not same_row(holder.tags, source) then return nil end
  local header = holder.parent
  if not (header and same_row(header.tags, source)) then return nil end
  local tag = holder.tags[gui_constants.TAG_NAME]
  local row = tag and engine.state.instances[tag.id]
  local root = row and engine.state.instances[row.root]
  local owner = row and engine.state.instances[row.parent]
  if not (root and root.open and root.view.element == frame and owner and player.index == frame.player_index) then return nil end
  local preview = snapshot.shell(player.gui.screen)
  if not preview or preview.visible then return nil end
  local session = {
    player = player, frame = frame, grip = grip, preview = preview, original_row = header.parent, source = row_tags(source),
    root_record = root, list_owner = owner, list_renders = owner.renders, scale = player.display_scale,
    resolution = player.display_resolution, origin = frame.location, auto_center = frame.auto_center,
    press = {x = press_point.x, y = press_point.y}, frame_width = frame.style.minimal_width, frame_height = frame.style.minimal_height,
    width = header.style.minimal_width, gap = layout.GAP, order = {}, heights = {}, headers = {},
  }
  if not (session.origin and session.width and session.frame_width and session.frame_height and inspect_rows(session, true)) then return nil end
  session.last_x, session.last_y = session.origin.x, session.origin.y
  local offset = measure(session, grip, press_point)
  local ok, shown = pcall(snapshot.show, engine.state.instances, session, root.view, offset)
  if not ok or not shown then
    view.restore(session)
    if not ok then error(shown, 0) end
    return nil
  end
  return session
end

local function live_header(session, index)
  local header = session.headers[index]
  return header.valid and same_row(header.tags, session.order[index])
    and header.parent.get_index_in_parent() == session.first_slot + index - 1
end

local function current(session)
  if session.restored or not session.root_record.open or not session.grip.valid or not session.frame.valid or not snapshot.owns_shell(session.preview)
    or session.frame.visible or not session.preview.visible or not session.original_row.valid or not session.floating.valid
    or not session.player.valid or not live_header(session, session.source_index) then return false end
  local player, style = session.player, session.frame.style
  local resolution = player.display_resolution
  if player.display_scale ~= session.scale or resolution.width ~= session.resolution.width or resolution.height ~= session.resolution.height
    or style.minimal_width ~= session.frame_width or style.minimal_height ~= session.frame_height then return false end
  if session.list_owner.renders ~= session.list_renders then
    if not inspect_rows(session, false) then return false end
    session.list_renders = session.list_owner.renders
  end
  return true
end

local function shift_gap(session, destination)
  local parent = session.floating.parent
  local step = session.gap_index < destination and 1 or -1
  while session.gap_index ~= destination do
    local slot = session.first_slot + session.gap_index - 1
    parent.swap_children(slot, slot + step)
    session.gap_index = session.gap_index + step
  end
end

local function place(session, dx, dy, destination)
  local floating = session.floating
  local parent = floating.parent
  local h = session.heights[session.source_index]
  if dx == 0 and dy == 0 then
    if session.placeholder then
      shift_gap(session, session.source_index)
      parent.swap_children(session.placeholder.get_index_in_parent(), floating.get_index_in_parent())
      session.placeholder.destroy()
      session.placeholder = nil
      floating.style.margin = 0
    end
    return
  end
  if not session.placeholder then
    local gap = parent.add{type = 'empty-widget', name = GAP_NAME, ignored_by_interaction = true}
    gap.style.size = {session.width, h}
    parent.swap_children(floating.get_index_in_parent(), gap.get_index_in_parent())
    session.gap_index, session.placeholder = session.source_index, gap
  end
  shift_gap(session, destination)
  local margin = round(dy) - session.tail
  floating.style.top_margin, floating.style.bottom_margin = margin, -session.gap - h - margin
  floating.style.left_margin, floating.style.right_margin = round(dx), -round(dx)
end

function view.move(session, raw_location)
  if not session or not raw_location or session.stale then return nil end
  if not current(session) then
    session.stale = true
    return nil
  end
  local unchanged = raw_location.x == session.last_x and raw_location.y == session.last_y
  local dx, dy = raw_location.x - session.origin.x, raw_location.y - session.origin.y
  local destination = session.target or session.source_index
  if not unchanged then
    local x, y = session.press.x + dx, session.press.y + dy
    destination = session.source_index
    if session.left <= x and x < session.right and session.top <= y and y < session.bottom then
      destination = reorder_layout.target_index(session.heights, session.source_index, session.gap, dy / session.scale)
    end
  end
  if destination ~= session.source_index and not live_header(session, destination) then
    session.stale = true
    return nil
  end
  if not unchanged then
    place(session, dx / session.scale, dy / session.scale, destination)
    session.target = destination ~= session.source_index and destination or nil
    session.last_x, session.last_y = raw_location.x, raw_location.y
  end
  return session.order[session.target]
end

return view
