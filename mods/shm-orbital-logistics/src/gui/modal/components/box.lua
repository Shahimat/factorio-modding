-- Clean primitives at the div/Box level: pure builders of view fragments.
-- They hold no state and know nothing about the domain; anything with
-- behavior belongs to widget/ or feat/.

local box = {}

--- A flow container. `opts`: direction, style_mods, name.
function box.flow(opts, children)
  opts = opts or {}
  return {
    type = 'flow',
    name = opts.name,
    direction = opts.direction or 'horizontal',
    style_mods = opts.style_mods,
    children = children,
  }
end

--- A vertical flow, the common stacking container.
function box.column(opts, children)
  opts = opts or {}
  opts.direction = 'vertical'
  return box.flow(opts, children)
end

--- A caption label. `caption` may be a localised table.
function box.label(caption, opts)
  opts = opts or {}
  return {
    type = 'label',
    name = opts.name,
    caption = caption,
    style = opts.style,
    style_mods = opts.style_mods,
    tooltip = opts.tooltip,
  }
end

--- The window title bar: title, draggable spacer, close button bound to the
--- owning component's `close` action. The spacer's drag_target needs the
--- root element, so the facade assigns it after mount.
function box.title_bar(caption, close_name, close_tooltip)
  return {
    type = 'flow',
    name = 'shm_ol_title_bar',
    direction = 'horizontal',
    children = {
      { type = 'label', caption = caption, style = 'frame_title' },
      { type = 'empty-widget', name = 'shm_ol_drag', style = 'draggable_space_header',
        style_mods = { horizontally_stretchable = true, height = 24 } },
      { type = 'sprite-button', name = close_name, sprite = 'utility/close',
        style = 'frame_action_button', tooltip = close_tooltip, on_click = 'close' },
    },
  }
end

--- A scroll pane locked to vertical scrolling with a reserved gutter, as the
--- overview viewport has always been.
function box.viewport(name, children)
  return {
    type = 'scroll-pane',
    name = name,
    direction = 'vertical',
    style = 'naked_scroll_pane',
    horizontal_scroll_policy = 'never',
    vertical_scroll_policy = 'auto-and-reserve-space',
    style_mods = {
      padding = 0,
      extra_padding_when_activated = 0,
      horizontally_stretchable = true,
      vertically_stretchable = true,
    },
    children = children,
  }
end

return box
