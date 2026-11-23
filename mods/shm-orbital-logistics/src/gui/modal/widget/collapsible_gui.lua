-- Clean expand/collapse widget: owns only the expanded flag and the toggle
-- look. The body comes in as a display-only view fragment: native elements
-- inside it cannot carry actions, because actions resolve against the
-- Collapsible instance; interactive content belongs to a child component.
-- Toggling emits `toggled` with the new expanded flag for the owner.

local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')

local Collapsible = {
  name = 'Collapsible',
  state = { expanded = false },
  props = {
    title = '',
    collapsed_summary = '',
    body = {},
  },
  actions = {
    toggle = function(ctx)
      local expanded = not ctx:get('expanded')
      ctx:set('expanded', expanded)
      ctx:emit('toggled', expanded)
    end,
  },
  render = function(ctx)
    local expanded = ctx:get('expanded')
    local children
    if expanded then
      children = {
        {
          type = 'flow', name = 'shm_ol_collapse_header', direction = 'horizontal',
          children = {
            { type = 'sprite-button', name = 'shm_ol_collapse_toggle', sprite = 'utility/collapse',
              tooltip = { constants.PREFIX .. '.collapse' }, on_click = 'toggle',
              style_mods = { size = layout.TOGGLE } },
            { type = 'label', caption = gui.prop('title'), style = 'caption_label',
              style_mods = { single_line = false } },
          },
        },
        { type = 'flow', name = 'shm_ol_collapse_body', direction = 'vertical' },
      }
      local body = ctx.props.body
      for index = 1, #body do
        children[2].children[#children[2].children + 1] = body[index]
      end
    else
      children = {
        {
          type = 'button', name = 'shm_ol_collapse_summary', caption = gui.prop('collapsed_summary'),
          tooltip = gui.prop('collapsed_summary'), on_click = 'toggle',
          style_mods = { horizontally_stretchable = true },
        },
      }
    end
    return { type = 'flow', direction = 'vertical', children = children }
  end,
}

gui.define(Collapsible.name, Collapsible)
return Collapsible
