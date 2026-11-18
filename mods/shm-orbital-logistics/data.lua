local GRAPHICS = '__shm-orbital-logistics__/graphics/'
local TIPS_ROUTE = 'nauvis-vulcanus'
local TIPS_ROUTE_TAG = '[img=space-connection/' .. TIPS_ROUTE .. ']'
local SPACE_CONNECTIONS = data.raw['space-connection']

-- «Советы и подсказки»: свой раздел с одной страницей — описание мода целиком
-- и картинка пути платформы от Наувиса до Вулкана. Открыта сразу.

data:extend({
  {
    type = 'tips-and-tricks-item-category',
    name = 'shm-orbital-logistics',
    order = 'z-[shm-orbital-logistics]',
  },
  {
    type = 'tips-and-tricks-item',
    name = 'shm-orbital-logistics',
    category = 'shm-orbital-logistics',
    order = 'a',
    is_title = true,
    starting_status = 'unlocked',
    image = GRAPHICS .. 'tips-route.png',
    -- Маршрут объявляет Space Age, который загружается раньше по зависимости.
    -- Без маршрута страница остаётся без значка.
    tag = SPACE_CONNECTIONS and SPACE_CONNECTIONS[TIPS_ROUTE] and TIPS_ROUTE_TAG or nil,
  },
})

-- Спрайты окна обзора платформ: значок кнопки окна — картинка мода
-- (thumbnail), стрелки перегонов маршрута — обычная и активная, для
-- перегона, которым платформа летит сейчас.
local function mod_sprite(name, filename, properties)
  properties.type = 'sprite'
  properties.name = name
  properties.filename = filename
  return properties
end

data:extend({
  mod_sprite('shm-ol-gui-button', GRAPHICS .. 'gui-button.png', {
    priority = 'extra-high-no-scale',
    width = 64,
    height = 64,
  }),
  mod_sprite('shm-ol-route-arrow', GRAPHICS .. 'route-arrow.png', {
    priority = 'extra-high-no-scale',
    width = 20,
    height = 10,
  }),
  mod_sprite('shm-ol-route-arrow-active', GRAPHICS .. 'route-arrow-active.png', {
    priority = 'extra-high-no-scale',
    width = 20,
    height = 10,
  }),
  mod_sprite('shm-ol-route-planet-ring', GRAPHICS .. 'route-slot-active.png', {
    priority = 'extra-high-no-scale',
    width = 32,
    height = 32,
  }),
  -- Общая планета, не Наувис: штатная иконка core с тремя mip-уровнями.
  -- Utility-вариант effect-constant-planet занимает лишь угол своего спрайта.
  mod_sprite('shm-ol-depot-planet', '__core__/graphics/icons/technology/constants/constant-planet.png', {
    size = 128,
    mipmap_count = 3,
    scale = 0.25,
    flags = { 'gui-icon' },
  }),
})

-- Два спрайта круговой стрелки замыкания маршрута: последняя остановка → первая.
-- Пассивная серая; активная оранжевая, когда платформа летит по этому плечу.
-- Оба — копии ванильного reset_white, различаются только цветом.
for _, active in ipairs({ false, true }) do
  local sprite = table.deepcopy(data.raw['utility-sprites'].default.reset_white)
  sprite.type = 'sprite'
  sprite.name = active and 'shm-ol-route-loop-active' or 'shm-ol-route-loop'
  sprite.scale = 1
  sprite.tint = active and { 1, 0.65, 0.3 } or { 0.72, 0.72, 0.72 }
  data:extend({ sprite })
end

-- Кнопка меню в общей рамке mod-gui, как у Helmod: те же размеры и
-- ванильные графические наборы, но собственный значок и никакой зависимости.
data.raw['gui-style'].default['shm_ol_mod_button'] = {
  type = 'button_style',
  parent = 'button',
  horizontal_align = 'center',
  default_graphical_set = { base = { position = { 0, 0 }, corner_size = 8 } },
  hovered_graphical_set = { base = { position = { 34, 17 }, corner_size = 8 } },
  clicked_graphical_set = { base = { position = { 51, 17 }, corner_size = 8 } },
  disabled_graphical_set = { base = { position = { 386, 17 }, corner_size = 8 } },
}

-- Кольцо — увеличенный overlay-sprite вокруг иконки. Размеры и центрирование
-- задаёт renderer; у активного слота нет квадратного фона.
data.raw['gui-style'].default['shm_ol_route_planet_active'] = {
  type = 'button_style',
  parent = 'slot_button',
  default_graphical_set = { base = { type = 'none' } },
  hovered_graphical_set = { base = { type = 'none' } },
  clicked_graphical_set = { base = { type = 'none' } },
}
