-- Clean icon button: a fixed-size sprite button that emits `pressed` to its
-- owner. The button carries no domain knowledge and no element tags; the
-- optional name lets native tests and the engine address the root element.
local gui = require('gui-engine.init')

local IconButton = {
  name = 'IconButton',
  props = {
    name = '',
    sprite = 'utility/questionmark',
    style = 'slot_button',
    tooltip = '',
    size = 32,
    enabled = true,
  },
  actions = {
    press = function(ctx) ctx:emit('pressed') end,
  },
  render = function(ctx)
    local props = ctx.props
    return {
      type = 'sprite-button',
      name = props.name ~= '' and props.name or nil,
      sprite = props.sprite,
      style = props.style,
      tooltip = props.tooltip,
      enabled = props.enabled,
      raise_hover_events = true,
      on_click = 'press',
      style_mods = { size = props.size },
    }
  end,
}

gui.define(IconButton.name, IconButton)
return IconButton
