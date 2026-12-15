local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local board_layout = require('src.gui.modal.shared.board_layout')
local counts = require('src.gui.modal.shared.counts')
local slot_state = require('src.gui.modal.shared.slot_state')
local pipette = require('src.gui.modal.shared.pipette')

local item = require('prototypes.item')

local function reset_picker(ctx, pos)
  local versions = ctx:get('picker_versions') or {}
  versions[pos] = (versions[pos] or 0) + 1
  ctx:set('picker_versions', versions)
end

local function editing_slot(props, pos, name, quality)
  local editing = props.editing
  if not editing or editing.pos ~= pos or editing.item ~= name or editing.quality ~= quality then return false end
  if not editing.guard then return true end
  local guard = props.block_guard
  return guard ~= nil and guard.token == editing.guard.token and guard.group == editing.guard.group
end

local AssignmentBoard = {
  name = 'AssignmentBoard',
  version = 3,
  state = { picker_versions = {}, pressed = false },
  props = {
    name = 'shm_ol_board',
    items = {},
    live = {},
    accepts = true,
    available = {},
    available_version = false,
    platform_index = 0,
    assignment_id = 0,
    block_index = 0,
    enabled = true,
    columns = board_layout.COLUMNS,
    width = 0,
  },
  actions = {
    press = function(ctx, event)
      local pos = event.element.tags.board_row
      if event.button == defines.mouse_button_type.left then
        local player = game.get_player(ctx.player_index)
        local name, quality
        if player then
          name, quality = pipette.held_item(player)
        end
        if name then
          reset_picker(ctx, pos)
          ctx:set('pressed', false)
          ctx:emit('picked', { name = name, quality = quality, pos = pos, cursor = event.cursor_display_location })
          return
        end
      end
      ctx:set('pressed', { pos = pos, cursor = event.cursor_display_location })
    end,
    choose = function(ctx, event)
      local element = event.element
      local value = element and element.valid and element.elem_value or nil
      local name = type(value) == 'table' and value.name or value
      if not name then
        return
      end
      local quality = type(value) == 'table' and value.quality or nil
      local pos = element.tags.board_row
      reset_picker(ctx, pos)
      local pressed = ctx:get('pressed')
      local cursor = pressed and pressed.pos == pos and pressed.cursor or nil
      ctx:set('pressed', false)
      ctx:emit('picked', { name = name, quality = quality, pos = pos, cursor = cursor })
    end,
    slot = function(ctx, event)
      local tags = event.element.tags
      local slot = { pos = tags.board_row, expected_name = tags.board_item, expected_quality = tags.board_quality }
      if event.button == defines.mouse_button_type.right then
        ctx:emit('remove', slot)
        return
      end
      slot.cursor = event.cursor_display_location
      ctx:emit('edit', slot)
    end,
  },
  render = function(ctx)
    local items = ctx.props.items or {}
    local versions = ctx:get('picker_versions') or {}
    local columns = ctx.props.columns or board_layout.COLUMNS
    local positions = board_layout.slots(items, columns)
    local catalog_version = ctx.props.available_version or false
    local catalog = ctx.props.available or {}
    if ctx.props.available_path and catalog_version ~= false then catalog = gui.ref(ctx.props.available_path) end
    local children = {}
    for pos = 1, positions.rows * columns do
      local entry = items[positions.placed[pos] or 0]
      local cell = {}
      local tags = {
        board_slot = true, board_row = pos,
        card = ctx.props.platform_index, assignment = ctx.props.assignment_id, block = ctx.props.block_index,
        block_guard = ctx.props.block_guard,
      }
      if not entry then
        cell[1] = {
          type = 'choose-elem-button', key = 'picker', name = ctx.props.name .. '__slot_' .. pos .. '_' .. (versions[pos] or 0),
          elem_type = 'item-with-quality',
          enabled = ctx.props.enabled,
          raise_hover_events = true,
          tags = tags,
          on_elem_changed = 'choose', on_click = 'press',
          style = 'slot_button',
          style_mods = { size = layout.SLOT },
          static = { elem_filters = catalog },
          static_version = catalog_version,
        }
      else
        local quality = item.quality_of(entry)
        local live = (ctx.props.live or {})[item.key(entry.name, quality)] or {}
        local incoming = live.incoming or 0
        local on_planet = live.on_planet ~= nil and counts.format(live.on_planet) or '—'
        local shared = live.shared
        local state = slot_state.of(live.stored, incoming, shared and shared.total or entry.min, ctx.props.accepts)
        local inactive = state == slot_state.INACTIVE
        local tooltip = {
          '', '[img=item/' .. entry.name .. '] ',
          quality ~= item.NORMAL_QUALITY and ('[item=' .. entry.name .. ',quality=' .. quality .. ']') or (live.label or entry.name), '\n',
          { 'description.logistic-request-tooltip-satisfaction' }, { 'colon' }, ' ' .. counts.format(live.stored) .. '\n',
          { 'entity-status.on-the-way' }, { 'colon' }, ' ' .. counts.format(incoming) .. '\n',
          { 'description.logistic-request-tooltip-on-planet' }, { 'colon' }, ' ' .. on_planet .. '\n',
        }
        if shared then
          tooltip[#tooltip + 1] = shared.tooltip
          tooltip[#tooltip + 1] = '\n'
        end
        tooltip[#tooltip + 1] = { constants.PREFIX .. '.board-slot-tooltip' }
        local elem_tooltip = { type = 'item', name = entry.name, quality = quality }
        tags.board_filled, tags.board_item, tags.board_quality = true, entry.name, quality
        cell[1] = {
          type = 'sprite-button', key = 'item', name = ctx.props.name .. '__slot_' .. pos,
          sprite = 'item/' .. entry.name,
          quality = quality ~= item.NORMAL_QUALITY and quality or nil,
          toggled = editing_slot(ctx.props, pos, entry.name, quality),
          enabled = ctx.props.enabled and not inactive,
          raise_hover_events = true,
          tooltip = tooltip,
          elem_tooltip = elem_tooltip,
          tags = tags,
          on_click = 'slot',
          style = slot_state.STYLE[state],
          style_mods = { size = layout.SLOT },
        }
        cell[2] = {
          type = 'label', key = 'count', name = ctx.props.name .. '__count_' .. pos,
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
            type = 'sprite-button', key = 'hit', name = ctx.props.name .. '__hit_' .. pos,
            style = 'universe_planet_button',
            tooltip = tooltip,
            elem_tooltip = elem_tooltip,
            tags = tags,
            raise_hover_events = true,
            on_click = 'slot',
            style_mods = { size = layout.SLOT, left_margin = -layout.SLOT },
          }
        end
      end
      children[pos] = {
        type = 'flow', key = pos, name = ctx.props.name .. '__cell_' .. pos, direction = 'horizontal',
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
          type = 'table', key = 'grid', name = ctx.props.name .. '__grid', column_count = columns,
          style_mods = { cell_padding = 0, horizontal_spacing = layout.SLOT_GAP, vertical_spacing = layout.SLOT_GAP },
          children = children,
        },
      },
    }
  end,
}

gui.define(AssignmentBoard.name, AssignmentBoard)
return AssignmentBoard
