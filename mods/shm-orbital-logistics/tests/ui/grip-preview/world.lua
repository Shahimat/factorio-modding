local ROW_HEIGHT = 80
local ROW_WIDTH = 340
local PADDING = 8
local LIST_INSET = 4
local CARD_PADDING = 4
local HEADER_HEIGHT = 26
local TITLE_HEIGHT = 32
local MODES = {['shm-preview-native'] = 'native', ['shm-preview-button'] = 'button', ['shm-preview-fixed'] = 'fixed'}
local CARDS = {
  A = { title = 'A   Iron plates', color = {0, 1, 1}, items = {{'iron-plate', 80}, {'steel-plate', 20}} },
  B = { title = 'B   Gear wheels', color = {1, 0, 1}, items = {{'iron-gear-wheel', 200}, {'copper-cable', 60}} },
  C = { title = 'C   Circuits', color = {1, 0.8, 0.3}, items = {{'electronic-circuit', 40}, {'copper-plate', 10}} },
}

local world = {}
local modal, scroll, list, overlay, floating_grip, control_grip, home, headers, grab
local mode, gesture, pressed, candidate_y, case_number = '', nil, false, nil, 0
local sequence, event_serial, moves, locations, layout_reads = 0, 0, 0, 0, 0
local ended = 'none'

local function card(parent, name, id, floating)
  local spec = CARDS[id]
  local frame = parent.add{type = 'frame', name = name, direction = 'vertical', style = 'inside_deep_frame'}
  frame.style.size = {ROW_WIDTH, ROW_HEIGHT}
  frame.style.padding = CARD_PADDING
  local content = frame.add{type = 'flow', name = 'content', direction = 'vertical'}
  content.style.vertical_spacing = 2
  local header = content.add{type = 'flow', name = 'header', direction = 'horizontal',
    tags = {row = id}, raise_hover_events = true}
  header.style.size = {ROW_WIDTH - 2 * CARD_PADDING, HEADER_HEIGHT}
  header.style.vertical_align = 'center'
  local grip
  if floating then
    grip = header.add{type = 'empty-widget', name = 'native_grip', style = 'draggable_space', raise_hover_events = true}
    grip.drag_target = frame
  else
    grip = header.add{type = 'sprite-button', name = 'button_grip', style = 'universe_planet_button', raise_hover_events = true}
    local stripes = grip.add{type = 'empty-widget', style = 'draggable_space', ignored_by_interaction = true}
    stripes.style.size = {38, 22}
  end
  grip.style.size = {44, 24}
  local title = header.add{type = 'label', name = 'name_' .. id, caption = spec.title,
    raise_hover_events = not floating, ignored_by_interaction = floating}
  title.style.font_color = spec.color
  title.style.font = 'default-bold'
  title.style.width = 200
  local slots = content.add{type = 'flow', direction = 'horizontal', ignored_by_interaction = true}
  slots.style.horizontal_spacing = 0
  for index = 1, 7 do
    local item = spec.items[index]
    slots.add{type = 'sprite-button', style = 'slot_button', sprite = item and 'item/' .. item[1],
      number = item and item[2], ignored_by_interaction = true}
  end
  return frame, grip
end

local function layout_order()
  return list.A.get_index_in_parent() < list.B.get_index_in_parent() and 'ABC' or 'BAC'
end

local function layout(order)
  if layout_order() ~= order then list.swap_children(list.A.get_index_in_parent(), list.B.get_index_in_parent()) end
end

local function contains(rect, point)
  return point.x >= rect.x and point.x < rect.x + rect.width
    and point.y >= rect.y and point.y < rect.y + rect.height
end

function world.begin_preview(frame, event)
  return {cursor = event.cursor_display_location, origin = frame.location}
end

function world.preview_destination(position, start, shift)
  local pointer = {
    x = start.cursor.x + position.x - start.origin.x,
    y = start.cursor.y + position.y - start.origin.y,
  }
  local over_a = contains(headers.A, pointer)
  if shift then layout(over_a and 'BAC' or 'ABC') end
  local destination = over_a and 'A' or contains(headers.B, pointer) and 'source' or 'outside'
  return destination, pointer
end

function world.finish_preview(order)
  overlay.visible = false
  list.B.content.visible = true
  layout(order)
end

function world.create(event)
  local player = game.get_player(event.player_index)
  modal = player.gui.screen.add{type = 'frame', name = 'probe_overview', direction = 'vertical'}
  modal.style.padding = PADDING
  local body = modal.add{type = 'flow', direction = 'vertical'}
  body.style.vertical_spacing = 0
  local title = body.add{type = 'label', caption = 'Logistic groups', style = 'frame_title'}
  title.style.size = {ROW_WIDTH, TITLE_HEIGHT}
  title.style.font_color = {0, 1, 0}
  scroll = body.add{type = 'scroll-pane', style = 'naked_scroll_pane', direction = 'vertical',
    horizontal_scroll_policy = 'never', vertical_scroll_policy = 'auto-and-reserve-space'}
  scroll.style.size = {ROW_WIDTH + 20, 3 * ROW_HEIGHT}
  scroll.style.padding = 0
  scroll.style.extra_padding_when_activated = 0
  list = scroll.add{type = 'flow', direction = 'vertical'}
  list.style.vertical_spacing = 0
  local spacer = list.add{type = 'empty-widget', name = 'spacer'}
  spacer.style.size = {ROW_WIDTH, ROW_HEIGHT}
  card(list, 'A', 'A')
  local _, grip = card(list, 'B', 'B')
  control_grip = grip
  card(list, 'C', 'C')
  overlay, floating_grip = card(player.gui.screen, 'probe_floating_B', 'B', true)
  player.opened = modal
  storage.order = 'ABC'
  log('GRIP_PREVIEW ready')
end

local function trace(kind, element)
  if not home then return end
  event_serial = event_serial + 1
  helpers.write_file('grip-preview/events.jsonl', helpers.table_to_json({
    serial = event_serial, case_number = case_number, tick = game.tick, event = kind, element = element and element.name,
    frame = overlay.location, modal = modal.location, armed = gesture ~= nil, ended = ended,
    layout = layout_order(), order = storage.order, writes = moves,
  }) .. '\n', true)
end

function world.configure(event)
  local player = game.get_player(event.player_index)
  local scale = player.display_scale
  case_number = case_number + 1
  mode = MODES[event.input_name]
  gesture, pressed, candidate_y, grab = nil, false, nil, nil
  ended, moves, locations, layout_reads = 'none', 0, 0, 0
  storage.order = 'ABC'
  layout('ABC')
  list.spacer.visible = scale > 1
  if list.spacer.visible then scroll.scroll_to_bottom() else scroll.scroll_to_top() end
  local x, y = scale > 1 and 245 or 180, scale > 1 and 105 or 125
  modal.location = {x, y}
  home = {x = x + math.floor(PADDING * scale), y = y + math.floor((PADDING + TITLE_HEIGHT + ROW_HEIGHT) * scale)}
  local left = x + (PADDING + LIST_INSET + CARD_PADDING) * scale
  local top = y + (PADDING + TITLE_HEIGHT + LIST_INSET + CARD_PADDING) * scale
  local width, height = (ROW_WIDTH - 2 * CARD_PADDING) * scale, HEADER_HEIGHT * scale
  headers = {
    A = {x = left, y = top, width = width, height = height},
    B = {x = left, y = top + ROW_HEIGHT * scale, width = width, height = height},
  }
  list.B.content.visible = mode == 'button'
  overlay.visible = mode ~= 'button'
  overlay.location = home
  if overlay.visible then overlay.bring_to_front() end
  trace('configured', nil)
  return headers
end

function world.header_at(element)
  local row
  while element and element.valid and element ~= modal do
    if not row then row = element.tags.row end
    element = element.parent
  end
  if element == modal then return row end
end

function world.press(event)
  local grip = mode == 'button' and control_grip or floating_grip
  gesture = nil
  if event.element == grip then
    pressed, ended = true, 'none'
    gesture = {grip = grip}
    if mode ~= 'button' then grab = world.begin_preview(overlay, event) end
  end
  trace('press', event.element)
end

function world.click(event)
  if gesture then gesture, ended = nil, 'click' end
  trace('click', event.element)
end

function world.hover(event)
  if gesture then
    if event.element == gesture.grip then
      gesture.away, gesture.target, gesture.target_tick = false, nil, nil
    elseif gesture.away then
      gesture.target, gesture.target_tick = world.header_at(event.element), event.tick
    end
  end
  trace('hover', event.element)
end

function world.leave(event)
  if gesture and event.element == gesture.grip then
    if gesture.away then
      local valid_drop = gesture.target == 'A' and gesture.target_tick == event.tick
      gesture = nil
      if valid_drop then
        storage.order, moves, ended = 'BAC', moves + 1, 'drop-A'
        layout(storage.order)
      else
        ended = 'cancel'
      end
    else
      gesture.away = true
    end
  end
  trace('leave', event.element)
end

function world.location(event)
  if not home then return end
  if event.element == overlay then
    locations = locations + 1
    if grab then
      local position = overlay.location
      layout_reads = layout_reads + 1
      candidate_y = position.y
      world.preview_destination(position, grab, mode == 'native')
    end
  end
  trace('location', event.element)
end

function world.sample(event)
  if not home then return end
  local player = game.get_player(event.player_index)
  sequence = sequence + 1
  local observation = {
    sequence = sequence, event_serial = event_serial, case_number = case_number, tick = game.tick, mode = mode, scale = player.display_scale,
    frame_id = overlay.index, frame = overlay.location, modal = modal.location, home = home, row_height = ROW_HEIGHT,
    order = storage.order, layout = layout_order(), writes = moves, armed = gesture ~= nil, pressed = pressed,
    ended = ended, location_events = locations, layout_reads = layout_reads, candidate_y = candidate_y,
    empty_hand = player.is_cursor_empty(), scrolled_fixture = list.spacer.visible,
    tick_handler = script.get_event_handler(defines.events.on_tick) ~= nil,
  }
  helpers.write_file('grip-preview/sample.json', helpers.table_to_json(observation), false)
end

return world
