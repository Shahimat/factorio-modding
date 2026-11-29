-- Жизненный цикл gui (src/gui/engine.lua) на заглушках игры: сохранение без
-- хранилища мода (мод поставили в существующий сейв) загружается, при смене
-- конфигурации хранилище появляется.
local stubs = require('stubs.factorio')

stubs.install()

local gui_engine = require('gui-engine.init')
local engine_api = require('src.gui.engine')

describe('the gui engine lifecycle', function()
  it('loads a save without the gui storage of the mod', function()
    storage = {}
    engine_api.on_load()
    assert_nil(storage.model)
    assert_nil(storage.gui_engine)
  end)

  it('creates the gui storage on a configuration change and keeps an existing one', function()
    storage = {}
    engine_api.on_configuration_changed()
    assert_eq(type(storage.model), 'table')
    assert_eq(type(storage.gui_engine), 'table')
    local state = gui_engine.create_state()
    local model = { forces = {} }
    storage = { gui_engine = state, model = model }
    engine_api.on_configuration_changed()
    assert_eq(storage.model, model)
    assert_eq(storage.gui_engine, state)
  end)
end)

prototypes = nil
stubs.remove()
