local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local apply = require('src.gui.modal.shared.apply')
local model = require('src.gui.model')
local AssignmentBoard = require('src.gui.modal.widget.assignment_board_gui')

local AssignmentGroup = {
  name = 'AssignmentGroup',
  props = { platform_index = 0, assignment_id = 0, block = {}, width = 0, intake_open = false },
  actions = {
    active = function(ctx, event)
      local props = ctx.props
      apply.block_active(game.get_player(ctx.player_index), props.platform_index, props.assignment_id, props.block.index, event.element.state)
    end,
    edit = function(ctx, event)
      local props = ctx.props
      apply.open_group(game.get_player(ctx.player_index), props.platform_index, props.assignment_id, props.block.index, event.cursor_display_location)
    end,
    remove = function(ctx)
      local props = ctx.props
      apply.block_remove(game.get_player(ctx.player_index), props.platform_index, props.assignment_id, props.block.index)
    end,
    edit_slot = function(ctx, event)
      local props, slot = ctx.props, event.payload
      apply.open_amount(game.get_player(ctx.player_index), props.platform_index, props.assignment_id, props.block.index,
        slot.pos, slot.cursor, slot.expected_name, slot.expected_quality, props.block.guard)
    end,
    pick_item = function(ctx, event)
      local props, slot = ctx.props, event.payload
      apply.board_pick(game.get_player(ctx.player_index), props.platform_index, props.assignment_id, props.block.index,
        slot.name, slot.quality, slot.pos, slot.cursor)
    end,
    remove_item = function(ctx, event)
      local props, slot = ctx.props, event.payload
      apply.board_remove(game.get_player(ctx.player_index), props.platform_index, props.assignment_id, props.block.index,
        slot.pos, slot.expected_name, slot.expected_quality, props.block.guard)
    end,
  },
  render = function(ctx)
    local props = ctx.props
    local block = props.block
    local id = '_' .. props.platform_index .. '_' .. props.assignment_id .. '_' .. block.index
    local missing = block.group ~= nil and block.missing == true
    local tags = { assignment = props.assignment_id, block = block.index }
    return {
      type = 'flow', name = 'shm_ol_v2_block_body' .. id, direction = 'vertical', raise_hover_events = true,
      style_mods = { vertical_spacing = layout.GAP, width = props.width },
      children = {
        {
          type = 'flow', key = 'header', name = 'shm_ol_v2_block' .. id, direction = 'horizontal', raise_hover_events = true,
          style_mods = { width = props.width, horizontal_spacing = layout.GAP, vertical_align = 'center' },
          children = {
            {
              type = 'checkbox', key = 'active', name = 'shm_ol_v2_block_active' .. id,
              state = block.active, tooltip = { constants.PREFIX .. '.block-active-tooltip' },
              tags = tags, on_checked_state_changed = 'active', raise_hover_events = true, style = 'checkbox',
              style_mods = { width = layout.BLOCK_CHECK },
            },
            {
              type = 'label', key = 'name', name = 'shm_ol_v2_block_name' .. id,
              caption = missing and { constants.PREFIX .. '.block-missing' } or block.group or { constants.PREFIX .. '.block-unassigned' },
              tooltip = { constants.PREFIX .. '.block-group-tooltip' }, style = 'semibold_label', raise_hover_events = true,
              style_mods = {
                single_line = true, maximal_width = props.width - layout.BLOCK_CHECK - 2 * layout.BLOCK_PENCIL - 3 * layout.GAP,
                font_color = missing and { 1, 0.3, 0.3 } or nil,
              },
            },
            {
              type = 'sprite-button', key = 'edit', name = 'shm_ol_v2_block_pencil' .. id,
              sprite = constants.SPRITE_EDIT, tooltip = { constants.PREFIX .. '.block-rename-tooltip' },
              tags = tags, on_click = 'edit', raise_hover_events = true,
              style = 'slot_button', style_mods = { size = layout.BLOCK_PENCIL },
            },
            {
              type = 'sprite-button', key = 'remove', name = 'shm_ol_v2_block_trash' .. id,
              sprite = constants.SPRITE_REMOVE, tooltip = { constants.PREFIX .. '.block-remove-tooltip' },
              tags = tags, on_click = 'remove', raise_hover_events = true,
              style = constants.STYLE_REMOVE, style_mods = { size = layout.BLOCK_PENCIL },
            },
          },
        },
        {
          component = AssignmentBoard.name, key = 'board',
          props = {
            name = 'shm_ol_v2_quota' .. id, platform_index = props.platform_index, assignment_id = props.assignment_id, block_index = block.index,
            block_guard = block.guard,
            editing = model.amount_ref(ctx.player_index, props.platform_index, props.assignment_id, block.index),
            items = block.items, live = block.live, accepts = props.intake_open and block.active ~= false,
            available_path = props.force_name and model.catalog_path(props.force_name, 'filters'),
            available_version = props.force_name and gui.ref(model.catalog_path(props.force_name, 'version')),
            columns = layout.board_columns(props.width), width = props.width,
          },
          on = { edit = 'edit_slot', picked = 'pick_item', remove = 'remove_item' },
        },
      },
    }
  end,
}

gui.define(AssignmentGroup.name, AssignmentGroup)
return AssignmentGroup
