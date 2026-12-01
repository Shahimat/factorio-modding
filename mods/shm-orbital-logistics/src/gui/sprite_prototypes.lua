local GRAPHICS = '__shm-orbital-logistics__/graphics/'

local KIND_GLYPH = {
  priority = 'extra-high-no-scale',
  size = 64,
  scale = 0.5,
  flags = { 'gui-icon' },
}

local function sprite(name, filename, properties)
  local prototype = {}
  for key, value in pairs(properties) do prototype[key] = value end
  prototype.type = 'sprite'
  prototype.name = name
  prototype.filename = filename
  return prototype
end

return {
  sprite('shm-ol-gui-button', GRAPHICS .. 'gui-button.png', {
    priority = 'extra-high-no-scale',
    width = 64,
    height = 64,
  }),
  sprite('shm-ol-route-arrow', GRAPHICS .. 'route-arrow.png', {
    priority = 'extra-high-no-scale',
    width = 20,
    height = 10,
  }),
  sprite('shm-ol-route-arrow-active', GRAPHICS .. 'route-arrow-active.png', {
    priority = 'extra-high-no-scale',
    width = 20,
    height = 10,
  }),
  sprite('shm-ol-kind-reserve', GRAPHICS .. 'kind-reserve.png', KIND_GLYPH),
  sprite('shm-ol-kind-transport', GRAPHICS .. 'kind-transport.png', KIND_GLYPH),
  sprite('shm-ol-kind-depot', GRAPHICS .. 'kind-depot.png', KIND_GLYPH),
  sprite('shm-ol-depot-planet', '__core__/graphics/icons/technology/constants/constant-planet.png', {
    size = 128,
    mipmap_count = 3,
    scale = 0.25,
    flags = { 'gui-icon' },
  }),
}
