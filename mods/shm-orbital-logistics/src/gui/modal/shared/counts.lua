-- Count captions of the filter board: an item minimum as the game shows
-- request counts — a short SI suffix for thousands, one decimal below a
-- hundred. The suffixes are the game's own and are not translated.
-- Pure function, no game access.

local counts = {}

local SUFFIXES = { '', 'k', 'M', 'G', 'T' }
local STEP = 1000

--- Короткая запись целого неотрицительного числа: 999, 1.0k, 12.3k, 123k,
--- 1.0M.
function counts.format(value)
  local number = math.floor(tonumber(value) or 0)
  if number < 0 then
    number = 0
  end
  local index = 1
  while number >= STEP and index < #SUFFIXES do
    number = number / STEP
    index = index + 1
  end
  local suffix = SUFFIXES[index]
  if index == 1 or number >= 100 then
    return string.format('%d', math.floor(number)) .. suffix
  end
  return string.format('%.1f', number) .. suffix
end

--- Положение ползунка окна количества — целые стопки: ближайшее число
--- стопок, не больше `notches` - 1 (десять делений: 0–9 стопок).
function counts.stacks(value, stack, notches)
  local size = tonumber(stack) or 1
  if size < 1 then
    size = 1
  end
  local number = tonumber(value) or 0
  if number < 0 then
    number = 0
  end
  return math.min((tonumber(notches) or 10) - 1, math.floor(number / size + 0.5))
end

return counts
