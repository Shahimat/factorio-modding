local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local apply = require('src.gui.modal.shared.apply')

local function focus_name(ctx)
  local field = ctx:element().shm_ol_group_name
  if field then field.focus() end
  return field
end

local Group = {
  name = 'Group',
  version = 2,
  state = { text = '' },
  props = {
    player = 0, platform = 0, assignment = 0, block = 0, name = '', groups = {}, anchor = nil, block_guard = nil,
  },
  on_create = function(ctx)
    ctx:set('text', ctx.props.name or '')
  end,
  actions = {
    focus_name = focus_name,
    typed = function(ctx, event)
      ctx:set('text', event.element.text)
    end,
    picked = function(ctx, event)
      local index = event.element.selected_index
      if not index or index < 1 then return end
      local text = index == 1 and '' or ctx.props.groups[index - 1]
      if text == nil then return end
      local field = focus_name(ctx)
      if not field then return end
      local changed = ctx:set('text', text)
      if not changed and field.text ~= text then field.text = text end
    end,
    confirmed = function(ctx, event)
      local props = ctx.props
      local field = ctx:element().shm_ol_group_name
      if not field then return end
      apply.group_set(game.get_player(props.player), props.platform, props.assignment, props.block,
        field.text, event.control == true, props.block_guard or { group = props.name }, props.groups)
      apply.close_amount(props.player)
    end,
    remove_group = function(ctx)
      local field = ctx:element().shm_ol_group_name
      if not field then return end
      apply.group_delete(game.get_player(ctx.props.player), field.text, ctx.props)
      apply.close_amount(ctx.props.player)
    end,
    close = function(ctx)
      apply.close_amount(ctx.props.player)
    end,
  },
  render = function(ctx)
    local text = ctx:get('text')
    local items = { { constants.PREFIX .. '.block-unassigned' } }
    local selected = text == '' and 1 or 0
    for index, name in ipairs(ctx.props.groups) do
      items[#items + 1] = name
      if name == text then
        selected = index + 1
      end
    end
    local height = ctx:get('height') or layout.group_height(#ctx.props.groups)
    return {
      type = 'frame', name = 'shm_ol_group', style = 'frame', direction = 'vertical',
      caption = { constants.PREFIX .. '.group-title' },
      style_mods = { width = layout.GROUP_WIDTH, height = height, padding = layout.CARD_PADDING },
      children = {
        {
          type = 'textfield', name = 'shm_ol_group_name', text = text, icon_selector = true,
          tooltip = { constants.PREFIX .. '.block-name-tooltip' },
          style_mods = { width = layout.GROUP_FIELD },
          on_text_changed = 'typed', on_confirmed = 'confirmed',
        },
        {
          type = 'list-box', name = 'shm_ol_group_list', items = items, selected_index = selected,
          tooltip = { constants.PREFIX .. '.group-list-tooltip' },
          style_mods = { width = layout.GROUP_FIELD, height = height - layout.GROUP_CONTROLS_HEIGHT },
          on_selection_state_changed = 'picked', on_click = 'focus_name',
        },
        {
          type = 'flow', name = 'shm_ol_group_row', direction = 'horizontal',
          style_mods = { horizontal_spacing = layout.GAP, vertical_align = 'center' },
          children = {
            {
              type = 'sprite-button', name = 'shm_ol_group_trash', sprite = constants.SPRITE_REMOVE,
              style = constants.STYLE_REMOVE, tooltip = { constants.PREFIX .. '.group-delete-tooltip' },
              enabled = selected > 1, style_mods = { size = layout.ITEM },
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
