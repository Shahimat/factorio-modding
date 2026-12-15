local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local IconButton = require('src.gui.modal.components.icon_button_gui')
local RouteBar = require('src.gui.modal.widget.route_bar_gui')
local PlatformDetail = require('src.gui.modal.feat.platform_detail_gui')
local model = require('src.gui.model')

local PlatformRow = {
  name = 'PlatformRow',
  props = {
    header = {},
    force_name = '',
    expanded = false,
    width = 0,
  },
  actions = {
    toggle = function(ctx)
      model.set_expanded(ctx.player_index, ctx.props.force_name, ctx.props.header.index, not ctx.props.expanded)
    end,
    open_hub = function(ctx)
      local player = game.get_player(ctx.player_index)
      local platform = player and player.force.platforms[ctx.props.header.index]
      local hub = platform and platform.valid and platform.hub
      if player and hub and hub.valid then
        local kind = player.controller_type
        if kind == defines.controllers.character or kind == defines.controllers.remote then
          player.set_controller({ type = defines.controllers.remote, surface = hub.surface, position = hub.position })
        end
        player.opened = hub
      end
    end,
    open_planet = function(ctx, event)
      local player = game.get_player(ctx.player_index)
      local planet = player and game.planets[event.payload.name] or nil
      local surface = planet and planet.surface or nil
      if player and surface then
        local position = { 0, 0 }
        if player.controller_type == defines.controllers.character and player.character
          and player.character.surface == surface then
          position = player.character.position
        end
        local overview = player.gui.screen[constants.NAME]
        local was_open = overview and player.opened == overview
        player.set_controller({ type = defines.controllers.remote, surface = surface, position = position })
        if was_open and not player.opened then player.opened = overview end
      end
    end,
  },
  render = function(ctx)
    local platform = ctx.props.header
    local expanded = ctx.props.expanded
    local toggle_sprite = expanded and 'utility/collapse' or 'utility/expand'
    local toggle_key = expanded and 'collapse' or 'expand'
    local header = {
      type = 'flow', name = 'shm_ol_row_header', direction = 'horizontal',
      style_mods = { horizontal_spacing = layout.HEADER_GAP, vertical_align = 'center' },
      children = {
        {
          type = 'sprite-button', name = 'shm_ol_row_toggle', sprite = toggle_sprite,
          tooltip = { constants.PREFIX .. '.' .. toggle_key }, on_click = 'toggle',
          style_mods = { size = layout.TOGGLE },
        },
        {
          component = IconButton.name, key = 'icon',
          props = {
            sprite = 'item/space-platform-hub', size = layout.CARD_ICON,
            tooltip = { constants.PREFIX .. '.card-open', platform.name },
          },
          on = { pressed = 'open_hub' },
        },
        {
          type = 'button', name = 'shm_ol_row_name', caption = platform.name,
          tooltip = { constants.PREFIX .. '.card-open', platform.name }, on_click = 'open_hub',
          style_mods = { width = layout.NAME, horizontal_align = 'left' },
        },
        { component = RouteBar.name, key = 'route', props = { route = platform.route, width = ctx.props.width },
          on = { pressed = 'open_planet' } },
      },
    }
    local children = { header }
    if expanded then
      children[2] = {
        component = PlatformDetail.name, key = 'detail',
        props = {
          platform_index = platform.index, force_name = ctx.props.force_name, width = ctx.props.width,
          rows = model.detail_ref(ctx.props.force_name, platform.index, 'list'),
          warnings = model.detail_ref(ctx.props.force_name, platform.index, 'warnings'),
        },
      }
    end
    return {
      type = 'frame', name = 'shm_ol_row_' .. platform.index,
      style = 'inside_shallow_frame_with_padding', direction = 'vertical',
      style_mods = { width = ctx.props.width, padding = layout.CARD_PADDING },
      children = {
        {
          type = 'flow', name = 'shm_ol_row_body', direction = 'vertical',
          style_mods = { vertical_spacing = layout.HEADER_GAP },
          children = children,
        },
      },
    }
  end,
}

gui.define(PlatformRow.name, PlatformRow)
return PlatformRow
