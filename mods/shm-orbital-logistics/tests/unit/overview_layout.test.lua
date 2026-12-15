local layout = require('src.gui.overview_layout')

describe('overview window geometry', function()
  it('card width accounts for the frame and the reserved gutter', function()
    assert_eq(layout.widths(1000).cards, 972)
    for window = 560, 1200 do
      local cards = layout.widths(window).cards
      assert(cards + 2 * layout.FRAME_PADDING + layout.SCROLLBAR == window)
    end
  end)

  it('place pickers use slot-sized cells: ten per row when they fit, at least one in a narrow column', function()
    assert_eq(layout.PLACE, layout.SLOT)
    assert_eq(layout.place_columns(800), 10)
    assert_eq(layout.place_columns(10 * (layout.PLACE + layout.SLOT_GAP) - layout.SLOT_GAP), 10)
    assert_eq(layout.place_columns(10 * (layout.PLACE + layout.SLOT_GAP) - layout.SLOT_GAP - 1), 9)
    assert_eq(layout.place_columns(396), 9)
    assert_eq(layout.place_columns(layout.PLACE), 1)
    assert_eq(layout.place_columns(10), 1)
  end)

  it('full loops wrap within the header remainder and never widen the card', function()
    for window = 560, 1200 do
      local cards = layout.widths(window).cards
      local route = layout.route(cards)
      assert(route.columns >= 1)
      assert(route.cell * route.columns + layout.GAP * (route.columns - 1) <= route.width)
      local content = cards - 2 * layout.CARD_PADDING
      assert(layout.TOGGLE + layout.CARD_ICON + layout.NAME + 3 * layout.HEADER_GAP + route.width == content)
    end
  end)

  it('route cells fit whole columns inside the header remainder', function()
    assert(layout.ROUTE_PLANET == 32 and layout.ROUTE_ARROW == 20)
    for window = 560, 1200 do
      local route = layout.route(layout.widths(window).cards)
      assert(route.columns >= 1)
      assert(route.cell == layout.ROUTE_PLANET + layout.GAP + layout.ROUTE_ARROW)
    end
  end)

  it('fits a 328-pixel list, its gap and the editor inside the padded card, stacking at the same breakpoint', function()
    assert_eq(layout.detail_columns(layout.widths(560).cards), { width = 516, below = true, list = 516, pane = 516 })
    assert_eq(layout.detail_columns(layout.widths(760).cards), { width = 716, list = 328, pane = 380 })
    for window = 560, 1100 do
      local card = layout.widths(window).cards
      local columns = layout.detail_columns(card)
      assert_eq(columns.width + 2 * layout.CARD_PADDING, card)
      if card < 728 then
        assert_true(columns.below)
        assert_eq({ columns.list, columns.pane }, { columns.width, columns.width })
      else
        assert_nil(columns.below)
        assert_eq(columns.list + layout.SECTION_GAP + columns.pane, columns.width)
      end
    end
  end)

  it('window size takes 55 percent of the screen up to 1100 and passes an absent screen through', function()
    assert(layout.window(nil, 1000) == nil)
    assert(layout.window(1000, nil) == nil)
    assert_eq(layout.window(1000, 1000), { width = 760, height = 820 })
    assert_eq(layout.window(4000, 1000), { width = 1100, height = 820 })
    assert_eq(layout.window(2000, 800), { width = 1100, height = 656 })
    assert_eq(layout.window(1920, 1080), { width = 1056, height = 885 })
  end)

  it('fits a fixed lower half and a stretching upper half in each native grip band at quarter scales', function()
    local pairs = layout.REORDER_GRIP / (2 * layout.REORDER_BAND)
    assert_eq(pairs, 6)
    for quarter = 3, 10 do
      local scale = quarter / 4
      local height = layout.REORDER_GRIP * scale
      local per_pair = height / pairs
      local lower = math.floor(layout.REORDER_BAND * scale + 0.5)
      assert_eq(per_pair, math.floor(per_pair))
      assert_true(lower > 0 and per_pair - lower > 0)
      assert_eq(pairs * per_pair, height)
    end
  end)

  it('a long loop shows three stops on each side of the centre, fewer only on a narrow header', function()
    assert_eq(layout.route_reach(12), 3)
    assert_eq(layout.route_reach(8), 3)
    assert_eq(layout.route_reach(7), 2)
    assert_eq(layout.route_reach(4), 1)
    assert_eq(layout.route_reach(3), 0)
    assert_eq(layout.route_reach(1), 0)
  end)

  it('radio options go in a row while the estimated width fits, otherwise in a column', function()
    assert_eq(layout.radio_direction(400, 3), 'horizontal')
    assert_eq(layout.radio_direction(310, 3), 'horizontal')
    assert_eq(layout.radio_direction(300, 3), 'vertical')
    assert_eq(layout.radio_direction(220, 2), 'horizontal')
    assert_eq(layout.radio_direction(200, 2), 'vertical')
  end)
end)
