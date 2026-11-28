-- Доступные предметы силы для выбора в пустом слоте доски — по правилу
-- ванили для фильтров (unlock_results рецепта): предмет доступен, если он
-- не скрыт и либо ни один рецепт его не «открывает», либо какой-то из
-- открывающих рецептов изучен силой. Чистое правило (available) покрыто
-- юнит-тестами; кеш по силе пересчитывается лениво и сбрасывается
-- событиями исследования, у каждой силы своя версия кеша.

local items_available = {}

local lists = {}     -- имя силы -> отсортированный массив имён предметов
local versions = {}  -- имя силы -> версия кеша
local generation = 0

--- Чистое правило. `items` — имя предмета -> скрыт (false для видимого;
--- nil не ставится: такого ключа в таблице не будет); `recipes` — массив
--- {unlock, products = {имя предмета, ...}, enabled}. Возвращает
--- отсортированный массив имён доступных предметов.
function items_available.available(items, recipes)
  local opener, unlocked = {}, {}
  for _, recipe in ipairs(recipes or {}) do
    if recipe.unlock then
      for _, name in ipairs(recipe.products or {}) do
        opener[name] = true
        if recipe.enabled then unlocked[name] = true end
      end
    end
  end
  local result = {}
  for name, hidden in pairs(items or {}) do
    if not hidden and (not opener[name] or unlocked[name]) then
      result[#result + 1] = name
    end
  end
  table.sort(result)
  return result
end

--- Фильтр выбора для списка имён. `elem_filters` принимает не имена, а
--- условия по атрибутам прототипа (ItemPrototypeFilter): условие `name`
--- перечисляет разрешённые имена. Строка вместо условия даёт «Value must
--- be a dictionary in property tree at ROOT[0]», чужой ключ — «Key
--- "filter" not found», имя в ключе filter — «Unknown filter type».
function items_available.filters(names)
  return { { filter = 'name', name = names or {} } }
end

--- Сбросить кеш: одной силы или всех сил.
function items_available.invalidate(force_name)
  generation = generation + 1
  if force_name == nil then
    lists, versions = {}, {}
  else
    lists[force_name] = nil
    versions[force_name] = generation
  end
end

--- Версия кеша силы: меняется после каждого сброса.
function items_available.version(force)
  local name = force.name
  if versions[name] == nil then
    versions[name] = generation
  end
  return versions[name]
end

--- Имена доступных предметов силы (кеш).
function items_available.of(force)
  local name = force.name
  local cached = lists[name]
  if cached then
    return cached
  end
  local items, recipes = {}, {}
  for item_name, prototype in pairs(prototypes.item) do
    -- false, not nil: a nil value would leave the key out of the table.
    items[item_name] = prototype.hidden and true or false
  end
  for recipe_name, prototype in pairs(prototypes.recipe) do
    if prototype.unlock_results then
      local products = {}
      for _, product in ipairs(prototype.products or {}) do
        if product.type == 'item' and product.name then
          products[#products + 1] = product.name
        end
      end
      if #products > 0 then
        local recipe = force.recipes[recipe_name]
        recipes[#recipes + 1] = {
          unlock = true, products = products,
          enabled = recipe ~= nil and recipe.enabled or false,
        }
      end
    end
  end
  local available = items_available.available(items, recipes)
  cached = items_available.filters(available)
  lists[name] = cached
  return cached
end

return items_available
