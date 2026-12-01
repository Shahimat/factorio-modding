-- Feature component: the detail area of one expanded platform row — the v2
-- layout in two cards, sections separated by one equal gap. Left: the mod's
-- own assignment list under an "Assignments" header with the add icon
-- button in its right corner. An assignment row is a name button (the
-- selected one is toggled), its type glyph, a pencil and a red trash; the
-- pencil turns the row into an inline name field, the type glyph opens a
-- strip of type glyphs, and a click on a type applies it at once and closes
-- the strip. Right: the selected assignment's configuration by kind
-- and its state. The player's groups stay on the hub as ordinary sections;
-- the list never shows them.
--
-- Every edit goes to the registry through shared/apply and rebuilds the gui
-- model in the same tick, so nothing here reads a stale snapshot to build
-- the next write.

local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local Label = require('src.gui.modal.components.label_gui')
local IconButton = require('src.gui.modal.components.icon_button_gui')
local views = require('src.gui.modal.shared.detail_views')
local apply = require('src.gui.modal.shared.apply')

local SOURCE_KEYS = { 'planet', 'platforms', 'any' }
local SINK_KEYS = { 'planet', 'platforms', 'any' }
local SUPPLY_KEYS = { 'platform', 'planet' }

--- Фильтр и блок из ключа дочернего компонента доски ("v2board<фильтр>_<блок>").
local function board_source(event)
  local id, block = string.match(event.source or '', '^v2board(%d+)_(%d+)$')
  return tonumber(id), tonumber(block)
end

--- Строка назначения перестаёт правиться: закрываются и поле имени, и
--- строка типов. Запись picking появилась позже остальных, в сохранениях
--- прежней версии её нет.
local function close_row(ctx, plat)
  local editing = ctx:get('editing')
  editing[plat] = nil
  ctx:set('editing', editing)
  local picking = ctx:get('picking') or {}
  picking[plat] = nil
  ctx:set('picking', picking)
end

local PlatformDetail = {
  name = 'PlatformDetail',
  state = {
    selected = {},   -- platform index -> selected assignment id
    editing = {},    -- platform index -> assignment id being renamed
    picking = {},    -- platform index -> assignment id with the type strip open
    edit_name = {},  -- platform index -> the name when the editing began
  },
  props = {
    platform = {},
    width = 0,
  },
  actions = {
    select = function(ctx, event)
      local plat = ctx.props.platform.index
      local selected = ctx:get('selected')
      selected[plat] = event.element.tags.section
      ctx:set('selected', selected)
      close_row(ctx, plat)
    end,
    edit = function(ctx, event)
      -- The pencil starts or finishes editing the row name; the type strip
      -- is a separate mode and closes.
      local plat = ctx.props.platform.index
      local id = event.element.tags.assignment
      local selected = ctx:get('selected')
      local editing = ctx:get('editing')
      selected[plat] = id
      if editing[plat] == id then
        editing[plat] = nil
      else
        editing[plat] = id
        local edit_name = ctx:get('edit_name')
        for _, row in ipairs(ctx.props.platform.detail.assignments or {}) do
          if row.index == id then
            edit_name[plat] = row.name or ''
          end
        end
        ctx:set('edit_name', edit_name)
        apply.focus(ctx.player_index, 'shm_ol_assignment_edit_' .. plat .. '_' .. id)
      end
      local picking = ctx:get('picking') or {}
      picking[plat] = nil
      ctx:set('selected', selected)
      ctx:set('picking', picking)
      ctx:set('editing', editing)
    end,
    pick = function(ctx, event)
      -- The type glyph opens and closes the type strip of its own row; the
      -- name field is not touched, but editing another row ends.
      local plat = ctx.props.platform.index
      local id = event.element.tags.assignment
      local selected = ctx:get('selected')
      selected[plat] = id
      local picking = ctx:get('picking') or {}
      if picking[plat] == id then
        picking[plat] = nil
      else
        picking[plat] = id
        local editing = ctx:get('editing')
        editing[plat] = nil
        ctx:set('editing', editing)
      end
      ctx:set('selected', selected)
      ctx:set('picking', picking)
    end,
    kind = function(ctx, event)
      -- A type of the strip applies at once and closes the strip.
      apply.event_patch(game.get_player(ctx.player_index), ctx.props.platform.index, event, '', { kind = event.element.tags.kind })
      local plat = ctx.props.platform.index
      local picking = ctx:get('picking') or {}
      picking[plat] = nil
      ctx:set('picking', picking)
    end,
    add = function(ctx)
      apply.assignment_add(game.get_player(ctx.player_index), ctx.props.platform.index)
    end,
    remove = function(ctx, event)
      apply.assignment_remove(game.get_player(ctx.player_index), ctx.props.platform.index, event.element.tags.assignment)
    end,
    name_typed = function(ctx, event)
      apply.name_typed(ctx.player_index, ctx.props.platform.index, event.element.tags.assignment, event.element.text)
    end,
    name_confirmed = function(ctx, event)
      apply.name_typed(ctx.player_index, ctx.props.platform.index, event.element.tags.assignment, event.element.text)
      local editing = ctx:get('editing')
      editing[ctx.props.platform.index] = nil
      ctx:set('editing', editing)
    end,
    from_changed = function(ctx, event)
      apply.event_patch(game.get_player(ctx.player_index), ctx.props.platform.index, event, 'v2from', { from = apply.place_set(event) })
    end,
    to_changed = function(ctx, event)
      apply.event_patch(game.get_player(ctx.player_index), ctx.props.platform.index, event, 'v2to', { to = apply.place_set(event) })
    end,
    source_changed = function(ctx, event)
      apply.event_patch(game.get_player(ctx.player_index), ctx.props.platform.index, event, 'v2source', { source = SOURCE_KEYS[event.payload.selected] })
    end,
    sink_changed = function(ctx, event)
      apply.event_patch(game.get_player(ctx.player_index), ctx.props.platform.index, event, 'v2sink', { sink = SINK_KEYS[event.payload.selected] })
    end,
    supply_changed = function(ctx, event)
      apply.event_patch(game.get_player(ctx.player_index), ctx.props.platform.index, event, 'v2supply', { supply = SUPPLY_KEYS[event.payload.selected] })
    end,
    proxy_changed = function(ctx, event)
      apply.event_patch(game.get_player(ctx.player_index), ctx.props.platform.index, event, '', { proxy = event.element.state })
    end,
    quota_changed = function(ctx, event)
      -- A child event carries the key of its source component, not the
      -- clicked element: the assignment and the block come from the key.
      local id, block = board_source(event)
      apply.board_set(game.get_player(ctx.player_index), ctx.props.platform.index, id, block, apply.board_items(event))
    end,
    board_edit = function(ctx, event)
      -- The click position anchors the amount window next to the slot.
      local id, block = board_source(event)
      apply.open_amount(game.get_player(ctx.player_index), ctx.props.platform.index, id, block, event.payload.pos, event.payload.cursor)
    end,
    board_picked = function(ctx, event)
      -- A pick in an empty slot adds the item with its quality and opens its
      -- amount window at once, anchored at the point of the press that
      -- opened the chooser.
      local id, block = board_source(event)
      apply.board_pick(game.get_player(ctx.player_index), ctx.props.platform.index, id, block,
        event.payload.name, event.payload.quality, event.payload.pos, event.payload.cursor)
    end,
    block_add = function(ctx, event)
      local id = event.element.tags.assignment or ctx:get('selected')[ctx.props.platform.index]
      apply.block_add(game.get_player(ctx.player_index), ctx.props.platform.index, id)
    end,
    block_remove = function(ctx, event)
      apply.block_remove(game.get_player(ctx.player_index), ctx.props.platform.index, event.element.tags.assignment, event.element.tags.block)
    end,
    block_active = function(ctx, event)
      apply.block_active(game.get_player(ctx.player_index), ctx.props.platform.index, event.element.tags.assignment, event.element.tags.block, event.element.state)
    end,
    block_edit = function(ctx, event)
      -- The pencil opens the "Change logistic group" window next to itself.
      local tags = event.element.tags
      apply.open_group(game.get_player(ctx.player_index), ctx.props.platform.index, tags.assignment, tags.block, event.cursor_display_location)
    end,
  },
  render = function(ctx)
    local platform = ctx.props.platform
    local detail = platform.detail
    local plat = platform.index
    local columns = layout.detail_columns(ctx.props.width)
    local selected_state = ctx:get('selected')
    local editing_state = ctx:get('editing')
    -- The record appeared after the other two: older saves have no entry.
    local picking_state = ctx:get('picking') or {}
    local edit_name_state = ctx:get('edit_name')
    local children = {}

    for _, warning in ipairs(detail.warnings) do
      children[#children + 1] = {
        component = Label.name, key = warning.name,
        props = {
          caption = warning.caption, name = warning.name,
          style_mods = { font_color = { 1, 0.3, 0.3 }, single_line = false, maximal_width = ctx.props.width },
        },
      }
    end

    local assignments = detail.assignments or {}
    local selected = nil
    for _, row in ipairs(assignments) do
      if row.index == selected_state[plat] then
        selected = row
        break
      end
    end
    selected = selected or assignments[1]

    -- Left card: the assignment list. A click only switches the right pane.
    local inner_list = columns.list - 2 * layout.CARD_PADDING
    local inner_pane = columns.pane - 2 * layout.CARD_PADDING
    -- The name takes what is left of the three square buttons of a row.
    local name_width = inner_list - 3 * layout.KIND_BUTTON - 2 * layout.GAP
    local rows = {}
    for _, row in ipairs(assignments) do
      local is_selected = selected ~= nil and row.index == selected.index
      local is_editing = is_selected and editing_state[plat] == row.index
      local is_picking = is_selected and picking_state[plat] == row.index
      local kinds = {}
      for _, kind in ipairs(constants.KINDS) do
        kinds[#kinds + 1] = {
          type = 'sprite-button', name = 'shm_ol_assignment_pick_' .. plat .. '_' .. row.index .. '_' .. kind,
          sprite = constants.KIND_SPRITES[kind], toggled = kind == row.kind,
          tooltip = { constants.PREFIX .. '.kind-' .. kind },
          tags = { assignment = row.index, kind = kind }, on_click = 'kind',
          style = 'slot_button', style_mods = { size = layout.KIND_BUTTON },
        }
      end
      local function row_button(suffix, sprite, is_toggled, tooltip, action)
        return {
          type = 'sprite-button', name = 'shm_ol_assignment_' .. suffix .. '_' .. plat .. '_' .. row.index,
          sprite = sprite, toggled = is_toggled, tooltip = tooltip,
          tags = { card = plat, assignment = row.index }, on_click = action,
          raise_hover_events = true,
          style = 'slot_button', style_mods = { size = layout.KIND_BUTTON },
        }
      end
      rows[#rows + 1] = {
        type = 'flow', name = 'shm_ol_assignment_' .. plat .. '_' .. row.index, direction = 'vertical',
        style_mods = { width = inner_list, vertical_spacing = layout.GAP },
        children = {
          {
            type = 'flow', name = 'shm_ol_assignment_row_' .. plat .. '_' .. row.index, direction = 'horizontal',
            style_mods = { horizontal_spacing = layout.GAP, vertical_align = 'center' },
            children = {
              -- Both name controls always exist; visibility picks one, so a
              -- click never recreates its own element.
              {
                type = 'button', name = 'shm_ol_assignment_name_' .. plat .. '_' .. row.index,
                caption = row.caption, tooltip = row.group, toggled = is_selected, visible = not is_editing,
                tags = { card = plat, section = row.index }, on_click = 'select',
                style = 'button',
                -- Left aligned like the edit field: the text keeps its place
                -- when the pencil swaps the button for the field.
                style_mods = { width = name_width, height = layout.ITEM + 6, padding = 2, horizontal_align = 'left' },
              },
              {
                type = 'textfield', name = 'shm_ol_assignment_edit_' .. plat .. '_' .. row.index,
                -- The typed text stays as typed: the field keeps the name of
                -- the editing start, so a per-letter apply never moves the caret.
                text = edit_name_state[plat] or row.name or '',
                tooltip = { constants.PREFIX .. '.name-tooltip' },
                visible = is_editing, tags = { card = plat, assignment = row.index },
                on_text_changed = 'name_typed', on_confirmed = 'name_confirmed',
                style_mods = { width = name_width, height = layout.ITEM + 6 },
              },
              row_button('kind', constants.KIND_SPRITES[row.kind], is_picking,
                { '', { constants.PREFIX .. '.kind-pick' }, '\n', { constants.PREFIX .. '.kind-' .. row.kind } }, 'pick'),
              row_button('pencil', constants.SPRITE_EDIT, is_editing,
                { constants.PREFIX .. '.edit-tooltip' }, 'edit'),
              {
                type = 'sprite-button', name = 'shm_ol_assignment_trash_' .. plat .. '_' .. row.index,
                sprite = constants.SPRITE_REMOVE,
                tooltip = { constants.PREFIX .. '.assignment-remove' },
                tags = { card = plat, assignment = row.index }, on_click = 'remove',
                raise_hover_events = true,
                style = constants.STYLE_REMOVE, style_mods = { size = layout.KIND_BUTTON },
              },
            },
          },
          {
            type = 'flow', name = 'shm_ol_assignment_kinds_' .. plat .. '_' .. row.index, direction = 'horizontal',
            visible = is_picking,
            style_mods = { width = inner_list, horizontal_spacing = layout.GAP, horizontal_align = 'right' },
            children = kinds,
          },
        },
      }
    end

    -- Right card: the selected assignment's pane, or the empty hint.
    local pane = {}
    if selected then
      -- The source radio of a transport lives in its places row, so the
      -- intake view of a transport is absent. The nodes are added one by
      -- one: a nil inside a list would cut the pane short.
      local places = views.places(selected, inner_pane)
      local intake = views.intake(selected, inner_pane)
      local items = views.items(selected, inner_pane)
      local state = views.state(selected, inner_pane)
      pane[#pane + 1] = places
      if intake then pane[#pane + 1] = intake end
      pane[#pane + 1] = items
      pane[#pane + 1] = state
    else
      pane[1] = {
        component = Label.name, key = 'assignments-empty',
        props = {
          caption = { constants.PREFIX .. '.assignments-empty' },
          style_mods = { single_line = false, maximal_width = inner_pane },
        },
      }
    end

    -- The assignment list and the pane: side by side on a normal window, one
    -- under the other on the narrowed window (next to a hub window).
    children[#children + 1] = {
      type = 'flow', name = 'shm_ol_row_columns_' .. plat,
      direction = columns.below and 'vertical' or 'horizontal',
      style_mods = columns.below
        and { vertical_spacing = layout.SECTION_GAP }
        or { horizontal_spacing = layout.SECTION_GAP, vertical_align = 'top' },
      children = {
        {
          type = 'frame', name = 'shm_ol_assignment_list_' .. plat, style = 'inside_deep_frame', direction = 'vertical',
          style_mods = { width = columns.list, padding = layout.CARD_PADDING },
          children = {
            -- The header: the title, a spring, the add icon button in the
            -- right corner.
            {
              type = 'flow', name = 'shm_ol_assignment_header_' .. plat, direction = 'horizontal',
              style_mods = { width = inner_list, horizontal_spacing = layout.GAP, vertical_align = 'center' },
              children = {
                { component = Label.name, key = 'assignments-title', props = { caption = { constants.PREFIX .. '.assignments' }, style = 'caption_label' } },
                {
                  type = 'empty-widget', name = 'shm_ol_assignment_header_space_' .. plat,
                  style_mods = { horizontally_stretchable = true, height = layout.HEADER_BUTTON },
                },
                {
                  component = IconButton.name, key = 'add',
                  props = {
                    name = 'shm_ol_assignment_add_' .. plat,
                    sprite = constants.SPRITE_ADD, size = layout.HEADER_BUTTON,
                    tooltip = { constants.PREFIX .. '.assignment-add-tooltip' },
                  },
                  on = { pressed = 'add' },
                },
              },
            },
            {
              type = 'flow', name = 'shm_ol_assignment_items_' .. plat, direction = 'vertical',
              style_mods = { vertical_spacing = layout.GAP, width = inner_list },
              children = rows,
            },
          },
        },
        {
          type = 'frame', name = 'shm_ol_row_detail', style = 'inside_deep_frame', direction = 'vertical',
          style_mods = { width = columns.pane, padding = layout.CARD_PADDING },
          children = {
            {
              type = 'flow', name = 'shm_ol_assignment_config_' .. plat, direction = 'vertical',
              style_mods = { vertical_spacing = layout.SECTION_GAP, width = inner_pane },
              children = pane,
            },
          },
        },
      },
    }
    return views.raise_flows({
      type = 'flow', name = 'shm_ol_row_detail_root', direction = 'vertical',
      style_mods = { vertical_spacing = layout.SECTION_GAP },
      children = children,
    })
  end,
}

gui.define(PlatformDetail.name, PlatformDetail)
return PlatformDetail
