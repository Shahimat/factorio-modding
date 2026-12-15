local world = require('world')
local release = {}
local frame, grip, receiver, state
local case_number, serial = 0, 0

local function trace(kind, element)
  if not state then return end
  serial = serial + 1
  helpers.write_file('grip-preview/release-events.jsonl', helpers.table_to_json({
    case_number = case_number, tick = game.tick, serial = serial, kind = kind, element = element and element.name,
    frame = frame.location, destination = state.destination, armed = state.armed, writes = state.writes,
  }) .. '\n', true)
end

function release.create(e)
  world.create(e)
  local screen = game.get_player(e.player_index).gui.screen
  frame = screen.probe_floating_B
  grip = frame.content.header.native_grip
  receiver = screen.add{type = 'sprite-button', name = 'release_receiver', style = 'universe_planet_button',
    visible = false, enabled = true, ignored_by_interaction = false, raise_hover_events = true}
end

local function cover()
  receiver.visible = true
  receiver.bring_to_front()
end

function release.configure(e)
  state = nil
  receiver.visible = false
  local player = game.get_player(e.player_index)
  local mode = ({['shm-preview-native'] = 'upper', ['shm-preview-button'] = 'plain', ['shm-preview-fixed'] = 'hit-control',
    ['shm-preview-sample'] = 'rows'})[e.input_name]
  local headers = world.configure{input_name = mode == 'rows' and 'shm-preview-button' or 'shm-preview-native', player_index = e.player_index}
  case_number = case_number + 1
  state = {mode = mode, scale = player.display_scale, home = frame.location, last = frame.location, destination = 'source',
    headers = headers, armed = false, hit = '', hit_row = '', presses = 0, ended = '', end_tick = -1, writes = 0, locations = 0, top_hovers = 0}
  receiver.style.size = {math.ceil(player.display_resolution.width / state.scale), math.ceil(player.display_resolution.height / state.scale)}
  receiver.location = {0, 0}
  if mode == 'hit-control' then cover() end
  trace('configured')
end

function release.press(e)
  if not state then return end
  state.hit = e.element and e.element.valid and e.element.name or 'world'
  state.hit_row = world.header_at(e.element) or 'outside'
  state.presses = state.presses + 1
  state.press_point = e.cursor_display_location
  if e.element == grip then
    state.armed = true
    state.grab = world.begin_preview(frame, e)
    state.last = state.grab.origin
    state.destination, state.pointer = world.preview_destination(state.last, state.grab, false)
    if state.mode == 'upper' then cover() end
  end
  trace('press', e.element)
end

function release.location(e)
  if state and state.armed and e.element == frame then
    state.last = frame.location
    state.locations = state.locations + 1
    state.destination, state.pointer = world.preview_destination(state.last, state.grab, true)
    if receiver.visible then receiver.bring_to_front() end
  end
  trace('location', e.element)
end

function release.hover(e)
  trace('hover', e.element)
  if not state or not state.armed or e.element ~= receiver or not receiver.visible then return end
  state.top_hovers = state.top_hovers + 1
  state.armed = false
  local pos = frame.location
  local confirmed = pos.x == state.last.x and pos.y == state.last.y
  state.ended, state.end_tick = confirmed and state.destination or 'unconfirmed', game.tick
  if state.ended == 'A' then storage.order, state.writes = 'BAC', state.writes + 1 end
  receiver.visible = false
  world.finish_preview(storage.order)
  trace('finished', e.element)
end

function release.click(e) trace('click', e.element) end
function release.leave(e) trace('leave', e.element) end

function release.observe()
  if not state then return end
  helpers.write_file('grip-preview/passive.json', helpers.table_to_json({
    tick = game.tick, case_number = case_number, serial = serial, mode = state.mode, scale = state.scale,
    home = state.home, frame = frame.location, modal = game.get_player(1).gui.screen.probe_overview.location,
    last = state.last, destination = state.destination, hit = state.hit, hit_row = state.hit_row, presses = state.presses,
    headers = state.headers, press_point = state.press_point, pointer = state.pointer,
    armed = state.armed, ended = state.ended, end_tick = state.end_tick, writes = state.writes, order = storage.order,
    locations = state.locations, top_hovers = state.top_hovers, shown = receiver.visible, floating = frame.visible,
    valid = grip.valid and frame.valid and grip.drag_target == frame, empty_hand = game.get_player(1).is_cursor_empty(),
    tick_handler = script.get_event_handler(defines.events.on_tick) ~= nil,
  }), false)
end

return release
