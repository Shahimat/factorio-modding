local RECEIVER = 'shm_ol_reorder_receiver'
local constants = require('src.gui.modal.shared.constants')
local apply = require('src.gui.modal.shared.apply')
local view = require('src.gui.modal.shared.reorder_view')

local reorder = {}
local engine
local request_focus
local transitioning = {}

function reorder.attach(attached, focus)
  engine, request_focus = attached, focus
end

local function current(index)
  return storage.row_drags and storage.row_drags[index]
end

local function take(index)
  local gesture = current(index)
  if gesture then
    storage.row_drags[index] = nil
    if not next(storage.row_drags) then storage.row_drags = nil end
  end
  return gesture
end

local function open_root(index, frame)
  local key = constants.ROOT_KEY .. index
  return engine and frame and frame.valid and engine:window_open(key) and engine:window_element(key) == frame
end

local function identity(tags)
  if not (tags and tags.card and tags.assignment) then return nil end
  if tags.reorder_kind == 'assignment' then
    return {reorder_kind = 'assignment', card = tags.card, assignment = tags.assignment}
  end
  local guard = tags.block_guard
  if tags.reorder_kind == 'block' and tags.block and guard and guard.token ~= nil and guard.group ~= nil then
    return {reorder_kind = 'block', card = tags.card, assignment = tags.assignment, block = tags.block,
      block_guard = {token = guard.token, group = guard.group}}
  end
end

local function same(a, b)
  if not b or a.reorder_kind ~= b.reorder_kind or a.card ~= b.card or a.assignment ~= b.assignment then return false end
  if a.reorder_kind == 'assignment' then return true end
  return a.block == b.block and a.block_guard and b.block_guard
    and a.block_guard.token == b.block_guard.token and a.block_guard.group == b.block_guard.group
end

local function member(order, tags)
  if not tags then return false end
  for _, row in ipairs(order) do if same(tags, row) then return true end end
  return false
end

local function transition(index, frame, callback, ...)
  local previous = transitioning[index]
  transitioning[index] = frame
  local ok, result = pcall(callback, ...)
  transitioning[index] = previous
  return ok, result
end

function reorder.internal_gui_event(index, element)
  return element ~= nil and transitioning[index] == element
end

local function restore(index, g, show, interrupt)
  if not (g and g.native) then return end
  if g.receiver and g.receiver.valid then g.receiver.destroy() end
  local visible = show ~= false and open_root(index, g.frame) == true
  g.restore_visible = visible
  local ok, message = true, nil
  if interrupt and g.hit and g.hit.valid then
    ok, message = pcall(view.interrupt_grip, g.hit, engine)
    if not ok and g.hit.valid then g.hit.destroy() end
  end
  if g.session then
    local restored, why = transition(index, g.frame, view.restore, g.session, visible)
    if not restored then error(why, 0) end
  elseif g.frame and g.frame.valid then
    g.frame.location = g.origin
    g.frame.visible = visible
  end
  if visible and request_focus then
    local player = game.get_player(index)
    if player and not player.opened and player.opened_gui_type == defines.gui_type.none then request_focus(index) end
  end
  if not ok then error(message, 0) end
end

function reorder.cancel(index, show)
  restore(index, take(index), show, true)
end

local function order_matches(player, gesture, order)
  return player and player.force.index == gesture.force and apply.reorder_matches(player, gesture.source, order)
end

function reorder.cancel_stale(force_name, platform_index)
  local gestures = storage.row_drags
  if not gestures then return end
  local force = game.forces[force_name]
  if not force then return end
  for index, gesture in pairs(gestures) do
    if gesture.native and gesture.session and gesture.force == force.index
      and (not platform_index or gesture.source.card == platform_index) then
      if not order_matches(game.get_player(index), gesture, gesture.session.order) then reorder.cancel(index) end
    end
  end
end

function reorder.expire_rejections(force_name, platform_index, ids)
  local gestures = storage.row_drags
  if not gestures then return end
  local force = game.forces[force_name]
  if not force then return end
  for _, gesture in pairs(gestures) do
    local copies = gesture.force == force.index and gesture.session and gesture.session.rejections
    local copy = copies and copies[platform_index]
    if copy and ids[copy.assignment] then
      if copy.label.valid then copy.label.destroy() end
      copies[platform_index] = nil
    end
  end
end

function reorder.reset()
  local gestures = storage.row_drags
  storage.row_drags = nil
  local failure
  for index, g in pairs(gestures or {}) do
    local ok, message = pcall(restore, index, g, nil, false)
    if not ok then failure = failure or message end
  end
  if failure then error(failure, 0) end
end

function reorder.closing(index, element)
  local g = take(index)
  local own = g ~= nil and g.native == true and g.frame == element
  restore(index, g, not own, true)
  return own
end

local function source_of(hit, frame)
  if hit.get_mod() ~= script.mod_name then return end
  local grip
  local parent = hit
  while parent and parent ~= frame do
    if parent.tags.reorder_grip then grip = parent end
    parent = parent.parent
  end
  if grip and parent == frame then return grip, identity(grip.tags) end
end

local function begin(index, player, g, point)
  local screen = player.gui.screen
  local previous = screen[RECEIVER]
  if previous then
    if not (previous.valid and previous.type == 'sprite-button' and previous.get_mod() == script.mod_name) then return false end
    previous.destroy()
    if current(index) ~= g then return false end
  end
  local session = view.begin(engine, player, g.frame, g.hit, g.source, point)
  if current(index) ~= g then
    if session then view.restore(session, g.restore_visible == true and open_root(index, g.frame) == true) end
    return false
  end
  g.session = session
  if not session or not session.order or not member(session.order, g.source) or screen[RECEIVER] then return false end
  local receiver = screen.add{type = 'sprite-button', name = RECEIVER, style = 'universe_planet_button',
    visible = false, raise_hover_events = true, ignored_by_interaction = false}
  if not receiver.valid then return false end
  if current(index) ~= g then
    receiver.destroy()
    return false
  end
  g.receiver = receiver
  receiver.style.size = {math.ceil(player.display_resolution.width / player.display_scale),
    math.ceil(player.display_resolution.height / player.display_scale)}
  receiver.location = {0, 0}
  receiver.visible = true
  if current(index) == g and receiver.valid then receiver.bring_to_front() end
  return true
end

function reorder.press(index, hit, point)
  reorder.cancel(index)
  if not (engine and hit and hit.valid and point) then return false end
  if hit.type ~= 'empty-widget' and hit.type ~= 'flow' and hit.type ~= 'frame' then return false end
  local player = game.get_player(index)
  local frame = player and player.gui.screen[constants.NAME]
  if not (frame and frame.visible and hit.drag_target == frame) then return false end
  local grip, source = source_of(hit, frame)
  if not grip or not open_root(index, frame) then return false end
  apply.click_outside_popup(index, hit)
  if not hit.valid then return true end
  if not source or not same(source, grip.tags) then
    view.interrupt_grip(hit, engine)
    return true
  end
  local origin = frame.location
  local g = {native = true, frame = frame, grip = grip, hit = hit, source = source, force = player.force.index,
    origin = origin, last = origin, press_point = {x = point.x, y = point.y}}
  storage.row_drags = storage.row_drags or {}
  storage.row_drags[index] = g
  local ok, started = transition(index, frame, begin, index, player, g, g.press_point)
  if not ok or not started then
    if current(index) == g then reorder.cancel(index) end
    if not ok then error(started, 0) end
  end
  return true
end

function reorder.click(event)
  local g = current(event.player_index)
  if not g then return false end
  if g.native and event.button == defines.mouse_button_type.left
    and (event.element == g.hit or event.element == g.grip or event.element == g.receiver) then return true end
  reorder.cancel(event.player_index)
  return false
end

function reorder.location(event)
  local index = event.player_index
  local g = current(index)
  if not (g and g.native and g.session and g.receiver and event.element == g.frame) then return end
  if not (g.hit.valid and g.grip.valid and g.receiver.valid and open_root(index, g.frame)) then
    reorder.cancel(index)
    return
  end
  local location = g.frame.location
  local ok, target = pcall(view.move, g.session, location)
  if not ok then
    reorder.cancel(index)
    error(target, 0)
  end
  if current(index) ~= g then return end
  if g.session.stale then
    reorder.cancel(index)
    return
  end
  g.last, g.target = location, identity(target)
  g.receiver.bring_to_front()
end

local function finish(index, g)
  take(index)
  local source, target, order = g.source, g.target, g.session.order
  local pos = g.frame.valid and g.frame.location
  local confirmed = pos and pos.x == g.last.x and pos.y == g.last.y and g.hit.valid and g.grip.valid
    and same(source, g.grip.tags) and open_root(index, g.frame)
  local ok, fresh = true, nil
  if confirmed and target then ok, fresh = pcall(view.move, g.session, pos) end
  restore(index, g, nil, false)
  if not ok then error(fresh, 0) end
  if not confirmed or not target or not same(target, fresh) or target.card ~= source.card or target.reorder_kind ~= source.reorder_kind
    or same(source, target) or not member(order, target) then return end
  if source.reorder_kind == 'block' and (target.assignment ~= source.assignment or target.block == source.block) then return end
  local player = game.get_player(index)
  if not (open_root(index, g.frame) and order_matches(player, g, order)) then return end
  if source.reorder_kind == 'assignment' then
    apply.assignment_move(player, source.card, source.assignment, target.assignment)
  else
    apply.block_move(player, source.card, source.assignment, source.block, source.block_guard, target.block, target.block_guard)
  end
end

function reorder.hover(event)
  local index = event.player_index
  local g = current(index)
  if not (g and g.native and g.session and g.receiver) then return false end
  if not (g.hit.valid and g.receiver.valid and g.frame.valid) then
    reorder.cancel(index)
    return false
  end
  if event.element ~= g.receiver or not g.receiver.visible then return false end
  finish(index, g)
  return true
end

return reorder
