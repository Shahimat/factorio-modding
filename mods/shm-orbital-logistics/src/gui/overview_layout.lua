-- Бюджет ширины overview в GUI-единицах. Отступы задаются renderer явно:
-- активация scrollbar и содержимое карточки не меняют ширину viewport.
local layout = {
  VERSION = 1,
  FRAME_PADDING = 8,
  SCROLLBAR = 12,
  BLOCK_PADDING = 8,
  GAP = 4,
  -- Между секциями детали одинаковый небольшой отступ; внутри секции
  -- подпись и поле разделены меньшим GAP.
  SECTION_GAP = 8,
  CARD_PADDING = 8,
  -- Заголовок строки: тот же отступ между его элементами и до детали.
  HEADER_GAP = 8,
  -- Квадратная кнопка-иконка в строке списка фильтров (тип, карандаш, урна).
  KIND_BUTTON = 36,
  -- Кнопка-иконка в заголовке списка назначений («+» справа в углу).
  HEADER_BUTTON = 28,
  -- Флажок включения группы предметов.
  BLOCK_CHECK = 20,
  -- Карандаш «Изменить логистическую группу» и урна рядом с ним в заголовке
  -- группы — один квадрат.
  BLOCK_PENCIL = 24,
  DIVIDER = 1,
  TOGGLE = 24,
  PURPOSE = 116,
  -- Кнопка сегмента снабжения: самая длинная подпись «Supplying platforms»
  -- с полями занимает около 139 px.
  SUPPLY_BUTTON = 140,
  -- Слот выбора планеты в панели назначения — того же размера, что слот
  -- предмета доски.
  PLACE = 40,
  -- Слот пикера мест в строке секции замороженного окна линий.
  ROW_PLACE = 28,
  ITEM = 32,
  -- Слот доски предметов — как в окне хаба (40 px), число минимума — в нижней
  -- части слота.
  SLOT = 40,
  SLOT_GAP = 2,
  SLOT_COUNT = 18,
  -- Окно количества: ползунок и поле значения; ширина задаётся рамке,
  -- высота — оценка для размещения (ряд 32 px и поля рамки).
  AMOUNT_SLIDER = 200,
  AMOUNT_FIELD = 70,
  -- The window: the item cell, the quality button, the slider, the field
  -- and the confirm button in one row.
  AMOUNT_WIDTH = 404,
  AMOUNT_HEIGHT = 56,
  -- Окно «Изменить логистическую группу»: ширина рамки и поля имени,
  -- высота — оценка для размещения.
  GROUP_WIDTH = 300,
  GROUP_FIELD = 284,
  GROUP_HEIGHT = 150,
  NAME = 220,
  -- Ширина флажка «Прокси» с подписью в ряду снабжения склада.
  PROXY_ROW = 170,
  CARD_ICON = 28,
  ROUTE_PLANET = 32,
  ROUTE_ARROW = 20,
  DETAIL_LIST = 300,
  -- Ниже этой ширины детальной части карточки идут друг под другом: в ряд
  -- кнопке снабжения рядом с «Прокси» не хватает ширины. Суженная под окно
  -- хаба модалка (560) попадает сюда, обычная (от 760) — нет.
  DETAIL_ROW = 728,
}

--- Колонки детальной части: карточка списка фильтров слева, карточка панели
--- справа, между ними тот же отступ, что между секциями. На узкой детали
--- (below) обе карточки одной ширины идут друг под другом.
function layout.detail_columns(width)
  if width < layout.DETAIL_ROW then
    return { below = true, list = width, pane = width }
  end
  local list = math.max(240, math.min(layout.DETAIL_LIST, width - 320))
  return { list = list, pane = width - list - layout.SECTION_GAP }
end

--- Колонки доски предметов: плотная сетка, как в окне хаба, не шире десяти
--- слотов; в узкой панели — меньше.
function layout.board_columns(width)
  return math.max(4, math.min(10, math.floor((width + layout.SLOT_GAP) / (layout.SLOT + layout.SLOT_GAP))))
end

--- Колонки пикера мест: слоты того же размера, что у доски; в узкой колонке
--- («Откуда»/«Куда» транспорта) — сколько влезает, минимум один.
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
  -- На узком окне название остаётся над полями; на обычном — всё в ряд.
  -- Раскладка зависит только от ширины колонки, не от выбранного назначения.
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

--- Места остановок в остатке ширины заголовка: пара «планета + стрелка».
function layout.route(card)
  local width = card - 2 * layout.CARD_PADDING - layout.TOGGLE - layout.CARD_ICON - layout.NAME - 3 * layout.HEADER_GAP
  local cell = layout.ROUTE_PLANET + layout.GAP + layout.ROUTE_ARROW
  local columns = math.max(1, math.floor((width + layout.GAP) / (cell + layout.GAP)))
  return { width = width, cell = cell, columns = columns }
end

--- Сколько остановок видно с каждой стороны от центральной, когда весь
--- цикл в строку не влезает (решение владельца 2026-11-29): по три;
--- меньше — только когда строка заголовка уже, одна колонка остаётся под
--- ведущую стрелку-продолжение.
function layout.route_reach(columns)
  return math.max(0, math.min(3, math.floor((columns - 2) / 2)))
end

--- Направление группы радиокнопок: в ряд, пока в ширину укладывается
--- расчётная ширина вариантов, иначе столбиком (решение владельца
--- 2026-11-29). Ширина варианта с подписью оценивается в 90 GUI-единиц,
--- у группы запас 40 на отступы; реальный текст движок измеряет сам.
function layout.radio_direction(width, options)
  return width >= 40 + 90 * options and 'horizontal' or 'vertical'
end

--- Размер окна обзора по экрану игрока в GUI-единицах; nil-экран даёт nil.
--- Ширина — 55 % экрана, не шире 1100 (решение владельца 2026-11-29:
--- прежние 60 % и 1200 оставляли панели лишнее место).
function layout.window(screen_width, screen_height)
  if not screen_width or not screen_height then
    return nil
  end
  local width = math.floor(math.max(760, math.min(1100, screen_width * 0.55)))
  return { width = width, height = math.floor(screen_height * 0.82) }
end

return layout
