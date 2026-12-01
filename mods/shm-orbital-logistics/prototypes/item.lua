local ANY_QUALITY = '*'
local NORMAL_QUALITY = 'normal'

local item = {}

item.ANY_QUALITY = ANY_QUALITY
item.NORMAL_QUALITY = NORMAL_QUALITY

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
  return entry and entry.quality or NORMAL_QUALITY
end

function item.key_of(entry)
  return item.key(entry.name, item.quality_of(entry))
end

return item
