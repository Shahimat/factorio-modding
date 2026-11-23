-- Спрайты GUI: значок кнопки окна обзора, стрелки перегонов маршрута
-- (обычная и активная), кольцо текущей планеты, общая иконка планеты
-- для выбора мест.

local GRAPHICS = '__shm-orbital-logistics__/graphics/'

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
