local item = require('prototypes.item')
local planet_supply = require('prototypes.planet_supply')

local pods = {}

function pods.inventory(entity)
  if not (entity and entity.valid) then
    return nil
  end
  return entity.get_inventory(entity.type == 'cargo-landing-pad'
    and defines.inventory.cargo_landing_pad_main or defines.inventory.hub_main)
end

function pods.point(entity)
  if not (entity and entity.valid) then
    return nil
  end
  return entity.get_logistic_point(entity.type == 'cargo-landing-pad'
    and defines.logistic_member_index.cargo_landing_pad_requester or defines.logistic_member_index.space_platform_hub_requester)
end

function pods.contents(entity)
  return item.count_into({}, pods.inventory(entity).get_contents())
end

function pods.station_incoming(entity)
  local requester = pods.point(entity)
  return requester and item.count_into({}, requester.targeted_items_deliver) or {}
end

function pods.incoming(entity, cache)
  local counts = pods.station_incoming(entity)
  if entity.type == 'space-platform-hub' then
    local platform = entity.surface.platform
    local location = platform and platform.space_location
    if location then planet_supply.add_loading(counts, platform, location.name, cache or {}) end
  end
  return counts
end

function pods.read(entity, cache)
  return pods.contents(entity), pods.incoming(entity, cache)
end

local function dedicated_space(inv)
  local space = {}
  local limit = inv.supports_bar() and inv.get_bar() - 1 or #inv
  local filtered = inv.is_filtered()
  for index = 1, limit do
    local stack = inv[index]
    if stack.valid_for_read then
      local key = item.key_of(stack)
      space[key] = (space[key] or 0) + math.max(0, stack.prototype.stack_size - stack.count)
    elseif filtered then
      local filter = inv.get_filter(index)
      if type(filter) == 'string' then filter = { name = filter, quality = item.NORMAL_QUALITY } end
      if filter and filter.name and filter.quality and (filter.comparator or '=') == '=' then
        local key = item.key_of(filter)
        space[key] = (space[key] or 0) + prototypes.item[filter.name].stack_size
      end
    end
  end
  return space
end

function pods.capacity(entity, name, quality, pending)
  quality = quality or item.NORMAL_QUALITY
  local inv = pods.inventory(entity)
  if not inv then return 0 end
  pending = pending or pods.incoming(entity)
  local key = item.key(name, quality)
  local own = pending[key] or 0
  local insertable = inv.get_insertable_count{ name = name, quality = quality }
  if insertable <= own then return 0 end
  local first = next(pending)
  if not first or (first == key and not next(pending, first)) then return insertable - own end

  local dedicated = dedicated_space(inv)
  local other_slots = 0
  for other, amount in pairs(pending) do
    local remaining = amount - (dedicated[other] or 0)
    if other ~= key and remaining > 0 then
      local other_name = item.split(other)
      other_slots = other_slots + math.ceil(remaining / prototypes.item[other_name].stack_size)
    end
  end
  local room = math.max(dedicated[key] or 0, insertable - other_slots * prototypes.item[name].stack_size)
  return math.max(0, math.min(insertable, room) - own)
end

function pods.send(source, destination, name, quality, amount, pending)
  quality = quality or item.NORMAL_QUALITY
  if amount < 1 or not (source.valid and destination.valid) then
    return 0
  end
  local size = prototypes.item[name].stack_size
  amount = math.min(amount, pods.inventory(source).get_item_count{ name = name, quality = quality },
    pods.capacity(destination, name, quality, pending))
  if amount < 1 then
    return 0
  end
  local pod = source.create_cargo_pod()
  if not pod then
    return 0
  end
  local cargo, origin = pod.get_inventory(defines.inventory.cargo_unit), pods.inventory(source)
  amount = math.min(amount, #cargo * size)
  local moved, slot = 0, 1
  for index = 1, #origin do
    local stack = origin[index]
    if stack.valid_for_read and stack.name == name and stack.quality.name == quality then
      while slot <= #cargo and moved < amount and stack.valid_for_read do
        local before = stack.count
        cargo[slot].transfer_stack(stack, amount - moved)
        moved = moved + before - (stack.valid_for_read and stack.count or 0)
        if moved >= amount then
          break
        end
        slot = slot + 1
      end
    end
    if moved >= amount or slot > #cargo then
      break
    end
  end
  if moved == 0 then
    pod.destroy()
    return 0
  end
  local ok, message = pcall(function()
    pod.cargo_pod_destination = {
      type = defines.cargo_destination.station, station = destination, transform_launch_products = false,
    }
  end)
  if not ok then
    origin.transfer_from_inventory(cargo)
    if cargo.is_empty() then
      pod.destroy()
    else
      storage.pods_pending = storage.pods_pending or {}
      storage.pods_pending[#storage.pods_pending + 1] = { pod = pod, source = source }
    end
    log('Orbital Logistics: cargo destination rejected: ' .. tostring(message))
    return 0
  end
  return moved
end

function pods.settle_pending()
  for index = #(storage.pods_pending or {}), 1, -1 do
    local pending = storage.pods_pending[index]
    if pending.pod.valid and pending.source.valid and pending.pod.cargo_pod_state == 'awaiting_launch' then
      local cargo = pending.pod.get_inventory(defines.inventory.cargo_unit)
      pods.inventory(pending.source).transfer_from_inventory(cargo)
      if cargo.is_empty() then
        pending.pod.destroy()
      end
    end
    if not pending.pod.valid then
      table.remove(storage.pods_pending, index)
    end
  end
end

return pods
