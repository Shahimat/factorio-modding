local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local views = require('src.gui.modal.shared.detail_views')
local apply = require('src.gui.modal.shared.apply')

local function write_name(ctx, event)
  local props = ctx.props
  local text = event.element.text
  if text ~= props.row.name then
    apply.assignment_patch(game.get_player(ctx.player_index), props.platform_index, props.row.index, { name = text })
  end
end

local AssignmentRow = {
  name = 'AssignmentRow',
  version = 3,
  props = { platform_index = 0, row = {}, selected = false, width = 0 },
  actions = {
    select = function(ctx, event)
      local id = ctx.props.row.index
      local mode = event.element.tags.mode
      if mode == ctx.props.mode then mode = nil end
      ctx:emit('selected', { id = id, mode = mode })
      if mode == 'name' then
        apply.focus(ctx.player_index, 'shm_ol_assignment_edit_' .. ctx.props.platform_index .. '_' .. id)
      end
    end,
    kind = function(ctx, event)
      local props = ctx.props
      apply.assignment_patch(game.get_player(ctx.player_index), props.platform_index, props.row.index, { kind = event.element.tags.kind })
      ctx:emit('selected', { id = props.row.index })
    end,
    name_typed = write_name,
    name_confirmed = function(ctx, event)
      write_name(ctx, event)
      ctx:emit('selected', { id = ctx.props.row.index })
    end,
    remove = function(ctx)
      apply.assignment_remove(game.get_player(ctx.player_index), ctx.props.platform_index, ctx.props.row.index)
    end,
  },
  render = function(ctx)
    local props = ctx.props
    local row = props.row
    local id = '_' .. props.platform_index .. '_' .. row.index
    local name_width = props.width - 3 * layout.KIND_BUTTON - layout.REORDER_GRIP - 4 * layout.GAP
    local target = { reorder_kind = 'assignment', card = props.platform_index, assignment = row.index }
    local editing, picking = props.mode == 'name', props.mode == 'kind'
    local function button(key, sprite, tooltip, mode, action, style)
      return {
        type = 'sprite-button', key = key, name = 'shm_ol_assignment_' .. key .. id,
        sprite = sprite, tooltip = tooltip, toggled = mode ~= nil and props.mode == mode,
        tags = { card = props.platform_index, assignment = row.index, mode = mode },
        on_click = action, raise_hover_events = true, style = style, style_mods = { size = layout.KIND_BUTTON },
      }
    end
    local name
    if editing then
      name = {
        type = 'textfield', key = 'edit', name = 'shm_ol_assignment_edit' .. id, text = row.name or '',
        tooltip = { constants.PREFIX .. '.name-tooltip' },
        tags = { card = props.platform_index, assignment = row.index },
        on_text_changed = 'name_typed', on_confirmed = 'name_confirmed', raise_hover_events = true, style = 'textbox',
        style_mods = { width = name_width, height = layout.ASSIGNMENT_HEADER },
      }
    else
      name = {
        type = 'button', key = 'name', name = 'shm_ol_assignment_name' .. id, caption = row.caption,
        tooltip = row.tooltip, toggled = props.selected, tags = { card = props.platform_index, section = row.index },
        on_click = 'select', raise_hover_events = true, style = 'button',
        style_mods = { width = name_width, height = layout.ASSIGNMENT_HEADER, padding = 2, horizontal_align = 'left' },
      }
    end
    local children = {
      {
        type = 'flow', key = 'row', name = 'shm_ol_assignment_row' .. id, direction = 'horizontal',
        tags = target, raise_hover_events = true,
        style_mods = { width = props.width, horizontal_spacing = layout.GAP, vertical_align = 'center' },
        children = {
          name,
          button('kind', constants.KIND_SPRITES[row.kind],
            { '', { constants.PREFIX .. '.kind-pick' }, '\n', { constants.PREFIX .. '.kind-' .. row.kind } }, 'kind', 'select', 'slot_button'),
          button('pencil', constants.SPRITE_EDIT, { constants.PREFIX .. '.edit-tooltip' }, 'name', 'select', 'slot_button'),
          views.reorder_grip('shm_ol_assignment_grip' .. id, target),
          button('trash', constants.SPRITE_REMOVE, { constants.PREFIX .. '.assignment-remove' }, nil, 'remove', constants.STYLE_REMOVE),
        },
      },
    }
    if picking then
      local kinds = {}
      for index, kind in ipairs(constants.KINDS) do
        kinds[index] = {
          type = 'sprite-button', key = kind, name = 'shm_ol_assignment_pick' .. id .. '_' .. kind,
          sprite = constants.KIND_SPRITES[kind], toggled = kind == row.kind, tooltip = { constants.PREFIX .. '.kind-' .. kind },
          tags = { assignment = row.index, kind = kind }, on_click = 'kind', raise_hover_events = true,
          style = 'slot_button', style_mods = { size = layout.KIND_BUTTON },
        }
      end
      children[2] = {
        type = 'flow', key = 'kinds', name = 'shm_ol_assignment_kinds' .. id, direction = 'horizontal', raise_hover_events = true,
        style_mods = { width = props.width, horizontal_spacing = layout.GAP, horizontal_align = 'right' },
        children = kinds,
      }
    end
    return {
      type = 'flow', name = 'shm_ol_assignment' .. id, direction = 'vertical', raise_hover_events = true,
      style_mods = { width = props.width, vertical_spacing = layout.GAP },
      children = children,
    }
  end,
}

gui.define(AssignmentRow.name, AssignmentRow)
return AssignmentRow
