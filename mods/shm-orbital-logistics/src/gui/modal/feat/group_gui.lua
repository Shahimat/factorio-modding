-- Feature component and root: the "Change logistic group" window of one item
-- group of an assignment, like the hub's own — the name field, the list of
-- the force's logistic groups, the trash that deletes the typed existing
-- group for the whole force and the confirm button. Enter in the field or
-- the button applies; Ctrl held while submitting renames the whole group
-- instead of giving this group a new name (shared/apply decides). A fresh
-- root is mounted per opening; a click outside closes the window.

local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local apply = require('src.gui.modal.shared.apply')

local Group = {
  name = 'Group',
  state = { text = '' },
  props = {
    player = 0, platform = 0, assignment = 0, block = 0, name = '', groups = {}, anchor = nil,
  },
  on_create = function(ctx)
    ctx:set('text', ctx.props.name or '')
  end,
  actions = {
    typed = function(ctx, event)
      ctx:set('text', event.element.text)
    end,
    picked = function(ctx, event)
      -- The first entry is "no group"; the rest are the force's groups.
      local index = event.element.selected_index
      ctx:set('text', index and index > 1 and ctx.props.groups[index - 1] or '')
    end,
    confirmed = function(ctx, event)
      apply.group_set(game.get_player(ctx.props.player), ctx.props.platform, ctx.props.assignment, ctx.props.block,
        ctx:get('text'), event.control == true)
      apply.close_amount(ctx.props.player)
    end,
    remove_group = function(ctx)
      apply.group_delete(game.get_player(ctx.props.player), ctx:get('text'))
      apply.close_amount(ctx.props.player)
    end,
    close = function(ctx)
      apply.close_amount(ctx.props.player)
    end,
  },
  render = function(ctx)
    local text = ctx:get('text')
    local items = { { constants.PREFIX .. '.block-unassigned' } }
    local selected, exists = 1, false
    for index, name in ipairs(ctx.props.groups) do
      items[#items + 1] = name
      if name == text then
        selected, exists = index + 1, true
      end
    end
    return {
      type = 'frame', name = 'shm_ol_group', style = 'frame', direction = 'vertical',
      caption = { constants.PREFIX .. '.group-title' },
      style_mods = { width = layout.GROUP_WIDTH, padding = layout.CARD_PADDING },
      children = {
        {
          type = 'textfield', name = 'shm_ol_group_name', text = text,
          tooltip = { constants.PREFIX .. '.block-name-tooltip' },
          style_mods = { width = layout.GROUP_FIELD },
          on_text_changed = 'typed', on_confirmed = 'confirmed',
        },
        {
          type = 'drop-down', name = 'shm_ol_group_list', items = items, selected_index = selected,
          tooltip = { constants.PREFIX .. '.group-list-tooltip' },
          style_mods = { width = layout.GROUP_FIELD },
          on_selection_state_changed = 'picked',
        },
        {
          type = 'flow', name = 'shm_ol_group_row', direction = 'horizontal',
          style_mods = { horizontal_spacing = layout.GAP, vertical_align = 'center' },
          children = {
            {
              type = 'sprite-button', name = 'shm_ol_group_trash', sprite = constants.SPRITE_REMOVE,
              style = constants.STYLE_REMOVE, tooltip = { constants.PREFIX .. '.group-delete-tooltip' },
              enabled = exists, style_mods = { size = layout.ITEM },
              on_click = 'remove_group',
            },
            { type = 'empty-widget', style_mods = { horizontally_stretchable = true, height = layout.ITEM } },
            {
              type = 'sprite-button', name = 'shm_ol_group_close', sprite = 'utility/close',
              style = 'frame_action_button', tooltip = { constants.PREFIX .. '.overview-close' },
              on_click = 'close',
            },
            {
              type = 'sprite-button', name = 'shm_ol_group_confirm', sprite = 'utility/check_mark_white',
              style = 'item_and_count_select_confirm', tooltip = { constants.PREFIX .. '.group-confirm-tooltip' },
              on_click = 'confirmed',
            },
          },
        },
      },
    }
  end,
}

gui.define(Group.name, Group)
return Group
