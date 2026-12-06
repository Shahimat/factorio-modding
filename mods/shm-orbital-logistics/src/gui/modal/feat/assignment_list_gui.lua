local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local views = require('src.gui.modal.shared.detail_views')
local apply = require('src.gui.modal.shared.apply')
local IconButton = require('src.gui.modal.components.icon_button_gui')
local AssignmentRow = require('src.gui.modal.feat.assignment_row_gui')

local AssignmentList = {
  name = 'AssignmentList',
  props = { platform_index = 0, width = 0, rows = {} },
  actions = {
    select = function(ctx, event)
      ctx:emit('selected', event.payload)
    end,
    add = function(ctx)
      local id = apply.assignment_add(game.get_player(ctx.player_index), ctx.props.platform_index)
      if id then ctx:emit('selected', { id = id }) end
    end,
  },
  render = function(ctx)
    local props = ctx.props
    local platform = props.platform_index
    local inner = props.width - 2 * layout.CARD_PADDING
    local rows = {}
    for index, row in ipairs(props.rows) do
      local selected = row.index == props.selected
      rows[index] = {
        component = AssignmentRow.name, key = row.index,
        props = { platform_index = platform, row = row, selected = selected, mode = selected and props.mode or nil, width = inner },
        on = { selected = 'select' },
      }
    end
    return {
      type = 'frame', name = 'shm_ol_assignment_list_' .. platform, style = 'inside_deep_frame', direction = 'vertical',
      style_mods = { width = props.width, padding = layout.CARD_PADDING },
      children = {
        {
          type = 'flow', key = 'header', name = 'shm_ol_assignment_header_' .. platform, direction = 'horizontal',
          raise_hover_events = true,
          style_mods = { width = inner, horizontal_spacing = layout.GAP, vertical_align = 'center' },
          children = {
            views.heading('assignments'),
            {
              type = 'empty-widget', key = 'space', name = 'shm_ol_assignment_header_space_' .. platform,
              style_mods = { horizontally_stretchable = true, height = layout.HEADER_BUTTON },
            },
            {
              component = IconButton.name, key = 'add',
              props = {
                name = 'shm_ol_assignment_add_' .. platform, sprite = constants.SPRITE_ADD, size = layout.HEADER_BUTTON,
                tooltip = { constants.PREFIX .. '.assignment-add-tooltip' },
              },
              on = { pressed = 'add' },
            },
          },
        },
        {
          type = 'flow', key = 'rows', name = 'shm_ol_assignment_items_' .. platform, direction = 'vertical',
          raise_hover_events = true, style_mods = { vertical_spacing = layout.GAP, width = inner },
          children = rows,
        },
      },
    }
  end,
}

gui.define(AssignmentList.name, AssignmentList)
return AssignmentList
