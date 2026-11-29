local slot_state = require('src.gui.modal.shared.slot_state')

describe('the state of a board slot', function()
  it('is normal when the stock meets the minimum', function()
    assert_eq(slot_state.NORMAL, slot_state.of(100, 0, 100, true))
    assert_eq(slot_state.NORMAL, slot_state.of(150, 0, 100, true))
    -- A minimum of 0 is met by an empty slot.
    assert_eq(slot_state.NORMAL, slot_state.of(0, 0, 0, true))
    assert_eq(slot_state.NORMAL, slot_state.of(nil, nil, nil, true))
    assert_eq('slot_button', slot_state.STYLE[slot_state.NORMAL])
  end)

  it('is short, and red, when the stock is below the minimum with nothing on the way', function()
    assert_eq(slot_state.SHORT, slot_state.of(0, 0, 50, true))
    assert_eq(slot_state.SHORT, slot_state.of(99, 0, 100, true))
    assert_eq('red_slot_button', slot_state.STYLE[slot_state.SHORT])
  end)

  it('is inactive wherever the assignment cannot take the item now, short or not', function()
    -- In flight, away from the intake planets or with the block switched
    -- off: like a switched-off hub section, never red and never outlined.
    assert_eq(slot_state.INACTIVE, slot_state.of(0, 0, 50, false))
    assert_eq(slot_state.INACTIVE, slot_state.of(0, 0, 50, nil))
    assert_eq(slot_state.INACTIVE, slot_state.of(100, 0, 100, false))
    assert_eq(slot_state.INACTIVE, slot_state.of(0, 200, 200, false))
    assert_eq('slot_button', slot_state.STYLE[slot_state.INACTIVE])
  end)

  it('is transit, and outlined, while cargo is on the way, short or not', function()
    assert_eq(slot_state.TRANSIT, slot_state.of(0, 200, 200, true))
    assert_eq(slot_state.TRANSIT, slot_state.of(200, 50, 200, true))
    assert_eq('yellow_slot_button', slot_state.STYLE[slot_state.TRANSIT])
  end)
end)
