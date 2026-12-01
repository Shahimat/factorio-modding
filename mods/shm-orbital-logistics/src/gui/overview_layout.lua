local layout = {
  VERSION = 1,
  FRAME_PADDING = 8,
  SCROLLBAR = 12,
  BLOCK_PADDING = 8,
  GAP = 4,
  SECTION_GAP = 8,
  CARD_PADDING = 8,
  HEADER_GAP = 8,
  KIND_BUTTON = 36,
  HEADER_BUTTON = 28,
  BLOCK_CHECK = 20,
  BLOCK_PENCIL = 24,
  DIVIDER = 1,
  TOGGLE = 24,
  PURPOSE = 116,
  SUPPLY_BUTTON = 140,
  PLACE = 40,
  ROW_PLACE = 28,
  ITEM = 32,
  SLOT = 40,
  SLOT_GAP = 2,
  SLOT_COUNT = 18,
  AMOUNT_SLIDER = 200,
  AMOUNT_FIELD = 70,
  AMOUNT_WIDTH = 404,
  AMOUNT_HEIGHT = 56,
  GROUP_WIDTH = 300,
  GROUP_FIELD = 284,
  GROUP_HEIGHT = 150,
  NAME = 220,
  PROXY_ROW = 170,
  CARD_ICON = 28,
  ROUTE_PLANET = 32,
  ROUTE_ARROW = 20,
  DETAIL_LIST = 300,
  DETAIL_ROW = 728,
}

function layout.detail_columns(width)
  if width < layout.DETAIL_ROW then
    return { below = true, list = width, pane = width }
  end
  local list = math.max(240, math.min(layout.DETAIL_LIST, width - 320))
  return { list = list, pane = width - list - layout.SECTION_GAP }
end

function layout.board_columns(width)
  return math.max(4, math.min(10, math.floor((width + layout.SLOT_GAP) / (layout.SLOT + layout.SLOT_GAP))))
end

function layout.place_columns(width)
  return math.max(1, math.min(10, math.floor((width + layout.SLOT_GAP) / (layout.PLACE + layout.SLOT_GAP))))
end

function layout.widths(window)
  local cards = window - 2 * layout.FRAME_PADDING - layout.SCROLLBAR
  local content = cards - 2 * layout.CARD_PADDING
  local columns = content - 2 * layout.DIVIDER - 4 * layout.GAP
  local sections = math.floor(columns * 0.42)
  local now = math.floor(columns * 0.33)
  return { cards = cards, content = content, sections = sections, now = now, lines = columns - sections - now }
end

function layout.section_row(width)
  local below = width < 260
  local name = below and (width - layout.TOGGLE - layout.GAP)
    or math.min(180, width - layout.TOGGLE - layout.PURPOSE - 2 * layout.ROW_PLACE - 3 * layout.GAP)
  local remaining = below and (width - layout.PURPOSE - layout.GAP)
    or (width - layout.TOGGLE - name - layout.PURPOSE - 3 * layout.GAP)
  local places = math.max(1, math.floor(remaining / layout.ROW_PLACE))
  return { below = below, name = name, places = places, picker = places * layout.ROW_PLACE }
end

function layout.exceptions(width, max_items)
  local columns = math.max(1, math.min(8, math.floor((width * 0.45 + layout.GAP) / (layout.ITEM + layout.GAP))))
  local used = math.min(columns, max_items)
  local icons = used * layout.ITEM + (used - 1) * layout.GAP
  return { columns = columns, icons = icons, status = width - icons - layout.GAP }
end

function layout.route(card)
  local width = card - 2 * layout.CARD_PADDING - layout.TOGGLE - layout.CARD_ICON - layout.NAME - 3 * layout.HEADER_GAP
  local cell = layout.ROUTE_PLANET + layout.GAP + layout.ROUTE_ARROW
  local columns = math.max(1, math.floor((width + layout.GAP) / (cell + layout.GAP)))
  return { width = width, cell = cell, columns = columns }
end

function layout.route_reach(columns)
  return math.max(0, math.min(3, math.floor((columns - 2) / 2)))
end

function layout.radio_direction(width, options)
  return width >= 40 + 90 * options and 'horizontal' or 'vertical'
end

function layout.window(screen_width, screen_height)
  if not screen_width or not screen_height then
    return nil
  end
  local width = math.floor(math.max(760, math.min(1100, screen_width * 0.55)))
  return { width = width, height = math.floor(screen_height * 0.82) }
end

return layout
