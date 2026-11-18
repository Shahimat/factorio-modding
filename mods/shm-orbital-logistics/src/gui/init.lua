-- The gui facade for control.lua: owns the engine instance, mounts the
-- modal per player and exposes dispatch/refresh. All component definitions
-- register at require time, on the top level, as the engine requires.

local gui_engine = require('gui-engine.init')
local gui_value = require('gui-engine.value')
local layout = require('logic.overview_layout')
local constants = require('src.gui.modal.shared.constants')

require('src.gui.modal.widget.collapsible')
require('src.gui.modal.widget.route_bar')
require('src.gui.modal.feat.platform_detail')
require('src.gui.modal.feat.platform_row')
require('src.gui.modal.feat.platform_list')
require('src.gui.modal.modal')

local api = {}
local engine
local roots = {}

local function screen_width(player)
  local resolution = player.display_resolution
  local scale = player.display_scale
  if not resolution or not scale or scale <= 0 then
    return nil
  end
  return resolution.width / scale
end

local function screen_height(player)
  local resolution = player.display_resolution
  local scale = player.display_scale
  if not resolution or not scale or scale <= 0 then
    return nil
  end
  return resolution.height / scale
end

--- Attach to existing storage records. Safe in on_load: no defaults, hooks,
--- GUI reads or renders happen here.
function api.new(state, data)
  engine = gui_engine.new(state, data)
  roots = {}
  for _, id in ipairs(gui_value.keys(state.instances)) do
    local record = state.instances[id]
    if record.type == 'Modal' and record.root == id then
      roots[record.player_index] = id
    end
  end
end

function api.store()
  return engine.store
end

function api.dispatch(name, event)
  if not engine then
    return false
  end
  return engine:dispatch(name, event)
end

--- A per-second unconditional pass: repairs externally damaged native trees
--- even when the model content has not changed.
function api.refresh()
  if engine then
    engine:refresh()
  end
end

function api.open(player)
  local size = layout.window(screen_width(player), screen_height(player))
  local id = engine:mount(player.gui.screen, 'Modal', {
    key = constants.ROOT_KEY .. player.index,
    props = {
      platforms = gui_engine.ref({ constants.MODEL_FORCES, player.force.name, 'platforms' }),
      width = size and size.width or 1100,
      height = size and size.height or 800,
    },
  })
  roots[player.index] = id
  local frame = engine:element(id)
  if frame and frame.valid then
    frame.force_auto_center()
    local bar = frame.shm_ol_title_bar
    local drag = bar and bar.shm_ol_drag
    if drag then
      drag.drag_target = frame
    end
  end
  return frame
end

function api.close(player)
  local id = roots[player.index]
  if id then
    engine:close(id)
  end
end

function api.toggle(player)
  local id = roots[player.index]
  if id and engine.state.instances[id] and engine.state.instances[id].open then
    api.close(player)
  else
    api.open(player)
  end
end

return api
