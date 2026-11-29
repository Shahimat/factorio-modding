-- Clean place picker widget: chosen places as icons (click removes) and a
-- "+" button with the game's standard chooser with search. Under the planet
-- pipette (Q over a route stop or a picker planet puts the hidden item
-- "planet icon" into the player's hand, shared/pipette.lua) a left click on
-- the "+" or on a chosen planet pastes or replaces the planet. No domain
-- knowledge: the selection arrives in props, every change is emitted to the
-- owner as {selected = names} and shows once the owner passes the new
-- selection back. `single` allows one place.
--
-- Engine corners worked around here: resetting a choose-elem-button value is
-- not supported as a property reset, so the "+" button's creation-time
-- `space-location` key (or its name via the bump counter) is changed to
-- recreate it empty after each pick.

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
      -- The multi "+" button keeps its picked value natively; recreating it
      -- by name clears the choice for the next pick.
      ctx:set('bump', ctx:get('bump') + 1)
      ctx:emit('changed', { selected = selected })
    end,
    press = function(ctx, event)
      -- The "+" under the planet pipette (the hidden item "planet icon" in
      -- the player's hand, shared/pipette.lua): the action is invoked at the
      -- press of the button by events/on_filter_press.lua, before the game
      -- handles the click. The planet of the hand joins the selection, and
      -- the "+" is recreated at once: the release lands on no
      -- choose-elem-button, so the game's chooser never opens. The hand
      -- keeps the planet, like the pipette of the game after placing one.
      -- Only a known space location is pasted.
      if event.button == defines.mouse_button_type.right then
        return
      end
      local name = pipette.planet(game.get_player(ctx.player_index))
      if not name then
        return
      end
      -- Under the pipette the "+" is always recreated: the release of the
      -- button then lands on no choose-elem-button and the game's chooser
      -- does not open, whether or not the name is a known space location.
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
      -- Under the planet pipette a click on a planet replaces it with the
      -- planet of the hand (a known space location only); a planet already
      -- chosen just goes away.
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
    -- A plain copy of the prop: tags handed to the game must be plain tables.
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
      -- The bump in the name recreates the button empty after every pick
      -- and after a paste from the pipette (closing the game's chooser).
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
