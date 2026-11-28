-- Clean item board widget: a dense grid of slots like the hub's request
-- board — an item icon with its minimum as a count caption in the corner.
-- Ten slots per row; a row is added as soon as the last slot of the previous
-- row is taken, so the last row always keeps a free slot to pick from. No
-- domain knowledge: the items arrive in props (already in board order),
-- every change emits {items = ...} and shows once the owner passes them
-- back; a click on a filled slot emits {pos = ..., cursor = ...} — the
-- slot and the screen point of the click — for the owner to open the
-- amount window next to the slot. The live prop (by item name: label,
-- stored, incoming) fills the slot tooltip, the in-transit count and the
-- outline of a slot with cargo on its way.
--
-- Moving: the left button pressed and held carries the slot to another one
-- (shared/drag sees the press and the release), a right click on a filled
-- slot removes it or cancels a drag. An item is never added twice. Slots
-- raise hover events and carry the owner's tags: the drag singleton
-- identifies the pressed and the released slot by them.
--
-- Engine corners worked around here: a choose-elem-button keeps its picked
-- value natively, so the pickers are recreated (bump in the name) after a
-- pick; the count caption overlays the lower part of its slot through a
-- negative margin and ignores interaction, so the click reaches the slot.

local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local board_layout = require('src.gui.modal.shared.board_layout')
local counts = require('src.gui.modal.shared.counts')

--- Предметы пропса — обычным массивом: props доступны только на чтение.
local function plain(items)
  local copy = {}
  for index, entry in ipairs(items or {}) do
    copy[index] = { name = entry.name, min = entry.min, pos = entry.pos }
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

local FilterBoard = {
  name = 'FilterBoard',
  state = { bump = 0 },
  props = {
    name = 'shm_ol_board',
    items = {},
    live = {},
    -- The items an empty slot offers and the version of that list.
    available = {},
    available_version = 0,
    tags = {},
    enabled = true,
    -- Ten slots per row like the hub; a narrower pane gets fewer.
    columns = board_layout.COLUMNS,
    width = 0,
  },
  actions = {
    choose = function(ctx, event)
      local element = event.element
      local value = element and element.valid and element.elem_value or nil
      local name = type(value) == 'table' and value.name or value
      if not name then
        return
      end
      -- The pickers are recreated empty after every pick.
      ctx:set('bump', ctx:get('bump') + 1)
      local added = board_layout.add(plain(ctx.props.items), name, 0, element.tags.board_row)
      if added then
        ctx:emit('changed', { items = added })
      end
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
      -- The click position comes along: the amount window opens next to it.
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
          elem_type = 'item',
          enabled = ctx.props.enabled,
          raise_hover_events = true,
          tags = tags_of(ctx.props, { board_row = pos }),
          on_elem_changed = 'choose',
          style = 'slot_button',
          style_mods = { size = layout.SLOT },
          -- Only items the force can get; the long list is a static
          -- property, rewritten when its version changes and never diffed.
          static = { elem_filters = ctx.props.available },
          static_version = ctx.props.available_version,
        }
      else
        local live = (ctx.props.live or {})[entry.name] or {}
        local incoming = live.incoming or 0
        cell[1] = {
          type = 'sprite-button', name = ctx.props.name .. '__slot_' .. pos,
          sprite = 'item/' .. entry.name,
          enabled = ctx.props.enabled,
          raise_hover_events = true,
          -- The name goes as plain text after the icon: a rich text link
          -- alone may show the icon without the name. The game's own item
          -- tooltip follows these lines through elem_tooltip.
          tooltip = {
            '', '[img=item/' .. entry.name .. '] ', live.label or entry.name, '\n',
            { constants.PREFIX .. '.slot-counts', counts.format(live.stored or 0), counts.format(incoming) }, '\n',
            { constants.PREFIX .. '.board-slot-tooltip' },
          },
          elem_tooltip = { type = 'item', name = entry.name },
          tags = tags_of(ctx.props, { board_row = pos, board_filled = true, board_item = entry.name }),
          on_click = 'slot',
          -- A slot with cargo on its way is outlined like an active hub slot.
          style = incoming > 0 and 'yellow_slot_button' or 'slot_button',
          style_mods = { size = layout.SLOT },
        }
        -- The count caption sits over the lower part of the slot and lets
        -- the click through to the slot.
        cell[2] = {
          type = 'label', name = ctx.props.name .. '__count_' .. pos,
          caption = counts.format(entry.min),
          ignored_by_interaction = true,
          style = 'shm_ol_board_caption',
          style_mods = {
            width = layout.SLOT, height = layout.SLOT_COUNT,
            left_margin = -layout.SLOT, top_margin = layout.SLOT - layout.SLOT_COUNT,
          },
        }
        if incoming > 0 then
          -- The in-transit count sits in the lower right corner, after the
          -- minimum caption: the flow cursor is already at the slot's right
          -- edge, so the label is pulled back by its own width.
          cell[#cell + 1] = {
            type = 'label', name = ctx.props.name .. '__transit_' .. pos,
            caption = counts.format(incoming),
            ignored_by_interaction = true,
            style = 'shm_ol_board_transit',
            style_mods = {
              width = layout.SLOT_TRANSIT, height = layout.SLOT_COUNT,
              left_margin = -layout.SLOT_TRANSIT, top_margin = layout.SLOT - layout.SLOT_COUNT,
            },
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
      -- The board flow raises hover over its own area around the grid: a
      -- cursor coming from outside cancels a stale drag before a slot.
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

gui.define(FilterBoard.name, FilterBoard)
return FilterBoard
