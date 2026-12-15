local ANY_QUALITY = '*'
local NORMAL_QUALITY = 'normal'
local MAX_LOGISTIC_MIN = 2147483647

local item = {}

item.ANY_QUALITY = ANY_QUALITY
item.NORMAL_QUALITY = NORMAL_QUALITY
item.MAX_LOGISTIC_MIN = MAX_LOGISTIC_MIN

function item.key(name, quality)
  return name .. '|' .. (quality or ANY_QUALITY)
end

function item.split(key)
  local name, quality = string.match(key, '^(.*)|([^|]*)$')
  if quality == ANY_QUALITY then
    quality = nil
  end
  return name, quality
end

function item.quality_of(entry)
  local quality = entry and entry.quality
  if quality and type(quality) ~= 'string' then return quality.name end
  return quality or NORMAL_QUALITY
end

function item.key_of(entry)
  return item.key(entry.name, item.quality_of(entry))
end

function item.count_into(counts, entries)
  for _, entry in pairs(entries or {}) do
    local key = item.key_of(entry)
    counts[key] = (counts[key] or 0) + entry.count
  end
  return counts
end

return item
