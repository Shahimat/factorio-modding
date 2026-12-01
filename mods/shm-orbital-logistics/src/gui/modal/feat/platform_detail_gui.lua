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

local function board_source(event)
  local id, block = string.match(event.source or '', '^v2board(%d+)_(%d+)$')
  return tonumber(id), tonumber(block)
end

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
    selected = {},
    editing = {},
    picking = {},
    edit_name = {},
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
      local id, block = board_source(event)
      apply.board_set(game.get_player(ctx.player_index), ctx.props.platform.index, id, block, apply.board_items(event))
    end,
    board_edit = function(ctx, event)
      local id, block = board_source(event)
      apply.open_amount(game.get_player(ctx.player_index), ctx.props.platform.index, id, block, event.payload.pos, event.payload.cursor)
    end,
    board_picked = function(ctx, event)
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

    local inner_list = columns.list - 2 * layout.CARD_PADDING
    local inner_pane = columns.pane - 2 * layout.CARD_PADDING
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
              {
                type = 'button', name = 'shm_ol_assignment_name_' .. plat .. '_' .. row.index,
                caption = row.caption, tooltip = row.group, toggled = is_selected, visible = not is_editing,
                tags = { card = plat, section = row.index }, on_click = 'select',
                style = 'button',
                style_mods = { width = name_width, height = layout.ITEM + 6, padding = 2, horizontal_align = 'left' },
              },
              {
                type = 'textfield', name = 'shm_ol_assignment_edit_' .. plat .. '_' .. row.index,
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

    local pane = {}
    if selected then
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
