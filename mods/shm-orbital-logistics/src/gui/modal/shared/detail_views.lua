-- Display fragments of the v2 filter pane by filter kind: places, intake
-- (the source segment, or supply with the proxy checkbox), items and state.
-- Plain node tables without game reads; interactive nodes carry the actions
-- of PlatformDetail, the component that returns them.

local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local Label = require('src.gui.modal.components.label_gui')
local PlacesPicker = require('src.gui.modal.widget.places_picker_gui')
local Segment = require('src.gui.modal.widget.segment_gui')
local FilterBoard = require('src.gui.modal.widget.filter_board_gui')

local views = {}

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

--- Одна колонка мест: подпись и пикер («+» и выбранные планеты).
local function place_column(row, role, label_key)
  return section({
    caption(label_key),
    {
      component = PlacesPicker.name,
      key = 'v2from' .. row.index,
      props = {
        name = 'shm_ol_v2_' .. role .. '_' .. row.platform .. '_' .. row.index,
        selected = role == 'from' and row.from_names or row.to_names,
        tooltip = { constants.PREFIX .. '.places-tooltip' },
        columns = 6,
      },
      on = { changed = role .. '_changed' },
    },
  })
end

--- Места по типу: запас — «Откуда», транспорт — «Откуда» и «Куда» в две
--- колонки, склад — «Где».
function views.places(row, inner)
  if row.kind == 'transport' then
    local half = math.floor((inner - layout.SECTION_GAP) / 2)
    return {
      type = 'flow', direction = 'horizontal',
      style_mods = { horizontal_spacing = layout.SECTION_GAP, vertical_align = 'top' },
      children = {
        { type = 'flow', direction = 'vertical', style_mods = { width = half }, children = { place_column(row, 'from', 'pane-from') } },
        { type = 'flow', direction = 'vertical', style_mods = { width = half }, children = { place_column(row, 'to', 'pane-to') } },
      },
    }
  end
  return section({ place_column(row, 'from', row.kind == 'depot' and 'pane-where' or 'pane-from') })
end

--- Пополнение: у запаса и транспорта — источник, у склада — кого снабжает
--- и прокси.
function views.intake(row, inner)
  if row.kind ~= 'depot' then
    return section({
      caption('pane-source'),
      {
        component = Segment.name,
        key = 'v2source' .. row.index,
        props = {
          name = 'shm_ol_v2_source_' .. row.platform .. '_' .. row.index,
          captions = {
            { constants.PREFIX .. '.source-planet' },
            { constants.PREFIX .. '.source-platforms' },
            { constants.PREFIX .. '.source-any' },
          },
          selected = row.source == 'platforms' and 2 or (row.source == 'any' and 3 or 1),
          width = math.floor((inner - 2 * layout.GAP) / 3),
        },
        on = { changed = 'source_changed' },
      },
    })
  end
  return section({
    {
      type = 'flow', direction = 'horizontal',
      style_mods = { horizontal_spacing = layout.SECTION_GAP, vertical_align = 'center' },
      children = {
        {
          component = Segment.name,
          key = 'v2supply' .. row.index,
          props = {
            name = 'shm_ol_v2_supply_' .. row.platform .. '_' .. row.index,
            captions = {
              { constants.PREFIX .. '.supply-platform' },
              { constants.PREFIX .. '.supply-planet' },
            },
            selected = row.supply == 'planet' and 2 or 1,
            width = math.floor((inner - layout.PURPOSE - layout.SECTION_GAP) / 2),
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
              tags = { v2filter = row.index },
              on_checked_state_changed = 'proxy_changed',
            },
            { component = Label.name, key = 'proxy-label', props = { caption = { constants.PREFIX .. '.pane-proxy' } } },
          },
        },
      },
    },
  })
end

--- Предметы с минимумами — доска слотов, как в окне хаба.
function views.items(row, inner)
  return section({
    caption('pane-items'),
    {
      component = FilterBoard.name,
      key = 'v2board' .. row.index,
      props = {
        name = 'shm_ol_v2_quota_' .. row.platform .. '_' .. row.index,
        items = row.quota,
        columns = layout.board_columns(inner),
        width = inner,
      },
      on = { changed = 'quota_changed' },
    },
  })
end

--- Состояние выбранного фильтра — одна строка: точка-статус, фаза по
--- текущему месту и «в пути»; пояснений на предмет нет. Красная строка —
--- только когда фильтр записан на хаб частично.
function views.state(row, inner)
  local children = {
    caption('pane-state'),
    {
      component = Label.name, key = 'line',
      props = {
        name = 'shm_ol_filter_status',
        caption = { '', row.status_icon, ' ', row.status_caption, ' · ', { constants.PREFIX .. '.state-incoming', row.incoming } },
        style_mods = { single_line = false, maximal_width = inner },
      },
    },
  }
  if row.broken then
    children[#children + 1] = {
      component = Label.name, key = 'warning',
      props = {
        name = 'shm_ol_filter_warning',
        caption = { constants.PREFIX .. '.warning-no-section' },
        style_mods = { single_line = false, maximal_width = inner, font_color = { 1, 0.3, 0.3 } },
      },
    }
  end
  return section(children)
end

return views
