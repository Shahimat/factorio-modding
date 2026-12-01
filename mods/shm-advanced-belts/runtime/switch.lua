local names = require('logic.setting-names')
local variants = require('logic.variants')

local switch = {}

switch.WINDOW = 'shm_advanced_belts_full_stack_window'
switch.SWITCH = 'shm_advanced_belts_full_stack_switch'

local PIPE_OFFSET = 1 / 32

local function default_waiting()
  return settings.startup[names.FULL_STACK_DEFAULT].value
end

function switch.is_waiting(name)
  return variants.is_waiting(name, default_waiting())
end

local function is_loader_type(entity_type)
  return entity_type == 'loader' or entity_type == 'loader-1x1'
end

function switch.is_family(name)
  local base = variants.base_name(name)
  return prototypes.entity[base] ~= nil and prototypes.entity[variants.alt_name(base)] ~= nil
end

local function is_ghost(entity)
  return entity.type == 'entity-ghost'
end

function switch.inner_name(entity)
  return is_ghost(entity) and entity.ghost_name or entity.name
end

function switch.is_switchable(entity)
  if not (entity and entity.valid) then
    return false
  end
  local entity_type = is_ghost(entity) and entity.ghost_type or entity.type
  return is_loader_type(entity_type) and switch.is_family(switch.inner_name(entity))
end

local function capture(entity)
  local ghost = is_ghost(entity)
  local filters = {}
  for i = 1, entity.filter_slot_count do
    filters[i] = entity.get_filter(i)
  end
  return {
    loader_type = entity.loader_type,
    filters = filters,
    filter_mode = entity.loader_filter_mode,
    stack_size_override = entity.loader_belt_stack_size_override,
    health = not ghost and entity.health or nil,
    last_user = entity.last_user,
    tags = ghost and entity.tags or nil,
  }
end

local function restore(entity, state)
  entity.loader_type = state.loader_type
  for i, filter in pairs(state.filters) do
    entity.set_filter(i, filter)
  end
  if state.filter_mode then
    entity.loader_filter_mode = state.filter_mode
  end
  entity.loader_belt_stack_size_override = state.stack_size_override
  if state.health then
    entity.health = state.health
  end
  entity.last_user = state.last_user
  if state.tags then
    entity.tags = state.tags
  end
end

function switch.find_pipe(entity)
  local pipe_name = entity.name .. variants.PIPE_SUFFIX
  if prototypes.entity[pipe_name] == nil then
    return nil
  end
  local position = entity.position
  return entity.surface.find_entity(pipe_name, { position.x, position.y + PIPE_OFFSET })
end

local function openers_of(entity)
  local openers = {}
  for _, player in pairs(game.connected_players) do
    if player.opened == entity then
      openers[#openers + 1] = player
    end
  end
  return openers
end

function switch.switch_to(entity, waiting)
  if switch.is_waiting(switch.inner_name(entity)) == waiting then
    return entity
  end
  local openers = openers_of(entity)
  local state = capture(entity)
  local ghost = is_ghost(entity)
  local pipe = not ghost and switch.find_pipe(entity) or nil
  local fluid = pipe and pipe.get_fluid(1) or nil
  local surface = entity.surface
  local name = variants.with_mode(switch.inner_name(entity), waiting, default_waiting())
  local spec = {
    name = ghost and 'entity-ghost' or name,
    inner_name = ghost and name or nil,
    position = entity.position,
    direction = entity.direction,
    quality = entity.quality,
    force = entity.force,
    type = entity.loader_type,
    fast_replace = true,
    spill = false,
    raise_built = true,
    create_build_effect_smoke = false,
  }
  if not ghost and not surface.can_fast_replace({ name = spec.name, position = spec.position, direction = spec.direction, force = spec.force }) then
    return nil
  end
  script.raise_script_destroy({ entity = entity })
  local replacement = surface.create_entity(spec)
  if not replacement then
    return nil
  end
  restore(replacement, state)
  if fluid then
    local new_pipe = switch.find_pipe(replacement)
    if new_pipe then
      new_pipe.insert_fluid(fluid)
    end
  end
  for _, player in ipairs(openers) do
    player.opened = replacement
  end
  return replacement
end

function switch.classify(entity, force)
  if not switch.is_switchable(entity) or entity.force ~= force then
    return 'ignore'
  end
  return 'switch'
end

local function announce(entity)
  local key = switch.is_waiting(switch.inner_name(entity)) and 'gui.shm-advanced-belts-message-full'
    or 'gui.shm-advanced-belts-message-instant'
  for _, player in pairs(game.connected_players) do
    if player.surface == entity.surface then
      player.create_local_flying_text({ text = { key }, position = entity.position })
    end
  end
end

local function refuse(player, key)
  player.create_local_flying_text({ text = { key }, create_at_cursor = true })
  player.play_sound({ path = 'utility/cannot_build' })
end

function switch.toggle_selected(player)
  local entity = player.selected
  if switch.classify(entity, player.force) ~= 'switch' then
    return nil
  end
  if not is_ghost(entity) and not player.can_reach_entity(entity) then
    refuse(player, 'cant-reach')
    return nil
  end
  local replacement = switch.switch_to(entity, not switch.is_waiting(switch.inner_name(entity)))
  if replacement then
    announce(replacement)
  end
  return replacement
end

function switch.paste(source, destination)
  if not (switch.is_switchable(source) and switch.is_switchable(destination)) then
    return nil
  end
  return switch.switch_to(destination, switch.is_waiting(switch.inner_name(source)))
end

function switch.refresh_gui(player, entity)
  local window = player.gui.relative[switch.WINDOW]
  if window then
    window.destroy()
  end
  if not switch.is_switchable(entity) then
    return
  end
  local frame = player.gui.relative.add({
    type = 'frame',
    name = switch.WINDOW,
    caption = { 'gui.shm-advanced-belts-caption' },
    anchor = {
      gui = defines.relative_gui_type.loader_gui,
      position = defines.relative_gui_position.right,
      ghost_mode = 'both',
    },
  })
  local inner = frame.add({ type = 'frame', style = 'inside_shallow_frame_with_padding' })
  inner.add({
    type = 'switch',
    name = switch.SWITCH,
    left_label_caption = { 'gui.shm-advanced-belts-instant' },
    right_label_caption = { 'gui.shm-advanced-belts-full' },
    switch_state = switch.is_waiting(switch.inner_name(entity)) and 'right' or 'left',
  })
end

function switch.on_built(entity)
  for _, player in ipairs(openers_of(entity)) do
    switch.refresh_gui(player, entity)
  end
end

local pending = {}

function switch.on_pre_build(player, position)
  local found = {}
  local area = { { position.x - 1, position.y - 1 }, { position.x + 1, position.y + 1 } }
  for _, ghost in pairs(player.surface.find_entities_filtered({ area = area, type = 'entity-ghost', force = player.force })) do
    if switch.is_switchable(ghost) then
      found[#found + 1] = { position = ghost.position, name = ghost.ghost_name, openers = openers_of(ghost) }
    end
  end
  pending[player.index] = found
end

function switch.on_player_built(player, entity)
  local found = pending[player.index]
  pending[player.index] = nil
  if not (found and switch.is_switchable(entity)) then
    return entity
  end
  local position = entity.position
  local base = variants.base_name(entity.name)
  for _, ghost in ipairs(found) do
    if ghost.position.x == position.x and ghost.position.y == position.y
      and ghost.name ~= entity.name and variants.base_name(ghost.name) == base then
      local replacement = switch.switch_to(entity, switch.is_waiting(ghost.name))
      if replacement then
        for _, opener in ipairs(ghost.openers) do
          if opener.valid then
            opener.opened = replacement
          end
        end
      end
      return replacement
    end
  end
  return entity
end

function switch.on_switch_changed(player, element)
  if player.opened_gui_type ~= defines.gui_type.entity then
    return nil
  end
  local entity = player.opened
  if not switch.is_switchable(entity) then
    return nil
  end
  local replacement = switch.switch_to(entity, element.switch_state == 'right')
  if replacement then
    announce(replacement)
  elseif element.valid then
    element.switch_state = switch.is_waiting(switch.inner_name(entity)) and 'right' or 'left'
  end
  return replacement
end

return switch
