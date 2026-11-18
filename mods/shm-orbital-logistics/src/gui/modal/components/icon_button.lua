-- Clean icon-button primitive: a sprite-button view fragment with a stable
-- name and fixed size. The click action name is provided by the caller and
-- must exist on the component that owns the built fragment.

local layout = require('logic.overview_layout')

local icon_button = {}

--- A fixed-size sprite button. `opts`: sprite, tooltip, on_click, enabled,
--- style, number.
function icon_button.build(name, sprite, size, opts)
  opts = opts or {}
  return {
    type = 'sprite-button',
    name = name,
    sprite = sprite,
    style = opts.style or 'slot_button',
    tooltip = opts.tooltip,
    enabled = opts.enabled,
    number = opts.number,
    tags = opts.tags,
    on_click = opts.on_click,
    style_mods = { size = size or layout.ITEM },
  }
end

return icon_button
