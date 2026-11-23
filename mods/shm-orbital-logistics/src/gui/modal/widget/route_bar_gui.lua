-- Clean route-loop widget: the schedule loop of one platform row. Data comes
-- entirely in props (the model builder resolves sprites and labels), the
-- widget holds no state and knows nothing about the domain. Geometry matches
-- the proven contract: 32px planets, a concentric 40px ring on the occupied
-- planet, arrows between stops and a closing loop arrow.

local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')

local RouteBar = {
  name = 'RouteBar',
  props = {
    route = { stops = {}, loop = false },
    width = 0,
  },
  render = function(ctx)
    local route = ctx.props.route
    local widths = layout.route(ctx.props.width)
    local outset = (layout.ROUTE_RING - layout.ROUTE_PLANET) / 2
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
      local here = route.active_stop == index
      local parts = {
        {
          type = 'flow', name = 'shm_ol_route_image', direction = 'horizontal',
          style_mods = { size = layout.ROUTE_PLANET, horizontal_spacing = 0, vertical_align = 'top' },
          children = {
            {
              type = 'sprite-button', name = 'shm_ol_route_planet', sprite = stop.sprite,
              style = here and 'shm_ol_route_planet_active' or 'slot_button',
              tags = { route_stop = index },
              tooltip = here and { '', stop.label, '\n', { constants.PREFIX .. '.route-here' } } or stop.label,
              style_mods = { size = layout.ROUTE_PLANET, padding = 0 },
            },
            {
              -- A separate overlay does not change the planet's own size or
              -- scale; its total width with margins is zero, so arrows stay.
              type = 'sprite', name = 'shm_ol_route_planet_ring',
              sprite = 'shm-ol-route-planet-ring', visible = here,
              ignored_by_interaction = true, resize_to_sprite = false,
              style_mods = {
                size = layout.ROUTE_RING,
                margin = { -outset, -outset, -outset, -layout.ROUTE_PLANET - outset },
                stretch_image_to_widget_size = true,
              },
            },
          },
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
