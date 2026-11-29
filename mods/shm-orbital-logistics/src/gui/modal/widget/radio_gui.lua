-- Clean radio group widget: N mutually exclusive options, each a native
-- radiobutton with a caption. No state and no domain knowledge: the selection
-- arrives in props, a change is emitted to the owner as {selected = index}.
-- The game does not group radiobuttons: a click checks the clicked one on
-- its own, and a script write that unchecks the former one raises no event
-- (engine-ui-simulations). So the owner passes the new selection back, and
-- a click on the already selected option changes nothing. The direction
-- prop lays the options out in a row or in a column: the owner sets it by
-- the width it has (decision of the owner, 2026-11-29 — a column when the
-- row does not fit).
local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')

local Radio = {
  name = 'Radio',
  props = {
    name = 'shm_ol_radio',
    captions = {},
    selected = 1,
    enabled = true,
    direction = 'horizontal',
  },
  actions = {
    change = function(ctx, event)
      local index = event.element.tags.option
      if index == nil then
        return
      end
      if index == ctx.props.selected then
        event.element.state = true
        return
      end
      ctx:emit('changed', { selected = index })
    end,
  },
  render = function(ctx)
    local children = {}
    for index, caption in ipairs(ctx.props.captions) do
      children[index] = {
        type = 'radiobutton', name = ctx.props.name .. '__' .. index,
        caption = caption, state = index == ctx.props.selected,
        enabled = ctx.props.enabled,
        raise_hover_events = true,
        tags = { option = index },
        on_checked_state_changed = 'change',
      }
    end
    return {
      type = 'flow', name = ctx.props.name, direction = ctx.props.direction,
      style_mods = ctx.props.direction == 'vertical'
        and { vertical_spacing = layout.GAP }
        or { horizontal_spacing = layout.SECTION_GAP, vertical_align = 'center' },
      children = children,
    }
  end,
}

gui.define(Radio.name, Radio)
return Radio
