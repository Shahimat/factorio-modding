-- Clean caption label: a display-only label with optional style, tooltip
-- and element name. It raises hover events: shared/drag ends a stale slot
-- drag as soon as the cursor reaches any label of the modal.
local gui = require('gui-engine.init')

local Label = {
  name = 'Label',
  props = {
    caption = '',
    name = '',
    style = '',
    style_mods = {},
    tooltip = '',
  },
  render = function(ctx)
    local props = ctx.props
    return {
      type = 'label',
      name = props.name ~= '' and props.name or nil,
      caption = props.caption,
      style = props.style ~= '' and props.style or nil,
      tooltip = props.tooltip ~= '' and props.tooltip or nil,
      raise_hover_events = true,
      style_mods = props.style_mods,
    }
  end,
}

gui.define(Label.name, Label)
return Label
