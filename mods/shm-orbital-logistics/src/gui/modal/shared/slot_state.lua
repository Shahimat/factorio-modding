local slot_state = {}

slot_state.INACTIVE = 'inactive'
slot_state.NORMAL = 'normal'
slot_state.TRANSIT = 'transit'
slot_state.SHORT = 'short'

slot_state.DIM_COLOR = { 0.5, 0.5, 0.5 }

slot_state.STYLE = {
  inactive = 'slot_button',
  normal = 'slot_button',
  transit = 'yellow_slot_button',
  short = 'red_slot_button',
}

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
