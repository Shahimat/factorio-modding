-- Clean segmented toggle widget: N mutually exclusive options in a row, the
-- selected one a toggled button with the game's own selected look. No state
-- and no domain knowledge: the selection arrives in props, a click is
-- emitted to the owner as {selected = index} and shows once the owner
-- passes the new selection back.
local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')

local Segment = {
  name = 'Segment',
  props = {
    name = 'shm_ol_segment',
    captions = {},
    selected = 1,
    enabled = true,
    width = 100,
  },
  actions = {
    press = function(ctx, event)
      local index = event.element.tags.segment
      if index == nil or index == ctx.props.selected then
        return
      end
      ctx:emit('changed', { selected = index })
    end,
  },
  render = function(ctx)
    local children = {}
    for index, caption in ipairs(ctx.props.captions) do
      children[#children + 1] = {
        type = 'button', name = ctx.props.name .. '__' .. index,
        caption = caption, toggled = index == ctx.props.selected,
        enabled = ctx.props.enabled,
        tags = { segment = index },
        on_click = 'press',
        style_mods = { width = ctx.props.width, height = layout.ITEM + 6, padding = 2 },
      }
    end
    return {
      type = 'flow', name = ctx.props.name, direction = 'horizontal',
      style_mods = { horizontal_spacing = layout.GAP },
      children = children,
    }
  end,
}

gui.define(Segment.name, Segment)
return Segment
