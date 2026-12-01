-- Display fragments of the v2 assignment pane by assignment kind: places,
-- intake (the source radio buttons, or supply with the proxy checkbox), item
-- groups (vanilla logistic groups or inline lists, each like a hub section
-- with a board) and state. Plain node tables without game reads; interactive
-- nodes carry the actions of PlatformDetail, the component that returns
-- them.

local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local Label = require('src.gui.modal.components.label_gui')
local PlacesPicker = require('src.gui.modal.widget.places_picker_gui')
local Radio = require('src.gui.modal.widget.radio_gui')
local AssignmentBoard = require('src.gui.modal.widget.assignment_board_gui')

local views = {}

--- Поднять события наведения у всех flow-узлов дерева: flow сообщают о
--- наведении только на собственной площади. Курсор, входящий в деталь
--- извне, сначала попадает на такую площадь и снимает устаревший перенос
--- слота (кнопку отпустили вне доски) — раньше, чем на слот.
function views.raise_flows(node)
  if type(node) ~= 'table' then
    return node
  end
  if node.type == 'flow' then
    node.raise_hover_events = true
  end
  for _, child in ipairs(node.children or {}) do
    views.raise_flows(child)
  end
  return node
end

local function section(children)
  return {
    type = 'flow', direction = 'vertical',
    style_mods = { vertical_spacing = layout.GAP },
    children = children,
  }
end

local function caption(key)
  return { component = Label.name, key = key, props = { caption = { constants.PREFIX .. '.' .. key }, style = 'caption_label' } }
end

--- Одна колонка мест: подпись и пикер («+» и выбранные планеты) — слоты
--- размера слотов доски, по ширине колонки.
local function place_column(row, role, label_key, width)
  return section({
    caption(label_key),
    {
      component = PlacesPicker.name,
      key = 'v2' .. role .. row.index,
      props = {
        name = 'shm_ol_v2_' .. role .. '_' .. row.platform .. '_' .. row.index,
        selected = role == 'from' and row.from_names or row.to_names,
        tooltip = { constants.PREFIX .. '.places-tooltip' },
        columns = layout.place_columns(width),
      },
      on = { changed = role .. '_changed' },
    },
  })
end

--- Получатель груза транспорта на «Куда» — радиокнопки «Отдаём: Планете /
--- Платформам / Любому» (решение владельца 2026-11-28): площадке по её
--- запросу, платформам капсулами мода или любому.
local function sink_column(row, width)
  return section({
    caption('pane-sink'),
    {
      component = Radio.name,
      key = 'v2sink' .. row.index,
      props = {
        name = 'shm_ol_v2_sink_' .. row.platform .. '_' .. row.index,
        captions = {
          { constants.PREFIX .. '.sink-planet' },
          { constants.PREFIX .. '.sink-platforms' },
          { constants.PREFIX .. '.sink-any' },
        },
        selected = row.sink == 'platforms' and 2 or (row.sink == 'planet' and 1 or 3),
        direction = layout.radio_direction(width, 3),
      },
      on = { changed = 'sink_changed' },
    },
  })
end

--- Источник пополнения — радиокнопки «Планеты / Платформы / Любой
--- источник», как «Импорт с» в окне хаба: у запаса — во всю панель, у
--- транспорта — под «Откуда» в левой колонке мест.
local function source_column(row, width)
  return section({
    caption('pane-source'),
    {
      component = Radio.name,
      key = 'v2source' .. row.index,
      props = {
        name = 'shm_ol_v2_source_' .. row.platform .. '_' .. row.index,
        captions = {
          { constants.PREFIX .. '.source-planet' },
          { constants.PREFIX .. '.source-platforms' },
          { constants.PREFIX .. '.source-any' },
        },
        selected = row.source == 'platforms' and 2 or (row.source == 'any' and 3 or 1),
        direction = layout.radio_direction(width, 3),
      },
      on = { changed = 'source_changed' },
    },
  })
end

--- Места по типу: запас — «Откуда», транспорт — «Откуда» и «Куда» в две
--- колонки, склад — «Где». Колонки выровнены по содержимому (решение
--- владельца 2026-11-29): слева под «Откуда» стоит «Источник», справа под
--- «Куда» — получатель груза, и ряд не разъезжается по высоте.
function views.places(row, inner)
  if row.kind == 'transport' then
    local half = math.floor((inner - layout.SECTION_GAP) / 2)
    return {
      type = 'flow', direction = 'horizontal',
      style_mods = { horizontal_spacing = layout.SECTION_GAP, vertical_align = 'top' },
      children = {
        { type = 'flow', direction = 'vertical',
          style_mods = { width = half, vertical_spacing = layout.GAP },
          children = { place_column(row, 'from', 'pane-from', half), source_column(row, half) } },
        { type = 'flow', direction = 'vertical',
          style_mods = { width = half, vertical_spacing = layout.GAP },
          children = { place_column(row, 'to', 'pane-to', half), sink_column(row, half) } },
      },
    }
  end
  return section({ place_column(row, 'from', row.kind == 'depot' and 'pane-where' or 'pane-from', inner) })
end

--- Пополнение: у запаса — источник радиокнопками (планет может быть
--- несколько — их выбирает пикер выше); у склада — кого снабжает, тоже
--- радиокнопками, и прокси. Источника транспорта здесь нет: он стоит в
--- колонке мест (views.places).
function views.intake(row, inner)
  if row.kind == 'reserve' then
    return source_column(row, inner)
  end
  if row.kind ~= 'depot' then
    return nil
  end
  return section({
    caption('pane-supply'),
    {
      type = 'flow', direction = 'horizontal',
      style_mods = { horizontal_spacing = layout.SECTION_GAP, vertical_align = 'center' },
      children = {
        {
          component = Radio.name,
          key = 'v2supply' .. row.index,
          props = {
            name = 'shm_ol_v2_supply_' .. row.platform .. '_' .. row.index,
            captions = {
              { constants.PREFIX .. '.supply-platform' },
              { constants.PREFIX .. '.supply-planet' },
            },
            selected = row.supply == 'planet' and 2 or 1,
            direction = layout.radio_direction(inner - layout.PROXY_ROW, 2),
          },
          on = { changed = 'supply_changed' },
        },
        {
          type = 'flow', direction = 'horizontal',
          style_mods = { horizontal_spacing = layout.GAP, vertical_align = 'center' },
          children = {
            {
              type = 'checkbox', name = 'shm_ol_v2_proxy_' .. row.platform .. '_' .. row.index,
              state = row.proxy == true,
              tags = { assignment = row.index },
              on_checked_state_changed = 'proxy_changed',
            },
            { component = Label.name, key = 'proxy-label', props = { caption = { constants.PREFIX .. '.pane-proxy' } } },
          },
        },
      },
    },
  })
end

--- Одна группа предметов — как секция хаба: включение, имя группы (без
--- имени — «[Группа не назначена]»), карандаш, открывающий окно «Изменить
--- логистическую группу», и красная урна, снимающая группу с назначения;
--- под заголовком доска слотов; урна — квадратом с карандаш, вплотную за ним.
function views.block(row, block, inner)
  local id = '_' .. row.platform .. '_' .. row.index .. '_' .. block.index
  local tags = { assignment = row.index, block = block.index }
  local missing = block.group ~= nil and block.missing == true
  return {
    type = 'flow', name = 'shm_ol_v2_block_body' .. id, direction = 'vertical',
    style_mods = { vertical_spacing = layout.GAP, width = inner },
    children = {
      {
        type = 'flow', name = 'shm_ol_v2_block' .. id, direction = 'horizontal',
        style_mods = { width = inner, horizontal_spacing = layout.GAP, vertical_align = 'center' },
        children = {
          {
            type = 'checkbox', name = 'shm_ol_v2_block_active' .. id,
            state = block.active, tooltip = { constants.PREFIX .. '.block-active-tooltip' },
            tags = tags, on_checked_state_changed = 'block_active',
            style_mods = { width = layout.BLOCK_CHECK },
          },
          {
            type = 'label', name = 'shm_ol_v2_block_name' .. id,
            caption = missing and { constants.PREFIX .. '.block-missing' } or block.group or { constants.PREFIX .. '.block-unassigned' },
            tooltip = { constants.PREFIX .. '.block-group-tooltip' },
            style = 'semibold_label',
            style_mods = { single_line = true, maximal_width = inner - layout.BLOCK_CHECK - 2 * layout.BLOCK_PENCIL - 3 * layout.GAP, font_color = missing and { 1, 0.3, 0.3 } or nil },
          },
          {
            type = 'sprite-button', name = 'shm_ol_v2_block_pencil' .. id,
            sprite = constants.SPRITE_EDIT, tooltip = { constants.PREFIX .. '.block-rename-tooltip' },
            tags = tags, on_click = 'block_edit', raise_hover_events = true,
            style = 'slot_button', style_mods = { size = layout.BLOCK_PENCIL },
          },
          {
            -- Right after the pencil, the same square: no spring between them.
            type = 'sprite-button', name = 'shm_ol_v2_block_trash' .. id,
            sprite = constants.SPRITE_REMOVE, tooltip = { constants.PREFIX .. '.block-remove-tooltip' },
            tags = tags, on_click = 'block_remove', raise_hover_events = true,
            style = constants.STYLE_REMOVE, style_mods = { size = layout.BLOCK_PENCIL },
          },
        },
      },
      {
        component = AssignmentBoard.name, key = 'v2board' .. row.index .. '_' .. block.index,
        props = {
          name = 'shm_ol_v2_quota' .. id,
          items = block.items,
          -- Live item data for the slots: name, stock on the hub, in transit.
          live = block.live,
          -- A short slot goes red only where the assignment can take the
          -- item now and the block is on.
          accepts = row.intake_open == true and block.active ~= false,
          available = row.available,
          available_version = row.available_version,
          tags = { assignment = row.index, card = row.platform, block = block.index },
          columns = layout.board_columns(inner),
          width = inner,
        },
        on = { changed = 'quota_changed', edit = 'board_edit', picked = 'board_picked' },
      },
    },
  }
end

--- Предметы назначения — группы, каждая со своей доской; внизу широкая
--- кнопка «Добавить группу» — всегда: групп может быть сколько угодно,
--- пустые остаются, пока их не снимут урной.
function views.items(row, inner)
  local children = {
    {
      type = 'flow', key = 'caption', direction = 'horizontal',
      style_mods = { width = inner, horizontal_spacing = layout.GAP, vertical_align = 'center' },
      children = { caption('pane-items') },
    },
  }
  for _, block in ipairs(row.blocks or {}) do
    children[#children + 1] = views.block(row, block, inner)
  end
  -- The button keeps a key of its own: it must survive added and removed
  -- groups as the same element.
  children[#children + 1] = {
    type = 'button', key = 'add', name = 'shm_ol_v2_group_add_' .. row.platform .. '_' .. row.index,
    caption = { constants.PREFIX .. '.block-add-group' },
    tags = { assignment = row.index }, on_click = 'block_add', raise_hover_events = true,
    style_mods = { width = inner, height = layout.SLOT },
  }
  return section(children)
end

--- Состояние выбранного назначения — одна строка: точка-статус, фаза по
--- текущему месту и «в пути»; пояснений на предмет нет. Красная строка —
--- только когда назначение записано на хаб частично.
function views.state(row, inner)
  local children = {
    caption('pane-state'),
    {
      component = Label.name, key = 'line',
      props = {
        name = 'shm_ol_assignment_status',
        caption = { '', row.status_icon, ' ', row.status_caption, ' · ', { constants.PREFIX .. '.state-incoming', row.incoming } },
        style_mods = { single_line = false, maximal_width = inner },
      },
    },
  }
  if row.broken then
    children[#children + 1] = {
      component = Label.name, key = 'warning',
      props = {
        name = 'shm_ol_assignment_warning',
        caption = { constants.PREFIX .. '.warning-no-section' },
        style_mods = { single_line = false, maximal_width = inner, font_color = { 1, 0.3, 0.3 } },
      },
    }
  end
  -- One item — one assignment: an item kept by another assignment of the
  -- platform, and an addition refused for that reason, as red lines.
  for _, notice in ipairs(row.notices or {}) do
    -- The pair "item + quality" as the game's own rich text: with the
    -- quality for another quality than normal.
    local rich = notice.quality and notice.quality ~= 'normal'
      and ('[item=' .. notice.item .. ',quality=' .. notice.quality .. ']') or ('[item=' .. notice.item .. ']')
    children[#children + 1] = {
      component = Label.name, key = 'notice-' .. notice.kind .. '-' .. (notice.key or notice.item),
      props = {
        name = 'shm_ol_assignment_notice',
        caption = { '', {
          constants.PREFIX .. (notice.kind == 'duplicate' and '.warning-duplicate' or '.warning-rejected'),
          rich, notice.other_caption,
        } },
        style_mods = { single_line = false, maximal_width = inner, font_color = { 1, 0.3, 0.3 } },
      },
    }
  end
  return section(children)
end

return views
