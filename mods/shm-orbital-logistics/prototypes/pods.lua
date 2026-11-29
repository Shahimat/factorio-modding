-- Транспорт капсул мода: настоящие cargo pods между хабами платформ —
-- создание, перенос физических стопок, назначение получателя и возврат при
-- отказе игры. Политика (кто, кому и сколько) — не здесь, её решает
-- диспетчер (prototypes/dispatcher.lua) по назначениям. Вместимость
-- получателя считается с вычетом всего груза в пути (targeted_items_deliver),
-- поэтому повторные проходы до посадки не дублируют партию. Товар не
-- пересоздаётся: переносятся те же LuaItemStack. Подтверждённые возможности
-- движка — entity engine-space-platforms (2026-11-14, 2026-11-27, 2026-11-28).

local item = require('prototypes.item')

local pods = {}

local function name_of(value)
  return type(value) == 'string' and value or value and value.name
end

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

--- Остаток хаба и груз в пути — карты «ключ предмета (имя|качество) →
--- число»: назначения считают предмет парой «имя + качество». Один проход
--- чтения на хаб; диспетчер читает только посещённых получателей и
--- выбранных поставщиков.
function pods.read(entity)
  local contents, incoming = {}, {}
  for _, stack in pairs(pods.inventory(entity).get_contents()) do
    local key = item.key(stack.name, name_of(stack.quality))
    contents[key] = (contents[key] or 0) + stack.count
  end
  local requester = pods.point(entity)
  for _, stack in pairs(requester and requester.targeted_items_deliver or {}) do
    local key = item.key(stack.name, name_of(stack.quality))
    incoming[key] = (incoming[key] or 0) + stack.count
  end
  return contents, incoming
end

--- Свободное место под предмет этого качества с резервированием общих пустых
--- слотов под весь груз в пути: get_insertable_count один его не резервирует.
function pods.capacity(entity, name, quality)
  quality = quality or item.NORMAL_QUALITY
  local inv = pods.inventory(entity)
  if not inv then
    return 0
  end
  local partial, pending = {}, {}
  for index = 1, #inv do
    local stack = inv[index]
    if stack.valid_for_read then
      local key = item.key(stack.name, name_of(stack.quality))
      partial[key] = (partial[key] or 0) + math.max(0, stack.prototype.stack_size - stack.count)
    end
  end
  local requester = pods.point(entity)
  for _, stack in pairs(requester and requester.targeted_items_deliver or {}) do
    local key = item.key(stack.name, name_of(stack.quality))
    pending[key] = (pending[key] or 0) + stack.count
  end
  local reserved = 0
  for key, amount in pairs(pending) do
    local item_name = string.match(key, '^(.*)|')
    local size = prototypes.item[item_name].stack_size
    reserved = reserved + math.ceil(math.max(0, amount - (partial[key] or 0)) / size)
  end
  local key, size = item.key(name, quality), prototypes.item[name].stack_size
  local space = math.max(0, (partial[key] or 0) - (pending[key] or 0))
    + math.max(0, inv.count_empty_stacks() - reserved) * size
  return math.min(space, inv.get_insertable_count{ name = name, quality = quality })
end

--- Одна капсула: создаётся на отправителе, принимает до `amount` предметов
--- этого качества физическими стопками и назначается получателю (хаб или
--- площадка). Количество ограничено остатком отправителя, местом
--- получателя и вместимостью капсулы. Возвращает перенесённое число; 0 —
--- капсула не создалась (люки заняты), не хватило товара или места, либо
--- игра отказала в назначении. При отказе те же стопки возвращаются
--- отправителю; капсула, которую не удалось разгрузить, ждёт следующего
--- прохода (settle_pending) и не уничтожается с грузом.
function pods.send(source, destination, name, quality, amount, budget)
  quality = quality or item.NORMAL_QUALITY
  if amount < 1 or not (source.valid and destination.valid) then
    return 0
  end
  if budget and budget.left <= 0 then
    return 0
  end
  local size = prototypes.item[name].stack_size
  amount = math.min(amount, pods.inventory(source).get_item_count{ name = name, quality = quality },
    pods.capacity(destination, name, quality))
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
    -- No compensation items: return the same physical stacks on a rejected
    -- launch. Never destroy a loaded pod.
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
  if budget then
    budget.left = budget.left - 1
  end
  return moved
end

--- Капсулы, которым игра отказала в назначении: груз возвращается
--- отправителю, пустая капсула снимается.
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
