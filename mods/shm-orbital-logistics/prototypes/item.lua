-- Ключ предмета: имя и качество в одной строке `name|quality`.
-- `*` — любое качество. Единый формат ключей в решателе, кеше фильтров,
-- направленном складе и деталях GUI.

local item = {}

local ANY_QUALITY = '*'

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

return item
