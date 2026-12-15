local SHIFT_WIDTH = 560
local POPUP_TICKS = 6
local REFRESH_TICKS = 60

local gui_engine = require('gui-engine.init')
local native_render = require('gui-engine.render')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local model = require('src.gui.model')
local Modal = require('src.gui.modal.modal_gui')
local Amount = require('src.gui.modal.feat.amount_gui')
local Group = require('src.gui.modal.feat.group_gui')
local apply = require('src.gui.modal.shared.apply')
local reorder = require('src.gui.modal.shared.reorder')
local reorder_view = require('src.gui.modal.shared.reorder_view')
local items_available = require('prototypes.items_available')

local engine_api = {}
local engine
local saved_model
local check_singleplayer_load = true

local function request_focus(player_index, closed, interrupted)
  local requests = saved_model.focus_requests or {}
  local pending = requests[player_index]
  if interrupted then
    requests[player_index] = {interrupted_frame = interrupted, closed = closed}
  elseif type(pending) == 'table' and rawget(pending, 'interrupted_frame') then
    pending.closed = closed or pending.closed
  else
    requests[player_index] = closed or pending or true
  end
  saved_model.focus_requests = requests
end

local window_render = setmetatable({}, { __index = native_render })

function window_render.create(parent, options)
  local element, style = native_render.create(parent, options)
  if options.tags and options.tags.reorder_grip == true then
    local ok, message = pcall(reorder_view.install_grip, element, options)
    if not ok then
      native_render.destroy(element)
      error(message, 0)
    end
  end
  if options.type == 'frame' and not parent.parent then request_focus(element.player_index) end
  return element, style
end

local function amount_key(player_index)
  return 'shm_ol_amount_' .. player_index
end

local function group_key(player_index)
  return 'shm_ol_group_' .. player_index
end

function engine_api.screen_width(player)
  local resolution = player.display_resolution
  local scale = player.display_scale
  if not resolution or not scale or scale <= 0 then
    return nil
  end
  return resolution.width / scale
end

function engine_api.screen_height(player)
  local resolution = player.display_resolution
  local scale = player.display_scale
  if not resolution or not scale or scale <= 0 then
    return nil
  end
  return resolution.height / scale
end

local function find_named(element, name)
  if not (element and element.valid) then
    return nil
  end
  if element.name == name then
    return element
  end
  for _, child in pairs(element.children) do
    local found = find_named(child, name)
    if found then
      return found
    end
  end
  return nil
end

function engine_api.refresh_assignments(force_name, platform_index)
  reorder.cancel_stale(force_name, platform_index)
  model.refresh_watched(force_name, platform_index)
end

function engine_api.new(state, data)
  engine = gui_engine.new(state, data, window_render)
  reorder.attach(engine, request_focus)
  saved_model = data
  model.attach(engine, data)
  apply.refresh_force = engine_api.refresh_assignments
  apply.find_element = engine_api.find_in_window
  apply.popup_element = engine_api.popup_element
  apply.unmount_amount = engine_api.close_amount
  apply.mount_amount = function(player_index, props)
    local player = game.get_player(player_index)
    if player then engine_api.open_amount(player, props) end
  end
  apply.mount_group = function(player_index, props)
    local player = game.get_player(player_index)
    if player then engine_api.open_group(player, props) end
  end
end

function engine_api.attach(state, data)
  if state and data then
    engine_api.new(state, data)
  else
    engine, saved_model = nil, nil
    reorder.attach(nil)
    model.attach(nil, nil)
  end
end

function engine_api.store()
  return engine.store
end

function engine_api.modal_open(player_index)
  return engine ~= nil and engine:window_open(constants.ROOT_KEY .. player_index) or false
end

function engine_api.dispatch(name, event)
  if not engine then
    return false
  end
  model.migrate()
  return engine:dispatch(name, event)
end

function engine_api.refresh()
  if engine then
    model.migrate()
    engine:refresh()
  end
end

function engine_api.ref(path)
  return gui_engine.ref(path)
end

function engine_api.window_args(player)
  local size = layout.window(engine_api.screen_width(player), engine_api.screen_height(player))
  return {
    player_index = player.index,
    host = player.gui.screen,
    name = Modal.name,
    key = constants.ROOT_KEY .. player.index,
    props = {
      force_name = player.force.name,
      width = size and size.width or 1100,
      height = size and size.height or 800,
    },
    center = true,
    drag = 'shm_ol_drag',
  }
end

local function window_args_shifted(player)
  local args = engine_api.window_args(player)
  local height = engine_api.screen_height(player)
  args.props.width = SHIFT_WIDTH
  args.props.height = height and math.floor(height * 0.8) or nil
  return args, height
end

local function close_modal(key)
  local ctx = engine:context(engine:find_window(key))
  Modal.actions.close(ctx)
end

function engine_api.gui_closed(player, element)
  local interrupted = reorder.closing(player.index, element)
  if engine_api.modal_open(player.index) then request_focus(player.index, element or true, interrupted and element) end
end

local function focus_window(player, closed)
  local key = constants.ROOT_KEY .. player.index
  if not engine:window_open(key) then return end
  local frame = engine:window_element(key)
  if not (frame and frame.valid) then return end
  local popup = engine_api.popup_element(player.index)
  if popup and not popup.valid then return end
  local opened = player.opened
  local kind = player.opened_gui_type
  if type(closed) == 'table' and rawget(closed, 'interrupted_frame') then
    if closed.interrupted_frame == frame and (popup or opened or kind and kind ~= defines.gui_type.none) then
      frame.visible = true
    end
    closed = closed.closed
  end
  if opened == (popup or frame) then return end
  if opened ~= frame and (opened or (kind and kind ~= defines.gui_type.none)) then return end
  if popup and (closed == popup or closed == frame) then
    engine_api.close_amount(player.index)
    popup = nil
  elseif not popup and closed == frame then
    close_modal(key)
    return
  end
  local target = popup or frame
  if target.visible and player.opened ~= target then player.opened = target end
end

local function restore_player_window(player)
  if player and engine_api.modal_open(player.index) then
    engine_api.fit_group(player)
    model.refresh_player_details(player)
    request_focus(player.index)
  end
end

function engine_api.on_player_joined_game(event)
  reorder.cancel(event.player_index)
  restore_player_window(game.get_player(event.player_index))
end

local function restore_open_windows()
  reorder.reset()
  for _, player in pairs(game.players) do restore_player_window(player) end
end

function engine_api.toggle_modal(player)
  model.migrate()
  local args = engine_api.window_args(player)
  if engine:window_open(args.key) then
    close_modal(args.key)
    return
  end
  model.refresh_force(player.force.name, player)
  engine:window_location_restore(args.key)
  engine:open_window(args)
  engine_api.window_shift_for_hub(player)
  focus_window(player)
end

local function popup_axis(value, near, far, size, screen_size)
  local start = math.max(near, math.min(value, far - size))
  return math.max(0, math.min(math.floor(start), screen_size - size))
end

local function fit_popup(player, key, ctx, location)
  local screen, scale = player.display_resolution, player.display_scale
  if not (screen and scale and scale > 0) then return end
  local modal = engine:window_element(constants.ROOT_KEY .. player.index)
  local left, top, right, bottom = 0, 0, screen.width, screen.height
  if modal and modal.valid and modal.location then
    local origin = modal.location
    left, top = math.max(left, origin.x), math.max(top, origin.y)
    right = math.min(right, origin.x + math.ceil(modal.style.minimal_width * scale))
    bottom = math.min(bottom, origin.y + math.ceil(modal.style.minimal_height * scale))
  end
  local width, height = layout.AMOUNT_WIDTH, layout.AMOUNT_HEIGHT
  if key == group_key(player.index) then
    width = layout.GROUP_WIDTH
    height = layout.group_height(#ctx.props.groups, (bottom - top) / scale)
    ctx:set('height', height)
  end
  width, height = math.ceil(width * scale), math.ceil(height * scale)
  local anchor = ctx.props.anchor
  local x, y
  if location then
    x, y = location.x, location.y
  elseif anchor then
    local offset = math.ceil((layout.SLOT / 2 + layout.GAP) * scale)
    x = anchor.x - math.floor(width / 2)
    y = anchor.y + offset
    if y + height > bottom then
      y = anchor.y - offset - height
    end
  else
    x = left + math.floor((right - left - width) / 2)
    y = bottom - height - math.ceil(layout.CARD_PADDING * scale)
  end
  saved_model.popup_positions = saved_model.popup_positions or {}
  saved_model.popup_positions[player.index] = {
    key = key, deadline = game.tick + POPUP_TICKS,
    location = {
      x = popup_axis(x, left, right, width, screen.width),
      y = popup_axis(y, top, bottom, height, screen.height),
    },
  }
end

function engine_api.fit_group(player)
  local key = group_key(player.index)
  if not (engine and engine:window_open(key)) then return end
  local ctx = engine:context(engine:find_window(key))
  local frame = ctx:element()
  if not (frame and frame.valid) then return end
  local field = frame.shm_ol_group_name
  if field then ctx:set('text', field.text) end
  fit_popup(player, key, ctx, frame.location)
  if field and not field.valid and (player.opened == frame or player.opened_gui_type == defines.gui_type.none) then
    apply.focus(player.index, 'shm_ol_group_name')
  end
end

local function open_popup(player, name, key, props)
  engine_api.close_amount(player.index)
  local id = engine:open_window({ host = player.gui.screen, name = name, key = key, props = props })
  fit_popup(player, key, engine:context(id))
  request_focus(player.index, true)
end

function engine_api.open_amount(player, props)
  open_popup(player, Amount.name, amount_key(player.index), props)
  model.highlight_amount(player.index, props)
end

function engine_api.open_group(player, props)
  open_popup(player, Group.name, group_key(player.index), props)
  apply.focus(player.index, 'shm_ol_group_name')
end

function engine_api.close_amount(player_index)
  if not engine then return end
  model.migrate()
  if saved_model.popup_positions then saved_model.popup_positions[player_index] = nil end
  local amount = engine:find_window(amount_key(player_index))
  if amount then
    engine:destroy(amount)
    model.highlight_amount(player_index, nil)
  end
  local group = engine:find_window(group_key(player_index))
  if group then engine:destroy(group) end
  if amount or group then request_focus(player_index, true) end
end

function engine_api.place_popups()
  local pending = saved_model and saved_model.popup_positions
  if not pending then return end
  for player_index, request in pairs(pending) do
    local frame = engine:window_element(request.key)
    if frame and frame.valid then
      local location = frame.location
      if not location or location.x ~= request.location.x or location.y ~= request.location.y then
        frame.location = request.location
      end
    end
    if game.tick > request.deadline then
      pending[player_index] = nil
    end
  end
end

function engine_api.confirm_amount(player_index)
  local id = engine and engine:find_window(amount_key(player_index))
  if not id then return false end
  model.migrate()
  apply.confirm_amount(engine:context(id))
  return true
end

function engine_api.popup_element(player_index)
  if not engine then return nil end
  local amount = amount_key(player_index)
  if engine:window_open(amount) then return engine:window_element(amount) end
  local group = group_key(player_index)
  if engine:window_open(group) then return engine:window_element(group) end
end

function engine_api.window_shift_for_hub(player)
  if player.opened_gui_type ~= defines.gui_type.entity then return end
  local entity = player.opened
  if not (entity and entity.valid) or (entity.type ~= 'space-platform-hub' and entity.type ~= 'cargo-landing-pad') then return end
  local key = constants.ROOT_KEY .. player.index
  if not engine_api.window_open(key) or engine:window_location_saved(key) then return end
  model.migrate()
  local args, height = window_args_shifted(player)
  engine:window_location_save(args.key)
  engine:window_set_props(args.key, args.props)
  local frame = engine:window_element(args.key)
  if frame and frame.valid then
    if height then
      frame.location = { x = 0, y = math.max(0, math.floor((height - (args.props.height or 0)) / 2)) }
    else
      frame.location = { x = 0, y = 0 }
    end
  end
end

function engine_api.window_open(key)
  return engine ~= nil and engine:window_open(key) or false
end

function engine_api.window_location_saved(key)
  return engine ~= nil and engine:window_location_saved(key) or false
end

function engine_api.window_set_props(key, props)
  if engine then
    model.migrate()
    engine:window_set_props(key, props)
  end
end

function engine_api.window_location_restore(key)
  if engine then
    engine:window_location_restore(key)
  end
end

function engine_api.find_in_window(player, name)
  local frame = engine and engine:window_element(constants.ROOT_KEY .. player.index) or nil
  return find_named(frame, name) or find_named(engine_api.popup_element(player.index), name)
end

function engine_api.on_init()
  check_singleplayer_load = false
  storage.gui_engine = gui_engine.create_state()
  storage.model = model.create()
  engine_api.new(storage.gui_engine, storage.model)
end

function engine_api.on_load()
  engine_api.attach(storage.gui_engine, storage.model)
end

function engine_api.on_configuration_changed()
  storage.gui_engine = storage.gui_engine or gui_engine.create_state()
  storage.model = storage.model or model.create()
  engine_api.new(storage.gui_engine, storage.model)
  model.migrate()
  items_available.invalidate()
  restore_open_windows()
  check_singleplayer_load = false
end

function engine_api.on_player_changed_force(event)
  reorder.cancel(event.player_index)
  local player = game.get_player(event.player_index)
  if not (engine and player) then return end
  Modal.dismiss_inputs(player.index)
  local key = constants.ROOT_KEY .. player.index
  if not engine:window_open(key) then return end
  model.refresh_force(player.force.name, player)
  engine:window_set_props(key, engine_api.window_args(player).props)
end

function engine_api.on_player_removed(event)
  reorder.cancel(event.player_index, false)
  if not engine then return end
  local index = event.player_index
  model.migrate()
  local key = constants.ROOT_KEY .. index
  engine:close_window(key)
  engine:close_window(amount_key(index))
  engine:close_window(group_key(index))
  Modal.dismiss_inputs(index)
  local root = engine:find_window(key)
  if root then engine:destroy(root) end
  engine.store:set({ 'players', index }, nil)
end

function engine_api.on_player_left_game(event)
  reorder.cancel(event.player_index)
end

function engine_api.groups_recovered(platform)
  if platform.force then
    engine_api.refresh_assignments(platform.force.name, platform.index)
  end
end

local function update_windows(check_each_tick)
  if not engine then return end
  if check_singleplayer_load then
    check_singleplayer_load = false
    if not game.is_multiplayer() then restore_open_windows() end
  end
  engine_api.place_popups()
  if game.tick % REFRESH_TICKS == 0 then
    if not model.refresh_all() then engine_api.refresh() end
  elseif check_each_tick then
    engine_api.refresh()
  end
  local pending = saved_model.focus_requests
  if pending then
    saved_model.focus_requests = nil
    for index, closed in pairs(pending) do
      local player = game.get_player(index)
      if player then focus_window(player, closed) end
    end
  end
end

function engine_api.on_tick()
  update_windows(false)
end

function engine_api.on_sim_tick()
  update_windows(true)
end

return engine_api
