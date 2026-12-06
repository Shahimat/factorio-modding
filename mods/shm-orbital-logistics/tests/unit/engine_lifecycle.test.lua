local stubs = require('stubs.factorio')

stubs.install()

local gui_engine = require('gui-engine.init')
local engine_api = require('src.gui.engine')
local overview = require('src.gui.model')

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

  it('migrates the old force snapshot and each player’s open row and editor mode only on a writable pass', function()
    local departure = { records_signature = 'route', departure = 2 }
    local places = { stops = {}, loop = false }
    local assignment = { index = 7, available = {{ filter = 'name', name = {'iron-plate'} }}, available_version = 3 }
    local platform = { index = 5, name = 'P', route = places, detail = { assignments = {assignment} } }
    local saved = { forces = { crew = { platforms = {platform}, departures = {[5] = departure} } } }
    local root = { type = 'Modal', props = { platforms = gui_engine.ref({'forces', 'crew', 'platforms'}) } }
    local row = { type = 'PlatformRow', root = 1, player_index = 2, key = 5, state = { expanded = true } }
    local detail = { type = 'PlatformDetail', props = { platform = platform },
      state = { selected = {[5] = 7}, editing = {[5] = 7}, picking = {}, edit_name = {[5] = 'old draft'} } }
    local passes = 0
    overview.attach({ state = { instances = {root, row, detail} }, refresh = function() passes = passes + 1 end }, saved)
    assert_nil(saved.players)
    assert_true(root.props.platforms ~= nil)
    assert_eq(passes, 0)
    overview.migrate()
    overview.migrate()
    assert_eq(passes, 1)
    assert_eq(root.props.force_name, 'crew')
    assert_nil(root.props.platforms)
    assert_eq(saved.forces.crew.ids, {5})
    assert_nil(saved.forces.crew.platforms)
    assert_eq(saved.forces.crew.rows[5].departure, departure)
    assert_eq(saved.forces.crew.rows[5].header.route, places)
    assert_eq(saved.forces.crew.rows[5].detail.assignments[7].force_name, 'crew')
    assert_eq(saved.catalogs.crew.version, 3)
    assert_eq(saved.players, { [2] = { expanded = { crew = {[5] = true} } } })
    assert_eq(detail.state, { selection = { id = 7, mode = 'name' } })
    assert_nil(row.state.expanded)
    overview.attach(nil, nil)
  end)
end)

prototypes = nil
stubs.remove()
