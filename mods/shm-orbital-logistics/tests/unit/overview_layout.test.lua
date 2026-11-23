local layout = require('src.gui.overview_layout')

describe('overview window geometry', function()
  it('card width accounts for the frame and the reserved gutter, columns for dividers and spacing', function()
    for window = 560, 1200 do
      local w = layout.widths(window)
      assert(w.cards + 2 * layout.FRAME_PADDING + layout.SCROLLBAR == window)
      assert(w.content + 2 * layout.CARD_PADDING == w.cards)
      assert(w.sections + w.now + w.lines + 2 * layout.DIVIDER + 4 * layout.GAP == w.content)
      assert(w.sections > 2 * layout.BLOCK_PADDING and w.now > 2 * layout.BLOCK_PADDING and w.lines > 2 * layout.BLOCK_PADDING)
    end
  end)

  it('name, purpose and place picker fit even at minimal and shifted width', function()
    for window = 560, 1200 do
      local width = layout.widths(window).sections - 2 * layout.BLOCK_PADDING
      local row = layout.section_row(width)
      assert(row.name > 0 and row.places >= 2)
      if row.below then
        assert(layout.TOGGLE + layout.GAP + row.name <= width)
        assert(layout.PURPOSE + layout.GAP + row.picker <= width)
      else
        assert(layout.TOGGLE + row.name + layout.PURPOSE + row.picker + 3 * layout.GAP <= width)
      end
    end
  end)

  it('exception rows with different icon counts share one column budget', function()
    for window = 560, 1200 do
      local width = layout.widths(window).now - 2 * layout.BLOCK_PADDING
      local columns = layout.exceptions(width, 10)
      assert(columns.icons + layout.GAP + columns.status == width)
      assert(columns.status > 0)
      for _, count in ipairs({ 1, 4, 10 }) do
        local used = math.min(count, columns.columns)
        assert(used * layout.ITEM + (used - 1) * layout.GAP <= columns.icons)
      end
    end
  end)

  it('full loops wrap within the header remainder and never widen the card', function()
    for window = 560, 1200 do
      local route = layout.route(layout.widths(window).cards)
      assert(route.columns >= 1)
      assert(route.cell * route.columns + layout.GAP * (route.columns - 1) <= route.width)
      assert(layout.TOGGLE + layout.CARD_ICON + layout.NAME + 3 * layout.GAP + route.width == layout.widths(window).content)
    end
  end)

  it('the outer ring keeps the planet slot center and width at every scale', function()
    local outset = (layout.ROUTE_RING - layout.ROUTE_PLANET) / 2
    local left, right = -layout.ROUTE_PLANET - outset, -outset
    assert(layout.ROUTE_PLANET == 32 and layout.ROUTE_RING == 40)
    assert(outset > 0 and left + layout.ROUTE_RING + right == 0)
    for _, scale in ipairs({ 1, 1.25, 1.5, 2 }) do
      assert((layout.ROUTE_PLANET + left + layout.ROUTE_RING / 2) * scale == layout.ROUTE_PLANET / 2 * scale)
      assert(layout.route(560).cell == layout.ROUTE_PLANET + layout.GAP + layout.ROUTE_ARROW)
    end
  end)

  it('window size clamps the screen share and passes an absent screen through', function()
    assert(layout.window(nil, 1000) == nil)
    assert(layout.window(1000, nil) == nil)
    assert_eq(layout.window(1000, 1000), { width = 760, height = 820 })
    assert_eq(layout.window(4000, 1000), { width = 1200, height = 820 })
    assert_eq(layout.window(2000, 800), { width = 1200, height = 656 })
  end)
end)
