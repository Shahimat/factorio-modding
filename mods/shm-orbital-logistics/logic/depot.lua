-- Политика направленного склада. Настройки принадлежат целому блоку;
-- item/quality здесь — только ключ общего физического инвентаря.
local tags = require('logic.tags')
local own = require('logic.own_section')
local model = {}

function model.amount(value, multiplier)
  return math.floor((value or 0) * (multiplier or 1) + 0.5)
end

function model.missing(target, on_hand, incoming)
  return math.max(0, (target or 0) - (on_hand or 0) - (incoming or 0))
end

function model.matches(filter, name, quality, levels)
  local item, wanted = own.split(filter.key)
  if item ~= name then return false end
  if not wanted then return true end
  local comparator = filter.comparator or '='
  if comparator == '=' then return wanted == quality end
  local a, b = levels[quality], levels[wanted]
  if a == nil or b == nil then return false end
  if comparator == '>' then return a > b end
  if comparator == '<' then return a < b end
  if comparator == '≥' or comparator == '>=' then return a >= b end
  if comparator == '≤' or comparator == '<=' then return a <= b end
  if comparator == '≠' or comparator == '!=' then return a ~= b end
  return false
end

function model.keys(filter, levels)
  local result = {}
  local name = own.split(filter.key)
  for quality in pairs(levels) do
    if model.matches(filter, name, quality, levels) then
      result[#result + 1] = own.key(name, quality)
    end
  end
  table.sort(result)
  return result
end

function model.build(sections, location, levels)
  local policies, conflicts, foreign = {}, {}, {}
  for _, section in ipairs(sections) do
    local tag = section.tag
    if section.active and tag and tag.kind == 'depot' and tag.direction then
      for _, filter in ipairs(section.filters) do
        local keys = model.keys(filter, levels)
        for _, key in ipairs(keys) do
          local p = policies[key]
          if not p then
            p = { direction = tag.direction, proxy = tag.proxy == true, target = 0,
              protected = 0, working = false }
            policies[key] = p
          elseif p.direction ~= tag.direction or p.proxy ~= (tag.proxy == true) then
            conflicts[key] = 'incompatible-policy'
          end
          -- Positive native requests are exact quality. Keep range/max
          -- semantics in the original native predicate, not per-quality caps.
          if #keys > 1 and (filter.min or 0) > 0 then
            conflicts[key] = 'unsupported-filter'
          end
          local amount = model.amount(filter.min, section.multiplier)
          p.target = p.target + amount
          if tags.depot_active_at(tag, location) then
            p.working = true
          else
            p.protected = p.protected + amount
          end
        end
      end
    end
  end
  for _, section in ipairs(sections) do
    local tag = section.tag
    if section.active and not (tag and tag.kind == 'depot' and tag.direction) then
      for _, filter in ipairs(section.filters) do
        for _, key in ipairs(model.keys(filter, levels)) do
          if policies[key] then
            conflicts[key], foreign[key] = 'overlapping-request', true
          end
        end
      end
    end
  end
  for key, p in pairs(policies) do
    p.conflict = conflicts[key]
    -- A new all0 must not widen an unrelated active quantitative request.
    p.guard = not foreign[key]
  end
  return policies, conflicts
end

-- Доступный остаток донора. Свой запас и груз вне назначения защищены
-- количественно; склад не снабжает другой склад тем же предметом.
function model.provider_available(sections, location, name, quality, stock, levels)
  local protected, blocked = 0, false
  for _, section in ipairs(sections) do
    if section.active then
      for _, filter in ipairs(section.filters) do
        if model.matches(filter, name, quality, levels) then
          local tag = section.tag
          if tag and tag.kind == 'depot' then return 0 end
          if tag and (tag.kind == 'reserve' or (tag.kind == 'cargo' and not tags.cargo_open_at(tag, location))) then
            protected = protected + model.amount(filter.min, section.multiplier)
          elseif not (tag and tag.kind == 'cargo' and tag.dests) then
            local from = filter.request_from or 'planet'
            if from == 'platforms' or from == 'all' then blocked = true end
          end
        end
      end
    end
  end
  return blocked and 0 or math.max(0, stock - protected)
end

function model.cargo_available(sections, location, name, quality, levels)
  for _, section in ipairs(sections) do
    if section.active then
      for _, filter in ipairs(section.filters) do
        if model.matches(filter, name, quality, levels) then
          local tag = section.tag
          if tag and tag.kind == 'cargo' and tag.dests and tags.cargo_open_at(tag, location) then return true end
          if not tag and filter.import_from and filter.import_from ~= location
            and (filter.request_from == nil or filter.request_from == 'planet') then return true end
        end
      end
    end
  end
  return false
end

function model.has_depot(sections, name, quality, levels)
  for _, section in ipairs(sections) do
    if section.active and section.tag and section.tag.kind == 'depot' then
      for _, filter in ipairs(section.filters) do
        if model.matches(filter, name, quality, levels) then return true end
      end
    end
  end
  return false
end

return model
