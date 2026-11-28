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

  it('place pickers use slot-sized cells: ten per row when they fit, at least one in a narrow column', function()
    assert_eq(layout.PLACE, layout.SLOT)
    assert_eq(layout.place_columns(800), 10)
    assert_eq(layout.place_columns(10 * (layout.PLACE + layout.SLOT_GAP) - layout.SLOT_GAP), 10)
    assert_eq(layout.place_columns(10 * (layout.PLACE + layout.SLOT_GAP) - layout.SLOT_GAP - 1), 9)
    assert_eq(layout.place_columns(396), 9)
    assert_eq(layout.place_columns(layout.PLACE), 1)
    assert_eq(layout.place_columns(10), 1)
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
      assert(layout.TOGGLE + layout.CARD_ICON + layout.NAME + 3 * layout.HEADER_GAP + route.width == layout.widths(window).content)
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

  it('detail cards stack on a narrowed window and share the row above the threshold', function()
    -- The modal narrowed next to a hub window is 560 wide, a normal one at
    -- least 760: cards 532 and 732 inside the frame.
    local narrow = layout.detail_columns(532)
    assert(narrow.below == true and narrow.list == 532 and narrow.pane == 532)
    local normal = layout.detail_columns(732)
    assert(normal.below == nil and normal.list + layout.SECTION_GAP + normal.pane == 732)
    assert(normal.list >= 240 and normal.list <= layout.DETAIL_LIST)
  end)

  it('a supply button fits its longest caption at every detail width', function()
    -- The segment always shares its line with the proxy checkbox; the
    -- threshold above keeps the row layout out of the widths where the two
    -- buttons would get too narrow.
    for width = 532, 1200 do
      local columns = layout.detail_columns(width)
      local inner = columns.pane - 2 * layout.CARD_PADDING
      local button = math.floor((inner - layout.PURPOSE - layout.SECTION_GAP) / 2)
      assert(button >= layout.SUPPLY_BUTTON, 'supply button too narrow at detail width ' .. width)
    end
  end)

  it('a filter row keeps room for its name beside the three square buttons', function()
    -- The list card is 240 wide at least: the name takes what is left of
    -- the glyph, the pencil and the trash with their two gaps.
    local inner = 240 - 2 * layout.CARD_PADDING
    local name = inner - 3 * layout.KIND_BUTTON - 2 * layout.GAP
    assert(name >= layout.KIND_BUTTON * 2, 'filter name is too narrow: ' .. name)
    assert(layout.HEADER_BUTTON < layout.KIND_BUTTON, 'the header button is smaller than a row button')
  end)

  it('window size clamps the screen share and passes an absent screen through', function()
    assert(layout.window(nil, 1000) == nil)
    assert(layout.window(1000, nil) == nil)
    assert_eq(layout.window(1000, 1000), { width = 760, height = 820 })
    assert_eq(layout.window(4000, 1000), { width = 1200, height = 820 })
    assert_eq(layout.window(2000, 800), { width = 1200, height = 656 })
  end)
end)
