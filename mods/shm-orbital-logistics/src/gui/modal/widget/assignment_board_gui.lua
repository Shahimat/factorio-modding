local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local board_layout = require('src.gui.modal.shared.board_layout')
local counts = require('src.gui.modal.shared.counts')
local slot_state = require('src.gui.modal.shared.slot_state')
local pipette = require('src.gui.modal.shared.pipette')

local item = require('prototypes.item')

local function plain(items)
  local copy = {}
  for index, entry in ipairs(items or {}) do
    copy[index] = board_layout.copy_entry(entry, entry.pos)
  end
  return copy
end

local function tags_of(props, extra)
  local tags = { board_slot = true }
  for key, value in pairs(props.tags or {}) do
    tags[key] = value
  end
  for key, value in pairs(extra) do
    tags[key] = value
  end
  return tags
end

local AssignmentBoard = {
  name = 'AssignmentBoard',
  state = { bump = 0, pressed = false },
  props = {
    name = 'shm_ol_board',
    items = {},
    live = {},
    accepts = true,
    available = {},
    available_version = 0,
    tags = {},
    enabled = true,
    columns = board_layout.COLUMNS,
    width = 0,
  },
  actions = {
    press = function(ctx, event)
      if event.button == defines.mouse_button_type.left then
        local player = game.get_player(ctx.player_index)
        local hand = player and player.cursor_stack or nil
        local held = hand and hand.valid_for_read and not pipette.is_proxy(hand.name)
          and { name = hand.name, quality = hand.quality.name } or nil
        if held then
          ctx:set('bump', ctx:get('bump') + 1)
          ctx:emit('picked', { name = held.name, quality = held.quality, pos = event.element.tags.board_row,
            cursor = event.cursor_display_location })
          return
        end
      end
      ctx:set('pressed', { pos = event.element.tags.board_row, cursor = event.cursor_display_location })
    end,
    choose = function(ctx, event)
      local element = event.element
      local value = element and element.valid and element.elem_value or nil
      local name = type(value) == 'table' and value.name or value
      if not name then
        return
      end
      local quality = type(value) == 'table' and value.quality or nil
      ctx:set('bump', ctx:get('bump') + 1)
      local pressed = ctx:get('pressed')
      local cursor = pressed and pressed.pos == element.tags.board_row and pressed.cursor or nil
      ctx:set('pressed', false)
      ctx:emit('picked', { name = name, quality = quality, pos = element.tags.board_row, cursor = cursor })
    end,
    slot = function(ctx, event)
      local pos = event.element.tags.board_row
      if event.button == defines.mouse_button_type.right then
        local removed = board_layout.remove(plain(ctx.props.items), pos)
        if removed then
          ctx:emit('changed', { items = removed })
        end
        return
      end
      ctx:emit('edit', { pos = pos, cursor = event.cursor_display_location })
    end,
  },
  render = function(ctx)
    local items = ctx.props.items or {}
    local bump = ctx:get('bump')
    local columns = ctx.props.columns or board_layout.COLUMNS
    local positions = board_layout.slots(items, columns)
    local children = {}
    for pos = 1, positions.rows * columns do
      local entry = items[positions.placed[pos] or 0]
      local cell = {}
      if not entry then
        cell[1] = {
          type = 'choose-elem-button', name = ctx.props.name .. '__slot_' .. pos .. '_' .. bump,
          elem_type = 'item-with-quality',
          enabled = ctx.props.enabled,
          raise_hover_events = true,
          tags = tags_of(ctx.props, { board_row = pos }),
          on_elem_changed = 'choose', on_click = 'press',
          style = 'slot_button',
          style_mods = { size = layout.SLOT },
          static = { elem_filters = ctx.props.available },
          static_version = ctx.props.available_version,
        }
      else
        local quality = item.quality_of(entry)
        local live = (ctx.props.live or {})[item.key(entry.name, quality)] or {}
        local incoming = live.incoming or 0
        local state = slot_state.of(live.stored, incoming, entry.min, ctx.props.accepts)
        local inactive = state == slot_state.INACTIVE
        local tooltip = {
          '', '[img=item/' .. entry.name .. '] ',
          quality ~= item.NORMAL_QUALITY and ('[item=' .. entry.name .. ',quality=' .. quality .. ']') or (live.label or entry.name), '\n',
          { constants.PREFIX .. '.slot-counts', counts.format(live.stored or 0), counts.format(incoming) }, '\n',
          { constants.PREFIX .. '.board-slot-tooltip' },
        }
        local tags = tags_of(ctx.props, { board_row = pos, board_filled = true, board_item = entry.name, board_quality = quality })
        cell[1] = {
          type = 'sprite-button', name = ctx.props.name .. '__slot_' .. pos,
          sprite = 'item/' .. entry.name,
          quality = quality ~= item.NORMAL_QUALITY and quality or nil,
          enabled = ctx.props.enabled and not inactive,
          raise_hover_events = true,
          tooltip = tooltip,
          elem_tooltip = { type = 'item', name = entry.name, quality = quality },
          tags = tags,
          on_click = 'slot',
          style = slot_state.STYLE[state],
          style_mods = { size = layout.SLOT },
        }
        cell[2] = {
          type = 'label', name = ctx.props.name .. '__count_' .. pos,
          caption = counts.format(entry.min),
          ignored_by_interaction = true,
          style = 'shm_ol_board_caption',
          style_mods = {
            width = layout.SLOT, height = layout.SLOT_COUNT,
            left_margin = -layout.SLOT, top_margin = layout.SLOT - layout.SLOT_COUNT,
            font_color = inactive and slot_state.DIM_COLOR or nil,
          },
        }
        if inactive then
          cell[3] = {
            type = 'sprite-button', name = ctx.props.name .. '__hit_' .. pos,
            style = 'universe_planet_button',
            tooltip = tooltip,
            tags = tags,
            raise_hover_events = true,
            on_click = 'slot',
            style_mods = { size = layout.SLOT, left_margin = -layout.SLOT },
          }
        end
      end
      children[pos] = {
        type = 'flow', name = ctx.props.name .. '__cell_' .. pos, direction = 'horizontal',
        style_mods = { horizontal_spacing = 0 },
        children = cell,
      }
    end
    return {
      type = 'flow', name = ctx.props.name, direction = 'vertical',
      raise_hover_events = true,
      style_mods = { vertical_spacing = layout.GAP, width = ctx.props.width },
      children = {
        {
          type = 'table', name = ctx.props.name .. '__grid', column_count = columns,
          style_mods = { cell_padding = 0, horizontal_spacing = layout.SLOT_GAP, vertical_spacing = layout.SLOT_GAP },
          children = children,
        },
      },
    }
  end,
}

gui.define(AssignmentBoard.name, AssignmentBoard)
return AssignmentBoard
