-- Clean route-loop widget: the schedule loop of one platform row. Data comes
-- entirely in props (the model builder resolves sprites and labels), the
-- widget holds no state and knows nothing about the domain. Every stop is
-- the same slot button; the occupied one is toggled (the game's own
-- selected slot look), arrows join the stops and a closing loop arrow ends
-- the bar. A click on a stop is passed to the owner with its index and
-- name: the owner decides what to do with the place.

local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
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
    local cells = {}
    for index, stop in ipairs(route.stops) do
      local parts = {
        {
          type = 'sprite-button', name = 'shm_ol_route_planet', sprite = stop.sprite,
          style = 'slot_button', toggled = route.active_stop == index,
          tags = { route_stop = index },
          on_click = 'open',
          tooltip = route.active_stop == index
            and { '', stop.label, '\n', { constants.PREFIX .. '.route-here' }, '\n', { constants.PREFIX .. '.route-open' } }
            or { '', stop.label, '\n', { constants.PREFIX .. '.route-open' } },
          style_mods = { size = layout.ROUTE_PLANET, padding = 0 },
        },
      }
      if index < #route.stops or route.loop then
        local leg = index == #route.stops
        local active = route.active_leg == index
        local sprite = (leg and 'shm-ol-route-loop' or 'shm-ol-route-arrow') .. (active and '-active' or '')
        parts[#parts + 1] = {
          type = 'sprite', name = 'shm_ol_route_arrow', sprite = sprite,
          tags = { route_leg = index, route_loop = leg }, resize_to_sprite = false,
          tooltip = active and { constants.PREFIX .. '.route-flying', stop.link, route.stops[index % #route.stops + 1].link }
            or { '', stop.link, ' → ', route.stops[index % #route.stops + 1].link },
          style_mods = {
            width = layout.ROUTE_ARROW,
            height = leg and layout.ROUTE_ARROW or 10,
            stretch_image_to_widget_size = true,
          },
        }
      end
      cells[index] = {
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
    return {
      type = 'table', name = 'shm_ol_route', column_count = widths.columns,
      style_mods = { cell_padding = 0, horizontal_spacing = layout.GAP },
      children = cells,
    }
  end,
}

gui.define(RouteBar.name, RouteBar)
return RouteBar
