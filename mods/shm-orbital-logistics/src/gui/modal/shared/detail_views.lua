local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')

local views = {}

function views.section(key, children, width)
  return {
    type = 'flow', key = key, direction = 'vertical', raise_hover_events = true,
    style_mods = { vertical_spacing = layout.GAP, width = width },
    children = children,
  }
end

function views.heading(key)
  return {
    type = 'label', key = 'heading', style = 'caption_label', raise_hover_events = true,
    caption = { constants.PREFIX .. '.' .. key },
  }
end

function views.reorder_grip(name, target)
  local tags = { reorder_grip = true }
  for field, value in pairs(target) do tags[field] = value end
  return {
    type = 'flow', direction = 'vertical', key = 'grip', name = name, tags = tags, raise_hover_events = true,
    tooltip = { constants.PREFIX .. '.reorder-tooltip' }, style = 'shm_ol_reorder_grip_flow',
    style_mods = target.reorder_kind == 'block'
      and { minimal_width = layout.REORDER_GRIP, height = layout.REORDER_GRIP, horizontally_stretchable = true }
      or { size = layout.REORDER_GRIP },
  }
end

function views.warning(key, name, caption, width)
  return {
    type = 'label', key = key, name = name, caption = caption, raise_hover_events = true,
    style_mods = { font_color = { 1, 0.3, 0.3 }, single_line = false, maximal_width = width },
  }
end

return views
