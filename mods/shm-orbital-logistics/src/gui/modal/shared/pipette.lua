local constants = require('src.gui.modal.shared.constants')
local item = require('prototypes.item')

local pipette = {}

local KEEP_TICKS = 10
local PLAYER_INVENTORIES = { 'character_main', 'character_trash', 'character_guns', 'character_armor' }

local pending = {}
local held = {}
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

function pipette.force(player_index, planet)
  dev_forced[player_index] = planet
end

function pipette.held_item(player)
  local stack = player.cursor_stack
  if stack and stack.valid_for_read then
    if pipette.is_proxy(stack.name) then
      return nil
    end
    return stack.name, stack.quality.name
  end
  local name, quality = ghost_pair(player.cursor_ghost)
  if not name or pipette.is_proxy(name) then
    return nil
  end
  if player.controller_type ~= defines.controllers.remote and held[player.index] ~= item.key(name, quality) then
    return nil
  end
  return name, quality
end

local function put_ghost(player, request)
  local name, quality = ghost_pair(player.cursor_ghost)
  local wanted = request.quality or item.NORMAL_QUALITY
  if name then
    return name == request.name and quality == wanted
  end
  local prototype = prototypes.item[request.name]
  if not prototype or not player.is_cursor_empty() then
    return false
  end
  local ok = player.pipette(prototype, wanted, true)
  log('OL-PIPETTE ghost ' .. tostring(request.name) .. ' ok=' .. tostring(ok) .. ' tick=' .. tostring(game.tick))
  if ok then
    held[player.index] = item.key(request.name, wanted)
  end
  return ok
end

local function put(player, request)
  local stack = player and player.cursor_stack
  if not stack then
    return false
  end
  if stack.valid_for_read then
    return stack.name == request.name
  end
  if player.controller_type == defines.controllers.remote and not pipette.is_proxy(request.name) then
    return put_ghost(player, request)
  end
  if not player.is_cursor_empty() then
    return false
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
  local key = held[player.index]
  local name, quality
  if key then
    name, quality = ghost_pair(player.cursor_ghost)
  end
  held[player.index] = nil
  if key and name and item.key(name, quality) == key then
    player.cursor_ghost = nil
    return true
  end
  local stack = player.cursor_stack
  if stack and stack.valid_for_read and pipette.planet_of(stack.name, player.index) then
    stack.clear()
    return true
  end
  return false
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
  for player_index, key in pairs(held) do
    local player = game.get_player(player_index)
    local name, quality
    if player then
      name, quality = ghost_pair(player.cursor_ghost)
    end
    if not name or item.key(name, quality) ~= key then
      held[player_index] = nil
    end
  end
end

return pipette
