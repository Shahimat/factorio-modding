-- Feature component: the clean list widget — one row fragment per platform
-- snapshot. The widget holds no state; rows are feat components keyed by
-- platform index.

local gui = require('gui-engine.init')
local constants = require('src.gui.modal.shared.constants')
local PlatformRow = require('src.gui.modal.feat.platform_row_gui')

local PlatformList = {
  name = 'PlatformList',
  props = {
    platforms = {},
    width = 0,
  },
  render = function(ctx)
    local children = {}
    for _, platform in ipairs(ctx.props.platforms) do
      children[#children + 1] = {
        component = PlatformRow.name,
        key = platform.index,
        props = { platform = platform, width = ctx.props.width },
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
