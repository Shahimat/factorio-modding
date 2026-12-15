local PREVIEW = 'shm_ol_reorder_preview'
local FLOATING = 'shm_ol_reorder_floating'
local SCROLL = 'shm_ol_modal_scroll'
local OMIT = {
  tags = true, tooltip = true, elem_tooltip = true, elem_filters = true, raise_hover_events = true,
  drag_target = true, mouse_button_filter = true, ignored_by_interaction = true,
}

local render = require('gui-engine.render')
local layout = require('src.gui.overview_layout')

local snapshot = {}

function snapshot.owns_shell(frame)
  return frame and frame.valid and frame.type == 'frame' and frame.name == PREVIEW and frame.get_mod() == script.mod_name
end

function snapshot.shell(screen)
  local frame = screen[PREVIEW]
  if frame then
    if snapshot.owns_shell(frame) then return frame end
    return nil
  end
  frame = screen.add{type = 'frame', name = PREVIEW, direction = 'vertical', style = 'invisible_frame', ignored_by_interaction = true}
  frame.visible = false
  return frame
end

local function paint(instances, parent, node, scene)
  if node.kind == 'component' then
    local record = instances[node.id]
    if record then paint(instances, parent, record.view, scene) end
    return
  end
  local real, options = node.element, node.options
  if not (real and real.valid and real.visible) then return end
  local tags = options.tags
  if tags and tags.board_slot and options.style == 'universe_planet_button' then return end
  local only = node.children[1]
  if options.type == 'flow' and #node.children == 1 and only.options and only.options.type == 'choose-elem-button'
    and only.options.tags and only.options.tags.board_slot then
    paint(instances, parent, only, scene)
    return
  end
  if real == scene.original_row then
    scene.floating = parent.add{type = 'frame', name = FLOATING, direction = 'vertical',
      style = 'shm_ol_reorder_card', ignored_by_interaction = true}
    scene.floating.style.size = {scene.width, scene.heights[scene.source_index]}
    parent = scene.floating
  end
  local copy = {ignored_by_interaction = true}
  for field, value in pairs(options) do
    if not OMIT[field] then copy[field] = value end
  end
  copy.style = real.style.name
  if tags and tags.reorder_grip then
    copy.type, copy.style, copy.direction = 'empty-widget', 'draggable_space', nil
  end
  if tags and tags.reorder_kind and not tags.reorder_grip then
    copy.tags = {reorder_kind = tags.reorder_kind, card = tags.card, assignment = tags.assignment, block = tags.block}
  end
  if options.type == 'textfield' or options.type == 'text-box' then copy.text = real.text end
  local element, default = render.create(parent, copy)
  render.patch(element, {}, copy, {}, node.style_mods, default)
  if tags and tags.rejected_assignment then
    scene.rejections = scene.rejections or {}
    scene.rejections[tags.card] = { assignment = tags.rejected_assignment, label = element }
  end
  if real == scene.original_row then scene.row = element end
  if options.name == SCROLL then scene.scroll = element end
  for _, child in ipairs(node.children) do paint(instances, element, child, scene) end
end

function snapshot.show(instances, scene, root_node, marker_offset)
  local shell = scene.preview
  shell.style = scene.frame.style.name
  for k,v in pairs(root_node.style_mods) do shell.style[k] = v end
  for _, child in ipairs(root_node.children) do paint(instances, shell, child, scene) end
  if not (scene.scroll and scene.row) then return false end
  local marker = scene.row.add{type = 'empty-widget', index = 1, ignored_by_interaction = true}
  marker.style.size = {1, 1}
  marker.style.top_margin = marker_offset
  marker.style.bottom_margin = -marker_offset - 1 - layout.GAP
  shell.location, shell.visible = scene.origin, true
  shell.bring_to_front()
  scene.scroll.scroll_to_element(marker, 'top-third')
  scene.frame.visible = false
  return true
end

return snapshot
