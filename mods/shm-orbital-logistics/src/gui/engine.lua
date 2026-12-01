local gui_engine = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local Modal = require('src.gui.modal.modal_gui')
local Amount = require('src.gui.modal.feat.amount_gui')
local Group = require('src.gui.modal.feat.group_gui')
local apply = require('src.gui.modal.shared.apply')
local items_available = require('prototypes.items_available')
local pipette = require('src.gui.modal.shared.pipette')

local engine_api = {}

local engine
local shifts = {}
local popups = {}
local pending = {}

local SHIFT_WIDTH = 560
local POPUP_TICKS = 6

local function amount_key(player_index)
  return 'shm_ol_amount_' .. player_index
end

local function group_key(player_index)
  return 'shm_ol_group_' .. player_index
end

engine_api.model_refresh_all = nil
engine_api.model = nil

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
end

function engine_api.attach(state, data)
  if state and data then
    engine = gui_engine.new(state, data)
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
  return engine:dispatch(name, event)
end

function engine_api.refresh()
  if engine then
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
      platforms = gui_engine.ref({ constants.MODEL_FORCES, player.force.name, 'platforms' }),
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
  if engine_api.model then
    engine_api.model.refresh_force(player.force.name)
  end
  if engine:window_open(engine_api.window_args(player).key) then
    engine_api.close_amount(player.index)
    pipette.release(player)
    engine:close_window(engine_api.window_args(player).key)
    return
  end
  engine:open_window(engine_api.window_args(player))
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

local function amount_slot(player, props)
  if not props.platform then
    return nil
  end
  local slot = engine_api.find_in_window(player,
    'shm_ol_v2_quota_' .. props.platform .. '_' .. props.assignment .. '_' .. props.block .. '__slot_' .. props.pos)
  return slot and slot.valid and slot or nil
end

local function open_popup(player, kind, name, key, props, size)
  engine_api.close_amount(player.index)
  local location = popup_location(player, size[1], size[2], props.anchor)
  local ok, err = pcall(engine.open_window, engine, { host = player.gui.screen, name = name, key = key, props = props })
  local slot = nil
  if kind == 'amount' then
    slot = amount_slot(player, props)
    if slot then
      pcall(function() slot.toggled = true end)
    end
  end
  popups[player.index] = { kind = kind, key = key, slot = slot }
  pending[player.index] = { location = location, deadline = game.tick + POPUP_TICKS }
  if not ok then
    error(err, 0)
  end
end

function engine_api.open_amount(player, props)
  open_popup(player, 'amount', Amount.name, amount_key(player.index), props, { layout.AMOUNT_WIDTH, layout.AMOUNT_HEIGHT })
end

function engine_api.open_group(player, props)
  open_popup(player, 'group', Group.name, group_key(player.index), props, { layout.GROUP_WIDTH, layout.GROUP_HEIGHT })
  apply.focus(player.index, 'shm_ol_group_name')
end

function engine_api.close_amount(player_index)
  local popup = popups[player_index]
  if popup and popup.slot and popup.slot.valid then
    pcall(function() popup.slot.toggled = false end)
  end
  popups[player_index] = nil
  pending[player_index] = nil
  if not engine then
    return
  end
  for _, key in ipairs({ amount_key(player_index), group_key(player_index) }) do
    local id = engine:find_window(key)
    if id then
      engine:destroy(id)
    end
  end
end

function engine_api.place_popups()
  for player_index, request in pairs(pending) do
    local frame = engine and engine:window_element(popups[player_index] and popups[player_index].key or '') or nil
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
  local popup = popups[player_index]
  if not (popup and popup.kind == 'amount' and engine) then
    return false
  end
  local id = engine:find_window(popup.key)
  if not id then
    return false
  end
  local context = engine:context(id)
  apply.board_min(context.props.player, context.props.platform, context.props.assignment, context.props.block, context.props.pos, context:get('value'))
  engine_api.close_amount(player_index)
  return true
end

apply.mount_amount = function(player_index, props)
  local player = game.get_player(player_index)
  if player then
    engine_api.open_amount(player, props)
  end
end
apply.mount_group = function(player_index, props)
  local player = game.get_player(player_index)
  if player then
    engine_api.open_group(player, props)
  end
end
apply.unmount_amount = engine_api.close_amount
apply.popup_element = function(player_index)
  local popup = popups[player_index]
  return popup and engine and engine:window_element(popup.key) or nil
end

function engine_api.window_shift_for_hub(player)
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
  local found = find_named(frame, name)
  if not found then
    local popup = popups[player.index]
    found = popup and engine and find_named(engine:window_element(popup.key), name) or nil
  end
  return found
end

function engine_api.on_init()
  storage.gui_engine = gui_engine.create_state()
  storage.model = { forces = {} }
  engine_api.new(storage.gui_engine, storage.model)
end

function engine_api.on_load()
  engine_api.attach(storage.gui_engine, storage.model)
end

function engine_api.on_configuration_changed()
  storage.gui_engine = storage.gui_engine or gui_engine.create_state()
  storage.model = storage.model or { forces = {} }
  engine = nil
  engine_api.new(storage.gui_engine, storage.model)
  items_available.invalidate()
end

function engine_api.on_tick()
  engine_api.place_popups()
  if game.tick % 60 ~= 0 then
    return
  end
  if engine then
    engine:refresh()
  end
end

function engine_api.on_sim_tick()
  local model = engine_api.model
  if not model then
    return
  end
  model.on_tick()
  engine_api.place_popups()
  if engine then
    engine:refresh()
  end
end

return engine_api
