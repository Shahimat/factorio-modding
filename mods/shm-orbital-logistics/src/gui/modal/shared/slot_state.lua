-- Состояние слота доски — как у слота запроса в окне хаба: неактивен —
-- платформа в полёте, стоит не там, где назначение принимает предмет, или
-- блок выключен (иконка приглушена, как у выключенной секции хаба);
-- заполнен — обычный слот; груз в пути — активный (обведён); не хватает до
-- минимума и ничего в пути — красный, только там, где назначение может
-- принять предмет сейчас. Решение владельца 2026-11-28 и 2026-11-29. Чистая
-- функция: остаток и груз в пути — обычного качества.

local slot_state = {}

slot_state.INACTIVE = 'inactive'
slot_state.NORMAL = 'normal'
slot_state.TRANSIT = 'transit'
slot_state.SHORT = 'short'

--- Приглушение неактивного слота: число минимума серым (иконку приглушает
--- игра у выключенного элемента).
slot_state.DIM_COLOR = { 0.5, 0.5, 0.5 }

--- Стиль слота для состояния: ванильные стили семейства slot_button.
slot_state.STYLE = {
  inactive = 'slot_button',
  normal = 'slot_button',
  transit = 'yellow_slot_button',
  short = 'red_slot_button',
}

--- `stored` и `incoming` — остаток обычного качества и груз в пути,
--- `min` — минимум слота, `accepts` — назначение может принять предмет на
--- этом месте и блок включён.
function slot_state.of(stored, incoming, min, accepts)
  if accepts ~= true then
    return slot_state.INACTIVE
  end
  local have, on_the_way, want = stored or 0, incoming or 0, min or 0
  if have < want and on_the_way <= 0 then
    return slot_state.SHORT
  end
  if on_the_way > 0 then
    return slot_state.TRANSIT
  end
  return slot_state.NORMAL
end

return slot_state
