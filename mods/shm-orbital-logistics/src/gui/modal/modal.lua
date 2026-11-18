-- The modal window root: title bar, locked viewport, platform list. Data
-- flows in as a resolved model snapshot prop; the component itself holds no
-- domain logic.

local gui = require('gui-engine.init')
local layout = require('logic.overview_layout')
local box = require('src.gui.modal.components.box')
local constants = require('src.gui.modal.shared.constants')

gui.define('Modal', {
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
        box.title_bar({ constants.L .. 'panel-title' }, 'shm_ol_modal_close', { constants.L .. 'overview-close' }),
        box.viewport('shm_ol_modal_scroll', {
          {
            component = 'PlatformList', key = 'list',
            props = { platforms = ctx.props.platforms, width = layout.widths(width).cards },
          },
        }),
      },
    }
  end,
})
