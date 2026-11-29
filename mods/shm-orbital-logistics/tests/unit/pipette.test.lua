-- Пипетка планет (src/gui/modal/shared/pipette.lua) на заглушках игры:
-- вид предмета-заглушки читается по префиксу однозначно — планета с своей
-- иконкой по имени, заглушка запаса (спутник, планета без иконки) — по
-- записи игрока; не космическое расположение заглушки не получает.
local stubs = require('stubs.factorio')

stubs.install()

local constants = require('src.gui.modal.shared.constants')
local pipette = require('src.gui.modal.shared.pipette')

describe('the planet pipette', function()
  it('reads the location of a proxy by its prefix and keeps the pooled ones per player', function()
    prototypes = {
      item = { [constants.PIPETTE_ITEM .. 'nauvis'] = {} },
      space_location = { nauvis = {}, muluna = {}, ['moon-b'] = {}, ['mod-planet'] = {} },
    }
    game.planets = { nauvis = {}, ['mod-planet'] = {} }
    -- A planet with an icon of its own: its own item, the name in the item.
    assert_eq(pipette.proxy_for(1, 'nauvis'), constants.PIPETTE_ITEM .. 'nauvis')
    assert_eq(pipette.planet_of(constants.PIPETTE_ITEM .. 'nauvis', 1), 'nauvis')
    -- A moon: a pooled moon icon remembering the moon for this player only.
    local moon = pipette.proxy_for(1, 'muluna')
    assert_eq(moon, constants.PIPETTE_MOON .. 1)
    assert_eq(pipette.planet_of(moon, 1), 'muluna')
    assert_nil(pipette.planet_of(moon, 2))
    assert_eq(pipette.proxy_for(1, 'moon-b'), constants.PIPETTE_MOON .. 2)
    assert_eq(pipette.proxy_for(1, 'muluna'), moon)
    -- A planet without an icon of its own: the planet pool, not the moon one.
    local generic = pipette.proxy_for(1, 'mod-planet')
    assert_eq(generic, constants.PIPETTE_GENERIC .. 1)
    assert_eq(pipette.planet_of(generic, 1), 'mod-planet')
    -- A pooled proxy never reads as a planet by its number.
    assert_nil(pipette.planet_of(constants.PIPETTE_MOON .. 1, 2))
    -- Not a space location: no proxy, nothing to paste.
    assert_nil(pipette.proxy_for(1, 'moon-1'))
    assert_true(pipette.is_proxy(moon))
    assert_true(pipette.is_proxy(generic))
    assert_true(pipette.is_proxy(constants.PIPETTE_ITEM .. 'nauvis'))
    assert_false(pipette.is_proxy('iron-plate'))
  end)
end)

prototypes = nil
stubs.remove()
