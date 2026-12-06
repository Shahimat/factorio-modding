local gui = require('gui-engine.init')
local constants = require('src.gui.modal.shared.constants')
local PlatformRow = require('src.gui.modal.feat.platform_row_gui')
local model = require('src.gui.model')

local PlatformList = {
  name = 'PlatformList',
  props = {
    ids = {},
    force_name = '',
    width = 0,
  },
  render = function(ctx)
    local children = {}
    local force_name = ctx.props.force_name
    for _, index in ipairs(ctx.props.ids or {}) do
      children[#children + 1] = {
        component = PlatformRow.name,
        key = index,
        props = {
          force_name = force_name, width = ctx.props.width,
          header = model.row_ref(force_name, index, 'header'),
          expanded = model.expanded_ref(ctx.player_index, force_name, index),
        },
      }
    end
    if #children == 0 then
      children[1] = { type = 'label', caption = { constants.PREFIX .. '.overview-empty' } }
    end
    return {
      type = 'flow', name = 'shm_ol_rows', direction = 'vertical',
      style_mods = {
        horizontally_stretchable = true,
        vertically_stretchable = true,
        vertical_spacing = 6,
      },
      children = children,
    }
  end,
}

gui.define(PlatformList.name, PlatformList)
return PlatformList
