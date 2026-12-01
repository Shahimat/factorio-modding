local variants = require('logic.variants')

local switch = {}

switch.WINDOW = 'shm_full_hand_window'
switch.SWITCH = 'shm_full_hand_switch'

function switch.present_names()
  local names = {}
  for _, name in ipairs(variants.all_names()) do
    if prototypes.entity[name] then
      names[#names + 1] = name
    end
  end
  return names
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
  local ghost = is_ghost(entity)
  if (ghost and entity.ghost_type or entity.type) ~= 'inserter' then
    return false
  end
  local other = variants.toggled(switch.inner_name(entity))
  return other ~= nil and prototypes.entity[other] ~= nil
end

function switch.is_waiting(entity)
  return variants.is_waiting(switch.inner_name(entity))
end

local function capture_stack(stack)
  if not stack.valid_for_read then
    return nil
  end
  return {
    name = stack.name,
    count = stack.count,
    quality = stack.quality.name,
    spoil_percent = stack.spoil_percent,
  }
end

local function capture(entity)
  local ghost = is_ghost(entity)
  local filters = {}
  for i = 1, entity.filter_slot_count do
    filters[i] = entity.get_filter(i)
  end
  return {
    pickup_position = entity.pickup_position,
    drop_position = entity.drop_position,
    held = not ghost and capture_stack(entity.held_stack) or nil,
    health = not ghost and entity.health or nil,
    tags = ghost and entity.tags or nil,
    insert_plan = ghost and entity.insert_plan or nil,
    last_user = entity.last_user,
    use_filters = entity.use_filters,
    filter_mode = entity.inserter_filter_mode,
    filters = filters,
    spoil_priority = entity.inserter_spoil_priority,
    stack_size_override = entity.inserter_stack_size_override,
    pickup_from_left_lane = entity.pickup_from_left_lane,
    pickup_from_right_lane = entity.pickup_from_right_lane,
  }
end

local function restore(entity, state)
  local prototype = is_ghost(entity) and entity.ghost_prototype or entity.prototype
  if prototype.allow_custom_vectors then
    entity.pickup_position = state.pickup_position
    entity.drop_position = state.drop_position
  end
  if state.held and not entity.held_stack.valid_for_read then
    entity.held_stack.set_stack(state.held)
  end
  if state.health then
    entity.health = state.health
  end
  if state.tags then
    entity.tags = state.tags
  end
  if state.insert_plan then
    entity.insert_plan = state.insert_plan
  end
  entity.last_user = state.last_user
  entity.use_filters = state.use_filters
  if state.filter_mode then
    entity.inserter_filter_mode = state.filter_mode
  end
  for i, filter in pairs(state.filters) do
    entity.set_filter(i, filter)
  end
  entity.inserter_spoil_priority = state.spoil_priority
  entity.inserter_stack_size_override = state.stack_size_override
  entity.pickup_from_left_lane = state.pickup_from_left_lane
  entity.pickup_from_right_lane = state.pickup_from_right_lane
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
  if switch.is_waiting(entity) == waiting then
    return entity
  end
  local openers = openers_of(entity)
  local state = capture(entity)
  local name = variants.with_mode(switch.inner_name(entity), waiting)
  local ghost = is_ghost(entity)
  local replacement = entity.surface.create_entity({
    name = ghost and 'entity-ghost' or name,
    inner_name = ghost and name or nil,
    position = entity.position,
    direction = entity.direction,
    mirror = entity.mirroring,
    quality = entity.quality,
    force = entity.force,
    fast_replace = true,
    spill = false,
    raise_built = true,
    create_build_effect_smoke = false,
  })
  if not replacement then
    return nil
  end
  restore(replacement, state)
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
  local key = switch.is_waiting(entity) and 'gui.shm-full-hand-message-full'
    or 'gui.shm-full-hand-message-instant'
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
  local replacement = switch.switch_to(entity, not switch.is_waiting(entity))
  if replacement then
    announce(replacement)
  end
  return replacement
end

function switch.paste(source, destination)
  if not (switch.is_switchable(source) and switch.is_switchable(destination)) then
    return nil
  end
  return switch.switch_to(destination, switch.is_waiting(source))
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
    caption = { 'gui.shm-full-hand-caption' },
    anchor = {
      gui = defines.relative_gui_type.inserter_gui,
      position = defines.relative_gui_position.right,
      names = switch.present_names(),
      ghost_mode = 'both',
    },
  })
  local inner = frame.add({ type = 'frame', style = 'inside_shallow_frame_with_padding' })
  inner.add({
    type = 'switch',
    name = switch.SWITCH,
    left_label_caption = { 'gui.shm-full-hand-instant' },
    right_label_caption = { 'gui.shm-full-hand-full' },
    switch_state = switch.is_waiting(entity) and 'right' or 'left',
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
  local area = { { position.x - 0.5, position.y - 0.5 }, { position.x + 0.5, position.y + 0.5 } }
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
  for _, ghost in ipairs(found) do
    if ghost.position.x == position.x and ghost.position.y == position.y
      and variants.toggled(entity.name) == ghost.name then
      local replacement = switch.switch_to(entity, variants.is_waiting(ghost.name))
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
    element.switch_state = switch.is_waiting(entity) and 'right' or 'left'
  end
  return replacement
end

return switch
