local tiers = {}

local SPEED_STEPS = 256
local ITEMS_PER_SPEED = 480

function tiers.speed_field(items_per_second)
  return math.floor(items_per_second * SPEED_STEPS / ITEMS_PER_SPEED + 0.5) / SPEED_STEPS
end

function tiers.items_per_second(speed_field)
  return speed_field * ITEMS_PER_SPEED
end

tiers.TURBO = {
  belt = 'turbo-transport-belt',
  underground = 'turbo-underground-belt',
  splitter = 'turbo-splitter',
  technology = 'turbo-transport-belt',
  loader = 'aai-turbo-loader',
  loader_technology = 'aai-turbo-loader',
}

function tiers.names(key)
  local loader = 'aai-shm-' .. key .. '-loader'
  return {
    belt = 'shm-' .. key .. '-transport-belt',
    underground = 'shm-' .. key .. '-underground-belt',
    splitter = 'shm-' .. key .. '-splitter',
    technology = 'shm-' .. key .. '-transport-belt',
    loader_tier = 'shm-' .. key,
    loader = loader,
    loader_technology = loader,
  }
end

local function deepcopy(value)
  if type(value) ~= 'table' then
    return value
  end
  local copy = {}
  for k, v in pairs(value) do
    copy[k] = deepcopy(v)
  end
  return copy
end
tiers.deepcopy = deepcopy

local function is_list(value)
  return type(value) == 'table' and (#value > 0 or next(value) == nil)
end

local function merge_into(target, patch)
  for k, v in pairs(patch) do
    if type(v) == 'table' and not is_list(v) and type(target[k]) == 'table' and not is_list(target[k]) then
      merge_into(target[k], v)
    else
      target[k] = deepcopy(v)
    end
  end
  return target
end
tiers.merge_into = merge_into

function tiers.merge(defaults, player, overrides)
  local result = {}
  for i, tier in ipairs(defaults) do
    local config = deepcopy(tier)
    config.enabled = true
    local from_player = player[tier.key] or {}
    for _, field in ipairs({ 'enabled', 'speed', 'underground' }) do
      if from_player[field] ~= nil then
        config[field] = from_player[field]
      end
    end
    merge_into(config, overrides[tier.key] or {})
    result[i] = config
  end
  return result
end

local function append(list, values)
  for _, value in ipairs(values) do
    local seen = false
    for _, existing in ipairs(list) do
      if existing == value then
        seen = true
      end
    end
    if not seen then
      list[#list + 1] = value
    end
  end
  return list
end

function tiers.resolve(configs, turbo_packs)
  local enabled = {}
  local packs = deepcopy(turbo_packs)
  for _, config in ipairs(configs) do
    if config.pack then
      append(packs, { config.pack })
    end
    if config.enabled then
      local entry = deepcopy(config)
      entry.names = tiers.names(config.key)
      entry.packs = deepcopy(config.technology and config.technology.packs or packs)
      enabled[#enabled + 1] = entry
    end
  end
  for i, entry in ipairs(enabled) do
    entry.previous = i > 1 and enabled[i - 1].names or tiers.TURBO
    entry.next = enabled[i + 1] and enabled[i + 1].names or nil
  end
  return enabled
end

function tiers.ingredients(recipe, previous_item)
  local result = {}
  if (recipe.previous or 0) > 0 then
    result[1] = { type = 'item', name = previous_item, amount = recipe.previous }
  end
  for _, ingredient in ipairs(recipe.ingredients or {}) do
    result[#result + 1] = deepcopy(ingredient)
  end
  return result
end

function tiers.prerequisites(entry)
  return append({ entry.previous.technology }, entry.technology.prerequisites or {})
end

function tiers.color01(color)
  return { r = (color[1] or color.r) / 255, g = (color[2] or color.g) / 255, b = (color[3] or color.b) / 255 }
end

return tiers
