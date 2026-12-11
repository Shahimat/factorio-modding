local constants = require('src.gui.modal.shared.constants')
local item = require('prototypes.item')

local pipette = {}

local KEEP_TICKS = 10
local PLAYER_INVENTORIES = { 'character_main', 'character_trash', 'character_guns', 'character_armor' }

local pending = {}
local owned = {}
local bound = {}
local dev_forced = {}

local function starts_with(name, prefix)
  return string.sub(name, 1, #prefix) == prefix
end

local function id_name(value)
  if type(value) == 'string' then
    return value
  end
  return value and value.name or nil
end

local function ghost_pair(ghost)
  local name = ghost and id_name(ghost.name) or nil
  if not name then
    return nil
  end
  return name, id_name(ghost.quality) or item.NORMAL_QUALITY
end

local function stack_pair(stack)
  if not (stack and stack.valid_for_read) then
    return nil
  end
  return stack.name, stack.quality.name
end

function pipette.ghost_of(player)
  return ghost_pair(player and player.cursor_ghost or nil)
end

function pipette.is_proxy(name)
  if type(name) ~= 'string' then
    return false
  end
  return starts_with(name, constants.PIPETTE_ITEM) or starts_with(name, constants.PIPETTE_MOON)
    or starts_with(name, constants.PIPETTE_GENERIC)
end

function pipette.planet_of(name, player_index)
  if type(name) ~= 'string' then
    return nil
  end
  local record = bound[player_index or -1]
  if starts_with(name, constants.PIPETTE_MOON) or starts_with(name, constants.PIPETTE_GENERIC) then
    return record and record[name] or nil
  end
  if starts_with(name, constants.PIPETTE_ITEM) then
    return string.sub(name, #constants.PIPETTE_ITEM + 1)
  end
  return nil
end

local function pooled(player_index, prefix, count, planet)
  local record = bound[player_index]
  if not record then
    record = {}
    bound[player_index] = record
  end
  for index = 1, count do
    local name = prefix .. index
    if record[name] == nil or record[name] == planet then
      record[name] = planet
      return name
    end
  end
  return nil
end

function pipette.proxy_for(player_index, planet)
  local own = constants.PIPETTE_ITEM .. planet
  if prototypes.item[own] then
    return own
  end
  if not prototypes.space_location[planet] then
    return nil
  end
  if game.planets[planet] then
    return pooled(player_index, constants.PIPETTE_GENERIC, constants.PIPETTE_GENERICS, planet)
  end
  return pooled(player_index, constants.PIPETTE_MOON, constants.PIPETTE_MOONS, planet)
end

function pipette.planet(player)
  local forced = dev_forced[player.index]
  local stack = player.cursor_stack
  return forced or (stack and stack.valid_for_read and pipette.planet_of(stack.name, player.index) or nil)
end

local function hand_pair(player)
  local name, quality = stack_pair(player.cursor_stack)
  if not name then
    name, quality = pipette.ghost_of(player)
  end
  if not name or pipette.is_proxy(name) then
    return nil
  end
  return name, quality
end

function pipette.held_item(player)
  local name, quality = hand_pair(player)
  if not name then
    return nil
  end
  local stack = player.cursor_stack
  if (stack and stack.valid_for_read) or player.controller_type == defines.controllers.remote
    or owned[player.index] == item.key(name, quality) then
    return name, quality
  end
  return nil
end

function pipette.force(player_index, planet)
  dev_forced[player_index] = planet
end

function pipette.set_ghost(player, name, quality)
  local wanted = quality or item.NORMAL_QUALITY
  player.cursor_ghost = { type = 'item', name = name, quality = wanted }
  local got_name, got_quality = pipette.ghost_of(player)
  if got_name ~= name or got_quality ~= wanted then
    return false
  end
  owned[player.index] = item.key(name, wanted)
  return true
end

local function return_hand(player)
  local key = owned[player.index]
  local name, quality = hand_pair(player)
  if key == nil or name == nil or item.key(name, quality) ~= key then
    return false
  end
  if not player.cursor_stack.valid_for_read then
    player.cursor_ghost = nil
    return true
  end
  return player.clear_cursor() and true or false
end

function pipette.take_back(player, name, quality, converted)
  if owned[player.index] ~= item.key(name, quality or item.NORMAL_QUALITY) then
    return false
  end
  local returned = false
  if not player.cursor_stack.valid_for_read or converted then
    returned = return_hand(player)
  end
  owned[player.index] = nil
  return returned
end

local function hand_state(player)
  local name, quality = stack_pair(player.cursor_stack)
  if name then
    return 'stack ' .. name .. '|' .. quality .. ' x' .. tostring(player.cursor_stack.count)
  end
  name, quality = pipette.ghost_of(player)
  if name then
    return 'ghost ' .. name .. '|' .. quality
  end
  return 'empty'
end

local function put_item(player, request)
  local prototype = prototypes.item[request.name]
  if not prototype then
    return false
  end
  local wanted = request.quality or item.NORMAL_QUALITY
  local ok = player.pipette(prototype, wanted, true)
  local name, quality = hand_pair(player)
  if ok and name == request.name and quality == wanted then
    owned[player.index] = item.key(name, quality)
  end
  log('OL-PIPETTE pipette ' .. tostring(request.name) .. '|' .. wanted .. ' ok=' .. tostring(ok) .. ' hand='
    .. hand_state(player) .. ' tick=' .. tostring(game.tick))
  return ok
end

local function put(player, request)
  local stack = player and player.cursor_stack
  if not stack then
    return false
  end
  local wanted = request.quality or item.NORMAL_QUALITY
  if stack.valid_for_read then
    if pipette.is_proxy(request.name) then
      return stack.name == request.name
    end
    return stack.name == request.name and stack.quality.name == wanted
  end
  local name, quality = pipette.ghost_of(player)
  if name then
    return name == request.name and quality == wanted
  end
  if not player.is_cursor_empty() then
    return false
  end
  if not pipette.is_proxy(request.name) then
    return put_item(player, request)
  end
  local ok = stack.set_stack({ name = request.name, quality = request.quality, count = 1 })
  log('OL-PIPETTE set ' .. tostring(request.name) .. ' ok=' .. tostring(ok) .. ' tick=' .. tostring(game.tick))
  return ok
end

function pipette.defer(player_index, name, quality)
  local request = { name = name, quality = quality, tick = game.tick }
  pending[player_index] = request
  put(game.get_player(player_index), request)
end

function pipette.take_planet(player_index, planet)
  local proxy = pipette.proxy_for(player_index, planet)
  if not proxy then
    return false
  end
  pipette.defer(player_index, proxy)
  return true
end

function pipette.release(player)
  pending[player.index] = nil
  dev_forced[player.index] = nil
  local returned = return_hand(player)
  owned[player.index] = nil
  local name = stack_pair(player.cursor_stack)
  if name and pipette.planet_of(name, player.index) then
    player.cursor_stack.clear()
    return true
  end
  return returned
end

function pipette.sweep(player)
  local removed = 0
  for _, kind in ipairs(PLAYER_INVENTORIES) do
    local inventory = player.get_inventory(defines.inventory[kind])
    if inventory then
      for _, entry in pairs(inventory.get_contents()) do
        if pipette.is_proxy(entry.name) and item.quality_of(entry) == item.NORMAL_QUALITY then
          removed = removed + inventory.remove(entry)
        end
      end
    end
  end
  return removed
end

function pipette.on_tick()
  for player_index, request in pairs(pending) do
    if game.tick - request.tick > KEEP_TICKS or not put(game.get_player(player_index), request) then
      pending[player_index] = nil
    end
  end
  for player_index, key in pairs(owned) do
    local player = game.get_player(player_index)
    local name, quality
    if player then
      name, quality = hand_pair(player)
    end
    if not name or item.key(name, quality) ~= key then
      owned[player_index] = nil
    end
  end
end

return pipette
