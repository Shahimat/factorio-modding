-- Clean icon button: a fixed-size sprite button that emits `pressed` to its
-- owner. The button carries no domain knowledge and no element tags.
local gui = require('gui-engine.init')

local IconButton = {
  name = 'IconButton',
  props = {
    sprite = 'utility/questionmark',
    style = 'slot_button',
    tooltip = '',
    size = 32,
    enabled = true,
  },
  actions = {
    press = function(ctx) ctx:emit('pressed') end,
  },
  view = {
    type = 'sprite-button',
    sprite = gui.prop('sprite'),
    style = gui.prop('style'),
    tooltip = gui.prop('tooltip'),
    enabled = gui.prop('enabled'),
    on_click = 'press',
    style_mods = { size = gui.prop('size') },
  },
}

gui.define(IconButton.name, IconButton)
return IconButton
