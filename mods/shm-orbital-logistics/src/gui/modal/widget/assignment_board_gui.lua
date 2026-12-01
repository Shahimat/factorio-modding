-- Clean item board widget of an assignment: a dense grid of slots like the
-- hub's request board — an item icon with its minimum as a count caption in
-- the corner. Ten slots per row; a row is added as soon as the last slot of
-- the previous row is taken, so the last row always keeps a free slot to
-- pick from. No domain knowledge: the items arrive in props (already in
-- board order), every change emits {items = ...} and shows once the owner
-- passes them back; a click on a filled slot emits {pos = ..., cursor = ...}
-- — the slot and the screen point of the click — for the owner to open the
-- amount window next to the slot; a pick in an empty slot emits
-- {name = ..., quality = ..., pos = ..., cursor = ...} with the point of
-- the press that opened the chooser — the owner adds the pair and opens
-- the amount window at once, as the game's own chooser docks its count bar
-- under the pick. The empty slot is the game's own choice of an item with
-- a quality (decision of the owner, 2026-11-29): the chooser of the hub
-- slots, with the quality; an item in the player's hand (the pipette, Q)
-- lands with its quality too. A slot of another quality than normal shows
-- the quality mark in its corner. The live prop (by the key "name|quality":
-- label, stored, incoming) fills the slot tooltip and, with the accepts
-- prop, the look of the slot: an outlined slot while cargo is on its way, a
-- red one while the stock is short with nothing on the way and the
-- assignment can take the item here (shared/slot_state). The number of the
-- slot is its minimum in the bottom right corner; the cargo on the way is
-- read in the tooltip, as in the hub window.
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
local slot_state = require('src.gui.modal.shared.slot_state')
local pipette = require('src.gui.modal.shared.pipette')

local item = require('prototypes.item')

--- Предметы пропса — обычным массивом: props доступны только на чтение.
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
    -- The assignment can take its items where the platform stands now and
    -- the block is on: only then a short slot goes red.
    accepts = true,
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
    press = function(ctx, event)
      if event.button == defines.mouse_button_type.left then
        -- An item in the player's hand (the pipette, Q) lands on the empty
        -- slot with its quality, like over a filter slot of the hub; the
        -- hand keeps its item. The planet icon of the planet pipette is no
        -- item for the board.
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
      -- The press on an empty slot opens the native chooser; its screen
      -- point anchors the amount window that opens after the pick.
      ctx:set('pressed', { pos = event.element.tags.board_row, cursor = event.cursor_display_location })
    end,
    choose = function(ctx, event)
      local element = event.element
      local value = element and element.valid and element.elem_value or nil
      -- The chooser hands the pair "item + quality" (the game's own choice
      -- of the hub slots); a plain name means the normal quality.
      local name = type(value) == 'table' and value.name or value
      if not name then
        return
      end
      local quality = type(value) == 'table' and value.quality or nil
      -- The pickers are recreated empty after every pick.
      ctx:set('bump', ctx:get('bump') + 1)
      local pressed = ctx:get('pressed')
      local cursor = pressed and pressed.pos == element.tags.board_row and pressed.cursor or nil
      ctx:set('pressed', false)
      -- The owner adds the item and opens the amount window at once, as the
      -- game's own chooser docks its count bar under the picked item.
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
          -- The game's own choice of the hub slots: an item with its
          -- quality (decision of the owner, 2026-11-29).
          elem_type = 'item-with-quality',
          enabled = ctx.props.enabled,
          raise_hover_events = true,
          tags = tags_of(ctx.props, { board_row = pos }),
          on_elem_changed = 'choose', on_click = 'press',
          style = 'slot_button',
          style_mods = { size = layout.SLOT },
          -- Only items the force can get; the long list is a static
          -- property, rewritten when its version changes and never diffed.
          static = { elem_filters = ctx.props.available },
          static_version = ctx.props.available_version,
        }
      else
        local quality = item.quality_of(entry)
        local live = (ctx.props.live or {})[item.key(entry.name, quality)] or {}
        local incoming = live.incoming or 0
        local state = slot_state.of(live.stored, incoming, entry.min, ctx.props.accepts)
        local inactive = state == slot_state.INACTIVE
        -- The name goes as plain text after the icon: a rich text link
        -- alone may show the icon without the name. An item of another
        -- quality than normal is named by the game's own rich text with the
        -- quality ("Rare iron plate"). The game's own item tooltip follows
        -- these lines through elem_tooltip.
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
          -- The quality mark in the corner of a slot of another quality
          -- than normal, as the game shows it.
          quality = quality ~= item.NORMAL_QUALITY and quality or nil,
          -- An inactive slot is switched off: the game dims its icon like
          -- the slot of a switched-off hub section. The clicks and the
          -- tooltip go to the invisible overlay added after the caption.
          enabled = ctx.props.enabled and not inactive,
          raise_hover_events = true,
          tooltip = tooltip,
          elem_tooltip = { type = 'item', name = entry.name, quality = quality },
          tags = tags,
          on_click = 'slot',
          -- Like a hub request slot: outlined while cargo is on its way,
          -- red while short with nothing on the way, plain otherwise.
          style = slot_state.STYLE[state],
          style_mods = { size = layout.SLOT },
        }
        -- The count caption sits over the lower part of the slot and lets
        -- the click through to the slot; an inactive slot shows it dimmed.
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
          -- The invisible overlay of a switched-off slot: the game gives no
          -- click, right click, tooltip or hover to a disabled element, so a
          -- transparent button of the game's own universe map lies over the
          -- slot with the same tags and actions. It is a button on purpose:
          -- a non-button overlay reports its click at the press, not at the
          -- release, and gives no hover at the release over another slot, so
          -- a drag started on it could not move the item
          -- (engine-ui-simulations). The flow cursor stands at the slot's
          -- right edge; the overlay is pulled back over the slot.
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

gui.define(AssignmentBoard.name, AssignmentBoard)
return AssignmentBoard
