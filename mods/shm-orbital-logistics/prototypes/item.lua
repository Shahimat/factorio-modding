-- Ключ предмета: имя и качество в одной строке `name|quality`.
-- `*` — любое качество. Единый формат ключей в решателе, кеше фильтров,
-- направленном складе и деталях GUI. Назначения v2 считают предмет парой
-- «имя + качество» (решение владельца 2026-11-29): остаток, груз в пути,
-- недостача и принадлежность назначению идут по такому ключу; записи без
-- поля quality — обычное качество.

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

--- Качество записи предмета: обычное у записей без поля (старые сохранения).
function item.quality_of(entry)
  return entry and entry.quality or NORMAL_QUALITY
end

--- Ключ пары «имя + качество» записи предмета.
function item.key_of(entry)
  return item.key(entry.name, item.quality_of(entry))
end

return item
