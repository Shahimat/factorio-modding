-- Prototypes of the mod's own display sprites: the overview button, the
-- route leg arrows, the filter kind glyphs and the shared planet icon of
-- the place picker. Pure data without game access, so it is unit tested;
-- the data stage entry (sprites.lua) hands the list to data:extend.

local GRAPHICS = '__shm-orbital-logistics__/graphics/'

-- Common properties of a filter kind glyph: drawn at 64 px, shown at 32.
local KIND_GLYPH = {
  priority = 'extra-high-no-scale',
  size = 64,
  scale = 0.5,
  flags = { 'gui-icon' },
}

local function sprite(name, filename, properties)
  -- The properties are copied: a shared template must not carry the name
  -- of one of the sprites declared through it.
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
  -- A generic planet, not Nauvis: the core icon with three mip levels.
  -- The utility variant effect-constant-planet occupies a corner of its
  -- sprite sheet only.
  sprite('shm-ol-depot-planet', '__core__/graphics/icons/technology/constants/constant-planet.png', {
    size = 128,
    mipmap_count = 3,
    scale = 0.25,
    flags = { 'gui-icon' },
  }),
}
