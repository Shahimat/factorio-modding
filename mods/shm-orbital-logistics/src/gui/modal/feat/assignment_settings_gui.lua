local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local apply = require('src.gui.modal.shared.apply')
local views = require('src.gui.modal.shared.detail_views')
local PlacesPicker = require('src.gui.modal.widget.places_picker_gui')
local Radio = require('src.gui.modal.widget.radio_gui')

local PEERS = { 'planet', 'platforms', 'any' }
local SUPPLY = { 'platform', 'planet' }

local function places(props, field, heading, width)
  return views.section(field, {
    views.heading(heading),
    {
      component = PlacesPicker.name, key = 'picker',
      props = {
        name = 'shm_ol_v2_' .. field .. '_' .. props.platform_index .. '_' .. props.assignment_id,
        field = field, selected = props[field .. '_names'], options = props.place_options,
        tooltip = { constants.PREFIX .. '.places-tooltip' }, columns = layout.place_columns(width),
      },
      on = { changed = 'places_changed' },
    },
  })
end

local function radio(props, field, width)
  local values = field == 'supply' and SUPPLY or PEERS
  local options = {}
  for index, value in ipairs(values) do
    options[index] = { value = value, caption = { constants.PREFIX .. '.' .. field .. '-' .. value } }
  end
  local id = '_' .. props.platform_index .. '_' .. props.assignment_id
  local control = {
    component = Radio.name, key = 'radio',
    props = {
      name = 'shm_ol_v2_' .. field .. id, field = field, options = options, selected = props[field],
      direction = layout.radio_direction(field == 'supply' and width - layout.PROXY_ROW or width, #options),
    },
    on = { changed = 'option_changed' },
  }
  if field == 'supply' then
    control = {
      type = 'flow', key = 'controls', direction = 'horizontal', raise_hover_events = true,
      style_mods = { horizontal_spacing = layout.SECTION_GAP, vertical_align = 'center' },
      children = {
        control,
        {
          type = 'flow', key = 'proxy', direction = 'horizontal', raise_hover_events = true,
          style_mods = { horizontal_spacing = layout.GAP, vertical_align = 'center' },
          children = {
            {
              type = 'checkbox', name = 'shm_ol_v2_proxy' .. id, state = props.proxy, style = 'checkbox',
              tags = { assignment = props.assignment_id }, on_checked_state_changed = 'proxy_changed', raise_hover_events = true,
            },
            { type = 'label', caption = { constants.PREFIX .. '.pane-proxy' }, raise_hover_events = true },
          },
        },
      },
    }
  end
  return views.section(field, { views.heading('pane-' .. field), control })
end

local AssignmentSettings = {
  name = 'AssignmentSettings',
  props = {
    platform_index = 0, assignment_id = 0, width = 0, kind = 'reserve', from_names = {}, to_names = {}, place_options = {},
    source = 'planet', sink = 'any', supply = 'platform', proxy = false,
  },
  actions = {
    places_changed = function(ctx, event)
      local selected = {}
      for _, name in ipairs(event.payload.selected) do selected[name] = true end
      apply.assignment_patch(game.get_player(ctx.player_index), ctx.props.platform_index, ctx.props.assignment_id,
        { [event.payload.field] = selected })
    end,
    option_changed = function(ctx, event)
      apply.assignment_patch(game.get_player(ctx.player_index), ctx.props.platform_index, ctx.props.assignment_id,
        { [event.payload.field] = event.payload.selected })
    end,
    proxy_changed = function(ctx, event)
      apply.assignment_patch(game.get_player(ctx.player_index), ctx.props.platform_index, ctx.props.assignment_id,
        { proxy = event.element.state })
    end,
  },
  render = function(ctx)
    local props = ctx.props
    if props.kind == 'transport' then
      local half = math.floor((props.width - layout.SECTION_GAP) / 2)
      return {
        type = 'flow', direction = 'horizontal', raise_hover_events = true,
        style_mods = { horizontal_spacing = layout.SECTION_GAP, vertical_align = 'top' },
        children = {
          views.section('intake', { places(props, 'from', 'pane-from', half), radio(props, 'source', half) }, half),
          views.section('delivery', { places(props, 'to', 'pane-to', half), radio(props, 'sink', half) }, half),
        },
      }
    end
    local depot = props.kind == 'depot'
    return {
      type = 'flow', direction = 'vertical', raise_hover_events = true,
      style_mods = { vertical_spacing = layout.SECTION_GAP },
      children = {
        places(props, 'from', depot and 'pane-where' or 'pane-from', props.width),
        radio(props, depot and 'supply' or 'source', props.width),
      },
    }
  end,
}

gui.define(AssignmentSettings.name, AssignmentSettings)
return AssignmentSettings
