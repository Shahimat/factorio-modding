local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local pipette = require('src.gui.modal.shared.pipette')

local PlacesPicker = {
  name = 'PlacesPicker',
  state = { bump = 0 },
  props = {
    name = 'shm_ol_places',
    selected = {},
    single = false,
    enabled = true,
    tooltip = '',
    columns = 0,
  },
  actions = {
    choose = function(ctx, event)
      local element = event.element
      local value = element and element.valid and element.elem_value or nil
      local name = type(value) == 'table' and value.name or value
      if not name then
        return
      end
      local selected = {}
      if ctx.props.single then
        selected[1] = name
      else
        for _, chosen in ipairs(ctx.props.selected) do
          selected[#selected + 1] = chosen
        end
        local exists = false
        for _, chosen in ipairs(selected) do
          exists = exists or chosen == name
        end
        if not exists then
          selected[#selected + 1] = name
          table.sort(selected)
        end
      end
      ctx:set('bump', ctx:get('bump') + 1)
      ctx:emit('changed', { selected = selected })
    end,
    press = function(ctx, event)
      if event.button == defines.mouse_button_type.right then
        return
      end
      local name = pipette.planet(game.get_player(ctx.player_index))
      if not name then
        return
      end
      ctx:set('bump', ctx:get('bump') + 1)
      if not prototypes.space_location[name] then
        return
      end
      local selected, exists = {}, false
      for _, chosen in ipairs(ctx.props.selected) do
        selected[#selected + 1] = chosen
        exists = exists or chosen == name
      end
      if not exists then
        selected[#selected + 1] = name
        table.sort(selected)
      end
      ctx:emit('changed', { selected = selected })
    end,
    remove = function(ctx, event)
      local element = event.element
      local name = element and element.valid and element.tags and element.tags.picker_remove or nil
      if not name then
        return
      end
      local held = event.button ~= defines.mouse_button_type.right
        and pipette.planet(game.get_player(ctx.player_index)) or nil
      local replacement = held and prototypes.space_location[held] and held or nil
      local selected, held = {}, false
      for _, chosen in ipairs(ctx.props.selected) do
        if chosen ~= name then
          selected[#selected + 1] = chosen
          held = held or chosen == replacement
        end
      end
      if replacement and not held then
        selected[#selected + 1] = replacement
      end
      table.sort(selected)
      ctx:emit('changed', { selected = selected })
    end,
  },
  render = function(ctx)
    local names = {}
    for _, name in ipairs(ctx.props.selected) do
      names[#names + 1] = name
    end
    local bump = ctx:get('bump')
    local size = { size = layout.PLACE }
    if ctx.props.single then
      return {
        type = 'choose-elem-button', name = ctx.props.name,
        elem_type = 'space-location',
        ['space-location'] = names[1],
        enabled = ctx.props.enabled,
        tooltip = ctx.props.tooltip,
        tags = { picker = true, selected = names },
        on_elem_changed = 'choose',
        style_mods = size,
      }
    end
    local children = {}
    for _, name in ipairs(names) do
      local prototype = prototypes.space_location[name]
      children[#children + 1] = {
        type = 'sprite-button', name = ctx.props.name .. '__' .. name,
        sprite = prototype and ('space-location/' .. name) or 'utility/questionmark',
        tooltip = { '', prototype and prototype.localised_name or name, '\n', { constants.PREFIX .. '.picker-remove' } },
        enabled = ctx.props.enabled,
        style = 'slot_sized_button',
        tags = { picker_remove = name },
        on_click = 'remove', raise_hover_events = true,
        style_mods = size,
      }
    end
    children[#children + 1] = {
      type = 'choose-elem-button', name = ctx.props.name .. '__add_' .. bump,
      elem_type = 'space-location',
      enabled = ctx.props.enabled,
      tooltip = ctx.props.tooltip,
      tags = { picker = true, selected = names },
      on_elem_changed = 'choose', on_click = 'press',
      raise_hover_events = true,
      style_mods = size,
    }
    if ctx.props.columns and ctx.props.columns > 0 then
      return {
        type = 'table', name = ctx.props.name, column_count = ctx.props.columns,
        tags = { picker = true, selected = names },
        style_mods = { cell_padding = 0, horizontal_spacing = layout.SLOT_GAP, vertical_spacing = layout.SLOT_GAP },
        children = children,
      }
    end
    return {
      type = 'flow', name = ctx.props.name, direction = 'horizontal',
      tags = { picker = true, selected = names },
      style_mods = { horizontal_spacing = layout.SLOT_GAP },
      children = children,
    }
  end,
}

gui.define(PlacesPicker.name, PlacesPicker)
return PlacesPicker
