local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')

local Radio = {
  name = 'Radio',
  props = {
    name = 'shm_ol_radio',
    field = '',
    options = {},
    enabled = true,
    direction = 'horizontal',
  },
  actions = {
    change = function(ctx, event)
      local selected = event.element.tags.option
      if selected == nil then
        return
      end
      if selected == ctx.props.selected then
        event.element.state = true
        return
      end
      ctx:emit('changed', { field = ctx.props.field, selected = selected })
    end,
  },
  render = function(ctx)
    local children = {}
    for index, option in ipairs(ctx.props.options) do
      children[index] = {
        type = 'radiobutton', key = tostring(option.value), name = ctx.props.name .. '__' .. index,
        caption = option.caption, state = option.value == ctx.props.selected,
        enabled = ctx.props.enabled, style = 'radiobutton',
        raise_hover_events = true,
        tags = { option = option.value },
        on_checked_state_changed = 'change',
      }
    end
    return {
      type = 'flow', name = ctx.props.name, direction = ctx.props.direction, raise_hover_events = true,
      style_mods = ctx.props.direction == 'vertical'
        and { vertical_spacing = layout.GAP }
        or { horizontal_spacing = layout.SECTION_GAP, vertical_align = 'center' },
      children = children,
    }
  end,
}

gui.define(Radio.name, Radio)
return Radio
