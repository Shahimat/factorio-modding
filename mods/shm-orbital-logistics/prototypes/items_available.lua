local items_available = {}

local lists = {}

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

function items_available.filters(names)
  return { { filter = 'name', name = names or {} } }
end

function items_available.invalidate(force_name)
  local versions = storage.item_catalog_versions or { sequence = 0, all = 0, forces = {} }
  storage.item_catalog_versions = versions
  versions.sequence = versions.sequence + 1
  if force_name == nil then
    lists = {}
    versions.forces = {}
    versions.all = versions.sequence
  else
    lists[force_name] = nil
    versions.forces[force_name] = versions.sequence
  end
end

function items_available.version(force)
  local versions = storage.item_catalog_versions
  return versions and (versions.forces[force.name] or versions.all) or 0
end

function items_available.of(force)
  local name = force.name
  local cached = lists[name]
  if cached then
    return cached
  end
  local items, recipes = {}, {}
  for item_name, prototype in pairs(prototypes.item) do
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
