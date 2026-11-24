local prototypes = require('src.gui.sprite_prototypes')
local constants = require('src.gui.modal.shared.constants')

local function by_name()
  local names = {}
  for _, prototype in ipairs(prototypes) do
    assert(prototype.type == 'sprite', 'a display prototype is a sprite')
    assert(prototype.name, 'a display prototype has a name')
    assert(names[prototype.name] == nil, 'prototype is declared twice: ' .. prototype.name)
    names[prototype.name] = prototype
  end
  return names
end

describe('display sprite prototypes', function()
  it('declares every filter kind glyph as its own sprite', function()
    local names = by_name()
    assert(#prototypes == 7, 'seven own sprites, got ' .. #prototypes)
    for _, kind in ipairs(constants.KINDS) do
      local glyph = assert(names['shm-ol-kind-' .. kind], 'glyph sprite is missing: ' .. kind)
      assert(glyph.filename == '__shm-orbital-logistics__/graphics/kind-' .. kind .. '.png')
      assert(glyph.size == 64 and glyph.scale == 0.5, 'a glyph is drawn at 64 px and shown at 32')
      assert(glyph.flags[1] == 'gui-icon')
    end
  end)

  it('filter row constants point at declared sprites', function()
    local names = by_name()
    for kind, name in pairs(constants.KIND_SPRITES) do
      assert(names[name], 'kind ' .. kind .. ' uses an undeclared sprite ' .. name)
    end
    for _, kind in ipairs(constants.KINDS) do
      assert(constants.KIND_SPRITES[kind] ~= nil, 'kind without a glyph: ' .. kind)
    end
  end)

  it('keeps the retired planet ring out', function()
    for _, prototype in ipairs(prototypes) do
      assert(not string.find(prototype.filename, 'route-slot-active', 1, true),
        'ring sprite is back: ' .. prototype.name)
    end
  end)
end)
