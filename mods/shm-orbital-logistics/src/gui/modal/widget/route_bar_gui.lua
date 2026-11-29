-- Clean route-loop widget: the schedule loop of one platform row. Data comes
-- entirely in props (the model builder resolves sprites and labels), the
-- widget holds no state and knows nothing about the domain. Every stop is
-- the same slot button; the occupied one is toggled (the game's own
-- selected slot look), arrows join the stops and a closing loop arrow ends
-- the bar. A loop that does not fit the header width in one line is shown
-- as a window (decision of the owner, 2026-11-29): the current orbit — in
-- flight the last visited stop — in the centre, three stops with arrows on
-- each side, the schedule closing into a circle; a leading arrow marks the
-- continuation before the window. A click on a stop is passed to the owner
-- with its index and name: the owner decides what to do with the place.

local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local route_logic = require('src.gui.overview_route')
local constants = require('src.gui.modal.shared.constants')

local RouteBar = {
  name = 'RouteBar',
  props = {
    route = { stops = {}, loop = false },
    width = 0,
  },
  actions = {
    open = function(ctx, event)
      local index = event.element.tags.route_stop
      local stop = ctx.props.route.stops[index]
      if stop then
        ctx:emit('pressed', { index = index, name = stop.name })
      end
    end,
  },
  render = function(ctx)
    local route = ctx.props.route
    local widths = layout.route(ctx.props.width)
    if #route.stops == 0 then
      return {
        type = 'flow', name = 'shm_ol_route', direction = 'horizontal',
        children = {
          { type = 'sprite', name = 'shm_ol_route_none', sprite = 'utility/questionmark',
            tooltip = { constants.PREFIX .. '.route-none' }, style_mods = { size = layout.ROUTE_PLANET } },
        },
      }
    end
    local count = #route.stops
    local function stop_node(index)
      local stop = route.stops[index]
      return {
        type = 'sprite-button', name = 'shm_ol_route_planet', sprite = stop.sprite,
        style = 'slot_button', toggled = route.active_stop == index,
        tags = { route_stop = index, route_place = stop.name },
        on_click = 'open',
        -- The stops raise hover so that the pipette key finds the stop under
        -- the cursor (shared/hover).
        raise_hover_events = true,
        tooltip = route.active_stop == index
          and { '', stop.label, '\n', { constants.PREFIX .. '.route-here' }, '\n', { constants.PREFIX .. '.route-open' } }
          or { '', stop.label, '\n', { constants.PREFIX .. '.route-open' } },
        style_mods = { size = layout.ROUTE_PLANET, padding = 0 },
      }
    end
    local function arrow_node(from, closing, active)
      local stop = route.stops[from]
      local sprite = (closing and 'shm-ol-route-loop' or 'shm-ol-route-arrow') .. (active and '-active' or '')
      return {
        type = 'sprite', name = 'shm_ol_route_arrow', sprite = sprite,
        tags = { route_leg = from, route_loop = closing }, resize_to_sprite = false,
        -- The leg in words: the names of its two planets as text, with the
        -- active leg named as the flight (no planet icons in tooltips).
        tooltip = active and { constants.PREFIX .. '.route-flying', stop.label, route.stops[from % count + 1].label }
          or { '', stop.label, ' → ', route.stops[from % count + 1].label },
        style_mods = {
          width = layout.ROUTE_ARROW,
          height = closing and layout.ROUTE_ARROW or 10,
          stretch_image_to_widget_size = true,
        },
      }
    end
    -- Одна ячейка: планета и, если за ней идёт стрелка, — стрелка до
    -- следующей остановки.
    local function stop_cell(index, with_arrow)
      local parts = { stop_node(index) }
      if with_arrow then
        parts[#parts + 1] = arrow_node(index, index == count, route.active_leg == index)
      end
      return {
        type = 'flow', direction = 'horizontal',
        style_mods = {
          width = widths.cell,
          height = layout.ROUTE_PLANET,
          horizontal_spacing = layout.GAP,
          vertical_align = 'center',
        },
        children = parts,
      }
    end
    -- Окно длинного цикла: в строку заголовка весь цикл не влезает. Центр —
    -- текущая орбита, в полёте — начало выделенного плеча (последняя
    -- посещённая); за последней остановкой окна цикл замыкается на первую.
    local center = route.active_stop or route.active_leg or 1
    local visible = count > widths.columns
      and route_logic.window(count, center, layout.route_reach(widths.columns)) or nil
    if visible then
      local leading = (visible[1] - 2) % count + 1
      local cells = {{
        -- Ведущая стрелка: продолжение цикла перед окном.
        type = 'flow', direction = 'horizontal',
        style_mods = { width = layout.ROUTE_ARROW, height = layout.ROUTE_PLANET, vertical_align = 'center' },
        children = { arrow_node(leading, false, route.active_leg == leading) },
      }}
      for _, index in ipairs(visible) do
        cells[#cells + 1] = stop_cell(index, true)
      end
      return {
        type = 'flow', name = 'shm_ol_route', direction = 'horizontal',
        style_mods = { horizontal_spacing = layout.GAP, vertical_align = 'center' },
        children = cells,
      }
    end
    local cells = {}
    for index = 1, count do
      cells[index] = stop_cell(index, index < count or route.loop)
    end
    return {
      type = 'table', name = 'shm_ol_route', column_count = widths.columns,
      style_mods = { cell_padding = 0, horizontal_spacing = layout.GAP },
      children = cells,
    }
  end,
}

gui.define(RouteBar.name, RouteBar)
return RouteBar
