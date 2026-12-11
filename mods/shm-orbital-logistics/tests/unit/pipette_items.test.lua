local constants = require('src.gui.modal.shared.constants')

local PLANET = 'shm-ol-planet-'

local function flags_of(prototype)
  local flags = {}
  for _, flag in ipairs(prototype.flags) do flags[flag] = true end
  return flags
end

local function stubs_of_planets()
  data = { raw = {
    planet = { nauvis = { icon = '__base__/a.png', icon_size = 64 }, vulcanus = { icons = { { icon = '__base__/b.png', size = 32 } } } },
    ['space-location'] = { aquilo = { icon = '__base__/c.png' } },
  } }
  package.loaded['src.gui.pipette_items'] = nil
  local items = require('src.gui.pipette_items')
  data = nil
  return items
end

describe('pipette item stubs', function()
  it('flags every stub as spawnable and hidden so that the remote view keeps it in the cursor', function()
    local items = stubs_of_planets()
    local kinds = { planet = false, generic = false, moon = false }
    assert_eq(#items, 3 + constants.PIPETTE_GENERICS + constants.PIPETTE_MOONS, 'one stub per location with an icon plus the pooled reserves')
    for _, prototype in ipairs(items) do
      assert_eq(prototype.type, 'item', prototype.name)
      assert_true(prototype.hidden == true, 'a stub stays out of the inventories and choosers: ' .. prototype.name)
      assert_eq(prototype.stack_size, 1, prototype.name)
      local flags = flags_of(prototype)
      assert_true(flags.spawnable == true, 'a stub without spawnable is dropped from the cursor in the remote view: ' .. prototype.name)
      if prototype.name == PLANET .. 'nauvis' or prototype.name == PLANET .. 'vulcanus' then kinds.planet = true end
      if string.sub(prototype.name, 1, #constants.PIPETTE_GENERIC) == constants.PIPETTE_GENERIC then kinds.generic = true end
      if string.sub(prototype.name, 1, #constants.PIPETTE_MOON) == constants.PIPETTE_MOON then kinds.moon = true end
    end
    assert_true(kinds.planet and kinds.generic and kinds.moon, 'planets, the generic reserve and the moon reserve are all declared')
  end)
end)
