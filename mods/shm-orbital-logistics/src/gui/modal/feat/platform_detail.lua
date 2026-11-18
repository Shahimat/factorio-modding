-- Feature component: the detail area of one expanded platform row. T2 shows
-- the read-only section preview (group names in hub order); the interactive
-- flow controls (purpose, places, direction/proxy, statuses, warnings,
-- item details) arrive in the next ticket and replace this render.

local gui = require('gui-engine.init')
local box = require('src.gui.modal.components.box')
local constants = require('src.gui.modal.shared.constants')

gui.define('PlatformDetail', {
  props = {
    platform = {},
    width = 0,
  },
  render = function(ctx)
    local platform = ctx.props.platform
    local children = {}
    for _, section in ipairs(platform.sections) do
      children[#children + 1] = box.label(section.group, {
        style_mods = { single_line = false, maximal_width = ctx.props.width },
      })
    end
    if #children == 0 then
      children[1] = box.label({ constants.L .. 'now-nothing' })
    end
    return {
      type = 'flow', name = 'shm_ol_row_detail', direction = 'vertical',
      children = children,
    }
  end,
})
