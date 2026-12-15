local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local PlatformList = require('src.gui.modal.feat.platform_list_gui')
local model = require('src.gui.model')
local apply = require('src.gui.modal.shared.apply')
local pipette = require('src.gui.modal.shared.pipette')
local drag = require('src.gui.modal.shared.drag')
local reorder = require('src.gui.modal.shared.reorder')
local hover = require('src.gui.modal.shared.hover')

local function dismiss_inputs(player_index)
  apply.close_amount(player_index)
  drag.cancel(player_index)
  hover.clear(player_index)
  local player = game.get_player(player_index)
  if player then pipette.release(player) end
end

local Modal = {
  name = 'Modal',
  version = 2,
  dismiss_inputs = dismiss_inputs,
  props = {
    force_name = '',
    width = 1100,
    height = 800,
  },
  actions = {
    close = function(ctx)
      reorder.cancel(ctx.player_index, false)
      dismiss_inputs(ctx.player_index)
      ctx:close()
      local player = game.get_player(ctx.player_index)
      if player and player.opened == ctx:element() then player.opened = nil end
    end,
  },
  render = function(ctx)
    local width = ctx.props.width
    return {
      type = 'frame', name = constants.NAME, direction = 'vertical',
      style_mods = {
        left_padding = layout.FRAME_PADDING,
        right_padding = layout.FRAME_PADDING,
        minimal_width = width,
        maximal_width = width,
        minimal_height = ctx.props.height,
        maximal_height = ctx.props.height,
      },
      children = {
        {
          type = 'flow', name = 'shm_ol_title_bar', direction = 'horizontal',
          children = {
            { type = 'label', caption = { constants.PREFIX .. '.panel-title' }, style = 'frame_title' },
            { type = 'empty-widget', name = 'shm_ol_drag', style = 'draggable_space_header',
              style_mods = { horizontally_stretchable = true, height = 24 } },
            { type = 'sprite-button', name = 'shm_ol_modal_close', sprite = 'utility/close',
              style = 'frame_action_button', tooltip = { constants.PREFIX .. '.overview-close' },
              on_click = 'close' },
          },
        },
        {
          type = 'scroll-pane', name = 'shm_ol_modal_scroll', direction = 'vertical',
          style = 'naked_scroll_pane',
          horizontal_scroll_policy = 'never',
          vertical_scroll_policy = 'auto-and-reserve-space',
          style_mods = {
            padding = 0,
            extra_padding_when_activated = 0,
            horizontally_stretchable = true,
            vertically_stretchable = true,
          },
          children = {
            {
              component = PlatformList.name, key = 'list',
              props = {
                force_name = ctx.props.force_name,
                ids = model.force_ref(ctx.props.force_name, 'ids'),
                width = layout.widths(width).cards,
              },
            },
          },
        },
      },
    }
  end,
}

gui.define(Modal.name, Modal)
return Modal
