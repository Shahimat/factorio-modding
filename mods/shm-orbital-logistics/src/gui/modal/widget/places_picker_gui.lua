-- Clean place picker widget: chosen places as icons (click removes) and a
-- "+" button with the game's standard chooser with search. No domain
-- knowledge: the selection lives in component state, every change is
-- emitted to the owner as {selected = names}. `single` allows one place.
--
-- Engine corners worked around here: resetting a choose-elem-button value is
-- not supported as a property reset, so the "+" button's creation-time
-- `space-location` key (or its name via the bump counter) is changed to
-- recreate it empty after each pick.

local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')

local PlacesPicker = {
  name = 'PlacesPicker',
  state = { selected = {}, bump = 0 },
  props = {
    name = 'shm_ol_places',
    single = false,
    enabled = true,
    tooltip = '',
    columns = 0,
  },
  on_create = function(ctx)
    -- Initial selection arrives with the props of the first render.
    ctx:set('selected', ctx.props.selected or {})
  end,
  actions = {
    choose = function(ctx, event)
      local element = event.element
      local value = element and element.valid and element.elem_value or nil
      local name = type(value) == 'table' and value.name or value
      if not name then
        return
      end
      local selected = ctx:get('selected')
      if ctx.props.single then
        selected = { name }
      else
        local exists = false
        for _, chosen in ipairs(selected) do
          exists = exists or chosen == name
        end
        if not exists then
          selected[#selected + 1] = name
          table.sort(selected)
        end
      end
      ctx:set('selected', selected)
      -- The multi "+" button keeps its picked value natively; recreating it
      -- by name clears the choice for the next pick.
      ctx:set('bump', ctx:get('bump') + 1)
      ctx:emit('changed', { selected = selected })
    end,
    remove = function(ctx, event)
      local element = event.element
      local name = element and element.valid and element.tags and element.tags.picker_remove or nil
      if not name then
        return
      end
      local selected = {}
      for _, chosen in ipairs(ctx:get('selected')) do
        if chosen ~= name then
          selected[#selected + 1] = chosen
        end
      end
      ctx:set('selected', selected)
      ctx:emit('changed', { selected = selected })
    end,
  },
  render = function(ctx)
    local selected = ctx:get('selected')
    local bump = ctx:get('bump')
    local size = { size = layout.PLACE }
    if ctx.props.single then
      return {
        type = 'choose-elem-button', name = ctx.props.name,
        elem_type = 'space-location',
        ['space-location'] = selected[1],
        enabled = ctx.props.enabled,
        tooltip = ctx.props.tooltip,
        tags = { picker = true, selected = selected },
        on_elem_changed = 'choose',
        style_mods = size,
      }
    end
    local children = {}
    for _, name in ipairs(selected) do
      local prototype = prototypes.space_location[name]
      children[#children + 1] = {
        type = 'sprite-button', name = ctx.props.name .. '__' .. name,
        sprite = prototype and ('space-location/' .. name) or 'utility/questionmark',
        tooltip = { '', prototype and prototype.localised_name or name, '\n', { constants.PREFIX .. '.picker-remove' } },
        enabled = ctx.props.enabled,
        style = 'slot_sized_button',
        tags = { picker_remove = name },
        on_click = 'remove',
        style_mods = size,
      }
    end
    children[#children + 1] = {
      -- The bump in the name recreates the button empty after every pick.
      type = 'choose-elem-button', name = ctx.props.name .. '__add_' .. bump,
      elem_type = 'space-location',
      enabled = ctx.props.enabled,
      tooltip = ctx.props.tooltip,
      tags = { picker = true, selected = selected },
      on_elem_changed = 'choose',
      style_mods = size,
    }
    if ctx.props.columns and ctx.props.columns > 0 then
      return {
        type = 'table', name = ctx.props.name, column_count = ctx.props.columns,
        tags = { picker = true, selected = selected },
        style_mods = { cell_padding = 0, horizontal_spacing = 0 },
        children = children,
      }
    end
    return {
      type = 'flow', name = ctx.props.name, direction = 'horizontal',
      tags = { picker = true, selected = selected },
      style_mods = { horizontal_spacing = 0 },
      children = children,
    }
  end,
}

gui.define(PlacesPicker.name, PlacesPicker)
return PlacesPicker
