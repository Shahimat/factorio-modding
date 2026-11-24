-- Clean item board widget: a dense grid of slots like the hub's request
-- board — an item icon with its minimum in the bottom-left corner. Filled
-- slots go first, then whole empty rows to pick new items from. A left
-- click on a filled slot picks the item up, the next left click puts it on
-- another slot (swap or move to the end), a right click on a filled slot
-- removes it or cancels a pick-up. An item is never added twice. No domain
-- knowledge: every change emits {items = {name = ..., min = ...}}.
--
-- Engine corners worked around here: a choose-elem-button keeps its picked
-- value natively, so the pickers are recreated (bump in the name) after a
-- pick; the count field overlays the lower part of its slot through a
-- negative margin, so one click focuses it.

local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')

local FilterBoard = {
  name = 'FilterBoard',
  state = { items = {}, held = false, bump = 0 },
  props = {
    name = 'shm_ol_board',
    items = {},
    enabled = true,
    columns = 10,
    width = 0,
  },
  on_create = function(ctx)
    local copy = {}
    for _, entry in ipairs(ctx.props.items or {}) do
      copy[#copy + 1] = { name = entry.name, min = entry.min or 0 }
    end
    ctx:set('items', copy)
  end,
  actions = {
    choose = function(ctx, event)
      local element = event.element
      local value = element and element.valid and element.elem_value or nil
      local name = type(value) == 'table' and value.name or value
      if not name then
        return
      end
      local items = ctx:get('items')
      for _, entry in ipairs(items) do
        -- An item already on the board is not added a second time.
        if entry.name == name then
          ctx:set('bump', ctx:get('bump') + 1)
          return
        end
      end
      items[#items + 1] = { name = name, min = 0 }
      ctx:set('items', items)
      ctx:set('bump', ctx:get('bump') + 1)
      ctx:emit('changed', { items = items })
    end,
    min_changed = function(ctx, event)
      local element = event.element
      local row = element and element.tags and element.tags.board_row
      local items = ctx:get('items')
      local value = tonumber(element.text)
      -- A cleared field waits for digits: the stored minimum stays.
      if row and items[row] and value then
        items[row].min = math.max(0, math.floor(value))
        ctx:set('items', items)
        ctx:emit('changed', { items = items })
      end
    end,
    slot = function(ctx, event)
      local element = event.element
      local row = element and element.tags and element.tags.board_row
      local items = ctx:get('items')
      local held = ctx:get('held')
      if row == nil then
        return
      end
      if event.button == defines.mouse_button_type.right then
        -- Right click: cancel a pick-up, otherwise remove the item.
        if held then
          ctx:set('held', false)
        elseif items[row] then
          table.remove(items, row)
          ctx:set('items', items)
          ctx:emit('changed', { items = items })
        end
        return
      end
      if not held then
        if items[row] then
          ctx:set('held', row)
        end
      elseif row == held then
        ctx:set('held', false)
      elseif items[row] then
        items[held], items[row] = items[row], items[held]
        ctx:set('items', items)
        ctx:set('held', false)
        ctx:emit('changed', { items = items })
      else
        items[#items + 1] = table.remove(items, held)
        ctx:set('items', items)
        ctx:set('held', false)
        ctx:emit('changed', { items = items })
      end
    end,
  },
  render = function(ctx)
    local items = ctx:get('items')
    local held = ctx:get('held')
    local bump = ctx:get('bump')
    local columns = ctx.props.columns
    -- Whole rows only: the filled slots, then at least one row to pick from.
    local total = (math.floor(#items / columns) + 1) * columns
    local children = {}
    for row = 1, total do
      local entry = items[row]
      local children_of_cell = {}
      if not entry and not held then
        children_of_cell[1] = {
          type = 'choose-elem-button', name = ctx.props.name .. '__slot_' .. row .. '_' .. bump,
          elem_type = 'item',
          enabled = ctx.props.enabled,
          tags = { board_row = row },
          on_elem_changed = 'choose',
          style = 'slot_button',
          style_mods = { size = layout.SLOT },
        }
      else
        -- A pick-up turns every slot into a drop target; its own slot is
        -- toggled and a left click on it puts the item back.
        children_of_cell[1] = {
          type = 'sprite-button', name = ctx.props.name .. '__slot_' .. row,
          sprite = entry and ('item/' .. entry.name) or nil,
          toggled = entry ~= nil and row == held,
          enabled = ctx.props.enabled,
          tooltip = entry and { '', '[item=' .. entry.name .. ']', '\n', { constants.PREFIX .. (held and '.board-drop-tooltip' or '.board-slot-tooltip') } }
            or { constants.PREFIX .. '.board-drop-tooltip' },
          tags = { board_row = row },
          on_click = 'slot',
          style = 'slot_button',
          style_mods = { size = layout.SLOT },
        }
        -- While an item is held every filled slot is a whole drop target:
        -- the minimum fields step aside until it is put down.
        if entry and not held then
          children_of_cell[2] = {
            type = 'textfield', name = ctx.props.name .. '__min_' .. row,
            text = tostring(entry.min or 0),
            numeric = true, allow_decimal = false, allow_negative = false,
            enabled = ctx.props.enabled,
            tooltip = { constants.PREFIX .. '.board-min-tooltip' },
            tags = { board_row = row },
            on_text_changed = 'min_changed',
            style = 'shm_ol_board_count',
            style_mods = {
              width = layout.SLOT, height = layout.SLOT_COUNT,
              left_margin = -layout.SLOT, top_margin = layout.SLOT - layout.SLOT_COUNT,
            },
          }
        end
      end
      children[row] = {
        type = 'flow', name = ctx.props.name .. '__cell_' .. row, direction = 'horizontal',
        style_mods = { horizontal_spacing = 0 },
        children = children_of_cell,
      }
    end
    local body = {
      type = 'flow', name = ctx.props.name, direction = 'vertical',
      style_mods = { vertical_spacing = layout.GAP, width = ctx.props.width },
      children = {
        {
          type = 'table', name = ctx.props.name .. '__grid', column_count = columns,
          style_mods = { cell_padding = 0, horizontal_spacing = layout.SLOT_GAP, vertical_spacing = layout.SLOT_GAP },
          children = children,
        },
      },
    }
    if held and items[held] then
      body.children[2] = {
        type = 'label', name = ctx.props.name .. '__moving',
        caption = { constants.PREFIX .. '.board-moving', '[item=' .. items[held].name .. ']' },
        style_mods = { single_line = false, maximal_width = ctx.props.width, font_color = { 1, 0.75, 0.4 } },
      }
    end
    return body
  end,
}

gui.define(FilterBoard.name, FilterBoard)
return FilterBoard
