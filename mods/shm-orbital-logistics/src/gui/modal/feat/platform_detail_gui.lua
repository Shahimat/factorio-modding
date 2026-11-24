-- Feature component: the detail area of one expanded platform row — the v2
-- layout in two cards, sections separated by one equal gap. Left: the mod's
-- own filter list and "+ Filter", always available. A filter row is a name
-- button (the selected one is toggled), its type glyph and a pencil; the
-- pencil (or the glyph) turns the row into an inline name field and a strip
-- of type glyphs. Right: the selected filter's configuration by kind and
-- its state. The player's groups stay on the hub as ordinary sections; the
-- list never shows them.
--
-- Every edit goes to the registry through shared/apply and rebuilds the gui
-- model in the same tick, so nothing here reads a stale snapshot to build
-- the next write.

local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local Label = require('src.gui.modal.components.label_gui')
local views = require('src.gui.modal.shared.detail_views')
local apply = require('src.gui.modal.shared.apply')

local SOURCE_KEYS = { 'planet', 'platforms', 'any' }
local SUPPLY_KEYS = { 'platform', 'planet' }

local PlatformDetail = {
  name = 'PlatformDetail',
  state = {
    selected = {},  -- platform index -> selected filter id
    editing = {},   -- platform index -> filter id being renamed or retyped
    edit_name = {}, -- platform index -> the name when the editing began
  },
  props = {
    platform = {},
    width = 0,
  },
  actions = {
    select = function(ctx, event)
      local plat = ctx.props.platform.index
      local selected = ctx:get('selected')
      local editing = ctx:get('editing')
      selected[plat] = event.element.tags.section
      editing[plat] = nil
      ctx:set('selected', selected)
      ctx:set('editing', editing)
    end,
    edit = function(ctx, event)
      -- The pencil and the type glyph start or finish editing the row.
      local plat = ctx.props.platform.index
      local id = event.element.tags.v2filter
      local selected = ctx:get('selected')
      local editing = ctx:get('editing')
      selected[plat] = id
      if editing[plat] == id then
        editing[plat] = nil
      else
        editing[plat] = id
        local edit_name = ctx:get('edit_name')
        for _, row in ipairs(ctx.props.platform.detail.v2_filters or {}) do
          if row.index == id then
            edit_name[plat] = row.name or ''
          end
        end
        ctx:set('edit_name', edit_name)
        apply.focus(ctx.player_index, 'shm_ol_filter_edit_' .. plat .. '_' .. id)
      end
      ctx:set('selected', selected)
      ctx:set('editing', editing)
    end,
    kind = function(ctx, event)
      apply.event_patch(game.get_player(ctx.player_index), ctx.props.platform.index, event, '', { kind = event.element.tags.kind })
    end,
    add = function(ctx)
      apply.filter_add(game.get_player(ctx.player_index), ctx.props.platform.index)
    end,
    remove = function(ctx, event)
      apply.filter_remove(game.get_player(ctx.player_index), ctx.props.platform.index, event.element.tags.v2filter)
    end,
    name_typed = function(ctx, event)
      apply.name_typed(ctx.player_index, ctx.props.platform.index, event.element.tags.v2filter, event.element.text)
    end,
    name_confirmed = function(ctx, event)
      apply.name_typed(ctx.player_index, ctx.props.platform.index, event.element.tags.v2filter, event.element.text)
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
    supply_changed = function(ctx, event)
      apply.event_patch(game.get_player(ctx.player_index), ctx.props.platform.index, event, 'v2supply', { supply = SUPPLY_KEYS[event.payload.selected] })
    end,
    proxy_changed = function(ctx, event)
      apply.event_patch(game.get_player(ctx.player_index), ctx.props.platform.index, event, '', { proxy = event.element.state })
    end,
    quota_changed = function(ctx, event)
      apply.event_patch(game.get_player(ctx.player_index), ctx.props.platform.index, event, 'v2board', { items = apply.board_items(event) })
    end,
  },
  render = function(ctx)
    local platform = ctx.props.platform
    local detail = platform.detail
    local plat = platform.index
    local columns = layout.detail_columns(ctx.props.width)
    local selected_state = ctx:get('selected')
    local editing_state = ctx:get('editing')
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

    local filters = detail.v2_filters or {}
    local selected = nil
    for _, row in ipairs(filters) do
      if row.index == selected_state[plat] then
        selected = row
        break
      end
    end
    selected = selected or filters[1]

    -- Left card: the filter list. A click only switches the right pane.
    local inner_list = columns.list - 2 * layout.CARD_PADDING
    local inner_pane = columns.pane - 2 * layout.CARD_PADDING
    local control = layout.KIND_BUTTON + layout.GAP
    local name_width = inner_list - 2 * control
    local rows = {}
    for _, row in ipairs(filters) do
      local is_selected = selected ~= nil and row.index == selected.index
      local is_editing = is_selected and editing_state[plat] == row.index
      local kinds = {}
      for _, kind in ipairs(constants.KINDS) do
        kinds[#kinds + 1] = {
          type = 'sprite-button', name = 'shm_ol_filter_pick_' .. plat .. '_' .. row.index .. '_' .. kind,
          sprite = constants.KIND_SPRITES[kind], toggled = kind == row.kind,
          tooltip = { constants.PREFIX .. '.kind-' .. kind },
          tags = { v2filter = row.index, kind = kind }, on_click = 'kind',
          style = 'slot_button', style_mods = { size = layout.KIND_BUTTON },
        }
      end
      rows[#rows + 1] = {
        type = 'flow', name = 'shm_ol_filter_' .. plat .. '_' .. row.index, direction = 'vertical',
        style_mods = { width = inner_list, vertical_spacing = layout.GAP },
        children = {
          {
            type = 'flow', name = 'shm_ol_filter_row_' .. plat .. '_' .. row.index, direction = 'horizontal',
            style_mods = { horizontal_spacing = layout.GAP, vertical_align = 'center' },
            children = {
              -- Both name controls always exist; visibility picks one, so a
              -- click never recreates its own element.
              {
                type = 'button', name = 'shm_ol_filter_name_' .. plat .. '_' .. row.index,
                caption = row.caption, tooltip = row.group, toggled = is_selected, visible = not is_editing,
                tags = { card = plat, section = row.index }, on_click = 'select',
                style = 'button',
                -- Left aligned like the edit field: the text keeps its place
                -- when the pencil swaps the button for the field.
                style_mods = { width = name_width, height = layout.ITEM + 6, padding = 2, horizontal_align = 'left' },
              },
              {
                type = 'textfield', name = 'shm_ol_filter_edit_' .. plat .. '_' .. row.index,
                -- The typed text stays as typed: the field keeps the name of
                -- the editing start, so a per-letter apply never moves the caret.
                text = edit_name_state[plat] or row.name or '',
                tooltip = { constants.PREFIX .. '.name-tooltip' },
                visible = is_editing, tags = { card = plat, v2filter = row.index },
                on_text_changed = 'name_typed', on_confirmed = 'name_confirmed',
                style_mods = { width = name_width, height = layout.ITEM + 6 },
              },
              {
                type = 'sprite-button', name = 'shm_ol_filter_kind_' .. plat .. '_' .. row.index,
                sprite = constants.KIND_SPRITES[row.kind], toggled = is_editing,
                tooltip = { '', { constants.PREFIX .. '.kind-pick' }, '\n', { constants.PREFIX .. '.kind-' .. row.kind } },
                tags = { card = plat, v2filter = row.index }, on_click = 'edit',
                style = 'slot_button', style_mods = { size = layout.KIND_BUTTON },
              },
              {
                type = 'sprite-button', name = 'shm_ol_filter_pencil_' .. plat .. '_' .. row.index,
                sprite = constants.SPRITE_EDIT, toggled = is_editing,
                tooltip = { constants.PREFIX .. '.edit-tooltip' },
                tags = { card = plat, v2filter = row.index }, on_click = 'edit',
                style = 'slot_button', style_mods = { size = layout.KIND_BUTTON },
              },
            },
          },
          {
            type = 'flow', name = 'shm_ol_filter_kinds_' .. plat .. '_' .. row.index, direction = 'horizontal',
            visible = is_editing,
            style_mods = { width = inner_list, horizontal_spacing = layout.GAP, horizontal_align = 'right' },
            children = kinds,
          },
        },
      }
    end

    -- Right card: the selected filter's pane, or the empty hint.
    local pane = {}
    if selected then
      pane = {
        views.places(selected, inner_pane),
        views.intake(selected, inner_pane),
        views.items(selected, inner_pane),
        views.state(selected, inner_pane),
        {
          type = 'button', name = 'shm_ol_v2_remove_' .. plat .. '_' .. selected.index,
          caption = { constants.PREFIX .. '.filter-remove' },
          tags = { v2filter = selected.index }, on_click = 'remove',
          style_mods = { width = layout.PURPOSE * 2, height = layout.ITEM, padding = 2 },
        },
      }
    else
      pane[1] = {
        component = Label.name, key = 'filters-empty',
        props = {
          caption = { constants.PREFIX .. '.filters-empty' },
          style_mods = { single_line = false, maximal_width = inner_pane },
        },
      }
    end

    -- The filter list and the pane: side by side on a normal window, one
    -- under the other on the narrowed window (next to a hub window).
    children[#children + 1] = {
      type = 'flow', name = 'shm_ol_row_columns_' .. plat,
      direction = columns.below and 'vertical' or 'horizontal',
      style_mods = columns.below
        and { vertical_spacing = layout.SECTION_GAP }
        or { horizontal_spacing = layout.SECTION_GAP, vertical_align = 'top' },
      children = {
        {
          type = 'frame', name = 'shm_ol_filter_list_' .. plat, style = 'inside_deep_frame', direction = 'vertical',
          style_mods = { width = columns.list, padding = layout.CARD_PADDING },
          children = {
            {
              type = 'flow', name = 'shm_ol_filter_rows_' .. plat, direction = 'vertical',
              style_mods = { vertical_spacing = layout.SECTION_GAP, width = inner_list },
              children = {
                { component = Label.name, key = 'filters-title', props = { caption = { constants.PREFIX .. '.filters' }, style = 'caption_label' } },
                {
                  type = 'flow', name = 'shm_ol_filter_items_' .. plat, direction = 'vertical',
                  style_mods = { vertical_spacing = layout.GAP, width = inner_list },
                  children = rows,
                },
                {
                  type = 'button', name = 'shm_ol_filter_add_' .. plat,
                  caption = { constants.PREFIX .. '.filter-add' },
                  tags = { card = plat }, on_click = 'add',
                  style_mods = { width = inner_list, height = layout.ITEM + 4, padding = 2 },
                },
              },
            },
          },
        },
        {
          type = 'frame', name = 'shm_ol_row_detail', style = 'inside_deep_frame', direction = 'vertical',
          style_mods = { width = columns.pane, padding = layout.CARD_PADDING },
          children = {
            {
              type = 'flow', name = 'shm_ol_filter_config_' .. plat, direction = 'vertical',
              style_mods = { vertical_spacing = layout.SECTION_GAP, width = inner_pane },
              children = pane,
            },
          },
        },
      },
    }
    return {
      type = 'flow', name = 'shm_ol_row_detail_root', direction = 'vertical',
      style_mods = { vertical_spacing = layout.SECTION_GAP },
      children = children,
    }
  end,
}

gui.define(PlatformDetail.name, PlatformDetail)
return PlatformDetail
