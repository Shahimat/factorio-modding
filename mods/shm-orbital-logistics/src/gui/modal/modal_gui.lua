-- The modal window root: title bar, locked viewport, platform list. Data
-- flows in as a resolved model snapshot prop; the component itself holds no
-- domain logic. The title bar and viewport are Modal-specific (the close
-- action is Modal's), so they are built inline instead of shared components.

local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local PlatformList = require('src.gui.modal.feat.platform_list_gui')

local Modal = {
  name = 'Modal',
  props = {
    platforms = {},
    width = 1100,
    height = 800,
  },
  actions = {
    close = function(ctx)
      ctx:close()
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
              props = { platforms = ctx.props.platforms, width = layout.widths(width).cards },
            },
          },
        },
      },
    }
  end,
}

gui.define(Modal.name, Modal)
return Modal
