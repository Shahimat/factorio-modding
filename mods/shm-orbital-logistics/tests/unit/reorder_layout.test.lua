local target_index = require('src.gui.modal.shared.reorder_layout').target_index

describe('row drag target from the original layout', function()
  it('crosses the next midpoint only after the leading edge has passed the gap and half the neighbor', function()
    local heights = { 20, 57, 80, 31, 16 }
    assert_eq(target_index(heights, 3, 4, -32.5), 3)
    assert_eq(target_index(heights, 3, 4, -33), 2)
    assert_eq(target_index(heights, 3, 4, 19.5), 3)
    assert_eq(target_index(heights, 3, 4, 20), 4)
  end)

  it('jumps over several unequal rows and recrosses their original midpoints on the way back to zero', function()
    local heights = { 20, 57, 80, 31, 16 }
    local targets = {}
    for i, delta in ipairs({ 1000, 47, 19.5, -1000, -75, -32.5, 0 }) do
      targets[i] = target_index(heights, 3, 4, delta)
    end
    assert_eq(targets, { 5, 4, 3, 1, 2, 3, 3 })
    assert_eq(heights, { 20, 57, 80, 31, 16 })
  end)

  it('uses the same strict threshold at another scale and stops at the first and last row', function()
    local heights = { 90, 15 }
    assert_eq(target_index({ 60, 10 }, 1, 2, 7), 1)
    assert_eq(target_index(heights, 1, 3, 10.5), 1)
    assert_eq(target_index({ 60, 10 }, 1, 2, 7.5), 2)
    assert_eq(target_index(heights, 1, 3, 11.25), 2)
    assert_eq(target_index(heights, 1, 0, -1000), 1)
    assert_eq(target_index(heights, 2, 0, -45), 2)
    assert_eq(target_index(heights, 2, 0, -46), 1)
    assert_eq(target_index(heights, 2, 0, 1000), 2)
    assert_eq(target_index({ 90 }, 1, 3, 1000), 1)
    assert_nil(target_index({}, 1, 3, 0))
  end)
end)
