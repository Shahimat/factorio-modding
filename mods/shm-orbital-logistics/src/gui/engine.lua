-- The gui singleton for shm-orbital-logistics: owns the gui-engine
-- instance, mounts the modal per player, exposes the window policy and the
-- per-tick hook for the ui-test-engine simulation driver. control.lua wires
-- Factorio events to these functions declaratively.

local gui_engine = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local Modal = require('src.gui.modal.modal_gui')

local engine_api = {}

local engine -- the live gui-engine instance, set in new/attach
local shifts = {} -- player index -> window location before the hub-open shift

local SHIFT_WIDTH = 560

--- Registered by control.lua: the per-tick model snapshots (model.lua)
--- and the model table itself (model.lua registers engine_api.model).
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

--- Create the engine on a fresh game.
function engine_api.new(state, data)
  engine = gui_engine.new(state, data)
end

--- Re-attach to existing storage records (on_load). Safe: no defaults,
--- hooks, GUI reads or renders happen here.
function engine_api.attach(state, data)
  if state and data then
    engine = gui_engine.new(state, data)
  end
end

function engine_api.store()
  return engine.store
end

function engine_api.dispatch(name, event)
  if not engine then
    return false
  end
  return engine:dispatch(name, event)
end

--- A per-second unconditional pass: repairs externally damaged native
--- trees even when the model content has not changed.
function engine_api.refresh()
  if engine then
    engine:refresh()
  end
end

function engine_api.ref(path)
  return gui_engine.ref(path)
end

--- Доменная декларация модалки: компонент, источник данных, размеры.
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
  -- Окно открывается на свежих данных: на медленных (большими модами)
  -- сейвах первый секундный refresh после загрузки мог ещё не пройти,
  -- и окно показало бы empty-state до первого такта модели.
  if engine_api.model then
    engine_api.model.refresh_force(player.force.name)
  end
  engine:toggle_window(engine_api.window_args(player))
end

--- Сузить модалку под открытое окно хаба и выставить левее.
function engine_api.window_shift_for_hub(player)
  local args, height = window_args_shifted(player)
  -- Положение запоминается до сдвига: его вернёт on_gui_closed.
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

--- Оконные запросы обработчиков событий — обёртки над методом движка:
--- окно закрыто или движок ещё не создан дают false, а не ошибку.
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

--- Элемент по имени внутри модалки игрока.
function engine_api.find_in_window(player, name)
  local frame = engine and engine:window_element(constants.ROOT_KEY .. player.index) or nil
  return find_named(frame, name)
end

--- Доменная декларация жизненного цикла gui: новая игра.
function engine_api.on_init()
  storage.gui_engine = gui_engine.create_state()
  storage.model = { forces = {} }
  engine_api.new(storage.gui_engine, storage.model)
end

--- Доменная декларация жизненного цикла gui: загрузка сохранения.
function engine_api.on_load()
  engine_api.attach(storage.gui_engine, storage.model)
end

--- Доменная декларация жизненного цикла gui: смена конфигурации/версий модов.
function engine_api.on_configuration_changed()
  storage.gui_engine = storage.gui_engine or gui_engine.create_state()
  storage.model = storage.model or { forces = {} }
  engine = nil
  engine_api.new(storage.gui_engine, storage.model)
end

--- Секундный проход движка: ремонт внешне повреждённых деревьев и пр.
--- Гейт по game.tick — как в model.on_tick.
function engine_api.on_tick()
  if game.tick % 60 ~= 0 then
    return
  end
  if engine then
    engine:refresh()
  end
end

--- Per-tick hook для симуляций ui-test-engine: модель (гейт %60 внутри)
--- и проход движка/ремонт. model.lua регистрирует себя в этот контракт
--- со своей стороны; до регистрации хук — no-op.
function engine_api.on_sim_tick()
  local model = engine_api.model
  if not model then
    return
  end
  model.on_tick()
  if engine then
    engine:refresh()
  end
end

return engine_api
