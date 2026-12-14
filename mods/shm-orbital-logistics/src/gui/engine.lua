local SHIFT_WIDTH = 560
local POPUP_TICKS = 6
local REFRESH_TICKS = 60

local gui_engine = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local model = require('src.gui.model')
local Modal = require('src.gui.modal.modal_gui')
local Amount = require('src.gui.modal.feat.amount_gui')
local Group = require('src.gui.modal.feat.group_gui')
local apply = require('src.gui.modal.shared.apply')
local items_available = require('prototypes.items_available')

local engine_api = {}
local engine
local saved_model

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

function engine_api.new(state, data)
  engine = gui_engine.new(state, data)
  saved_model = data
  model.attach(engine, data)
  apply.refresh_force = model.refresh_watched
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

function engine_api.toggle_modal(player)
  model.migrate()
  local args = engine_api.window_args(player)
  if engine:window_open(args.key) then
    Modal.actions.close(engine:context(engine:find_window(args.key)))
    return
  end
  model.refresh_force(player.force.name, player)
  engine:open_window(args)
end

local function popup_location(player, width, height, anchor)
  local modal = engine:window_element(constants.ROOT_KEY .. player.index)
  local left, top, right, bottom = 0, 0, 0, 0
  if modal and modal.valid and modal.location then
    left, top = modal.location.x, modal.location.y
    right = left + (modal.style.minimal_width or width)
    bottom = top + (modal.style.minimal_height or height)
  end
  local x, y
  if anchor then
    x = anchor.x - math.floor(width / 2)
    y = anchor.y + math.floor(layout.SLOT / 2) + layout.GAP
    if y + height > bottom then
      y = anchor.y - math.floor(layout.SLOT / 2) - layout.GAP - height
    end
  else
    x = left + math.floor((right - left - width) / 2)
    y = bottom - height - layout.CARD_PADDING
  end
  return {
    x = math.max(left, math.min(x, right - width)),
    y = math.max(top, math.min(y, bottom - height)),
  }
end

local function open_popup(player, name, key, props, size)
  engine_api.close_amount(player.index)
  local location = popup_location(player, size[1], size[2], props.anchor)
  engine:open_window({ host = player.gui.screen, name = name, key = key, props = props })
  saved_model.popup_positions = saved_model.popup_positions or {}
  saved_model.popup_positions[player.index] = { key = key, location = location, deadline = game.tick + POPUP_TICKS }
end

function engine_api.open_amount(player, props)
  open_popup(player, Amount.name, amount_key(player.index), props, { layout.AMOUNT_WIDTH, layout.AMOUNT_HEIGHT })
  model.highlight_amount(player.index, props)
end

function engine_api.open_group(player, props)
  open_popup(player, Group.name, group_key(player.index), props, { layout.GROUP_WIDTH, layout.GROUP_HEIGHT })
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
  return engine:window_element(amount_key(player_index)) or engine:window_element(group_key(player_index))
end

function engine_api.window_shift_for_hub(player)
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
end

function engine_api.on_player_changed_force(event)
  local player = game.get_player(event.player_index)
  if not (engine and player) then return end
  Modal.dismiss_inputs(player.index)
  local key = constants.ROOT_KEY .. player.index
  if not engine:window_open(key) then return end
  model.refresh_force(player.force.name, player)
  engine:window_set_props(key, engine_api.window_args(player).props)
end

function engine_api.on_player_removed(event)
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

function engine_api.groups_recovered(platform)
  if platform.force then
    model.refresh_watched(platform.force.name, platform.index)
  end
end

local function update_windows(check_each_tick)
  if not engine then return end
  engine_api.place_popups()
  if game.tick % REFRESH_TICKS == 0 then
    if model.refresh_all() then return end
  elseif not check_each_tick then
    return
  end
  engine_api.refresh()
end

function engine_api.on_tick()
  update_windows(false)
end

function engine_api.on_sim_tick()
  update_windows(true)
end

return engine_api
