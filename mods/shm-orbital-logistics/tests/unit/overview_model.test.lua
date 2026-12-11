local IRON = 'iron-plate'
local ITEM_KEY = 'iron-plate|normal'
local FORCE = 'player'

local gui = require('gui-engine.init')
local fake = require('gui-engine.tests.unit.support.fake_adapter')
local stubs = require('stubs.factorio')
local model = require('src.gui.model')
local facade = require('src.gui.engine')
local Modal = require('src.gui.modal.modal_gui')
local constants = require('src.gui.modal.shared.constants')

local function find(element, name)
  if element.name == name then return element end
  for _, child in ipairs(element.children) do
    local found = find(child, name)
    if found then return found end
  end
end

local function scene()
  stubs.install()
  local reads, stocks = {}, {}
  local force = { name = FORCE, platforms = {}, recipes = {} }
  local place = { name = 'nauvis', localised_name = 'Nauvis' }
  prototypes = {
    item = { [IRON] = { localised_name = 'Iron', stack_size = 100 }, copper = { localised_name = 'Copper', stack_size = 50 } },
    recipe = {}, space_location = { nauvis = place },
  }
  helpers = { table_to_json = function(stops) return table.concat(stops, ',') end }
  defines.logistic_member_index = { space_platform_hub_requester = 1 }
  defines.inventory.hub_main = 1
  defines.mouse_button_type = { left = 1, right = 2 }
  settings = { global = { ['shm-orbital-logistics-enabled'] = { value = false } } }
  for index = 1, 12 do
    local platform = { index = index, name = 'P' .. index, force = force, valid = true, space_location = place, scheduled_for_deletion = 0 }
    stocks[index] = 10
    platform.hub = {
      valid = true, force = force, surface = { platform = platform },
      get_inventory = function()
        return { get_contents = function()
          reads[#reads + 1] = index
          return {{ name = IRON, quality = 'normal', count = stocks[index] }}
        end }
      end,
      get_logistic_point = function() return nil end,
    }
    force.platforms[index] = platform
  end
  local items = {{ name = IRON, quality = 'normal', min = 50, pos = 1 }}
  storage.v2 = { [1] = { next_id = 2, filters = {{ id = 1, name = 'Reserve', kind = 'reserve', source = 'planet',
    from = {}, to = {}, items = items, blocks = {{ active = true, items = items }} }} } }
  local adapter, host = fake.new(1)
  local _, other_host = fake.new(2)
  local players = {{ index = 1, force = force, gui = { screen = host } }, { index = 2, force = force, gui = { screen = other_host } }}
  game.forces, game.connected_players = { [FORCE] = force }, players
  game.get_player = function(index) return players[index] end
  local data = model.create()
  local state = gui.create_state()
  storage.gui_engine, storage.model = state, data
  local engine
  local function attach()
    local create = gui.new
    gui.new = function(records, saved)
      engine = create(records, saved, adapter)
      return engine
    end
    facade.on_load()
    gui.new = create
  end
  attach()
  local function open(index)
    model.refresh_force(FORCE, players[index])
    return engine:mount(index == 1 and host or other_host, Modal.name, {
      key = constants.ROOT_KEY .. index, props = { force_name = FORCE, width = 1100, height = 800 },
    })
  end
  local function tick()
    game.tick = game.tick + 60
    if not model.refresh_all() then engine:refresh() end
  end
  return { engine = engine, data = data, state = state, adapter = adapter, host = host, other_host = other_host,
    reads = reads, stocks = stocks, open = open, tick = tick, attach = attach }
end

local function toggle(s, host, index)
  local row = assert(find(host, 'shm_ol_row_' .. index))
  assert_true(s.engine:dispatch('on_gui_click', { element = assert(find(row, 'shm_ol_row_toggle')), player_index = host.player_index }))
end

local function renders(state, component)
  local count = 0
  for _, record in pairs(state.instances) do
    if not component or record.type == component then count = count + record.renders end
  end
  return count
end

local function text_writes(element)
  local stored, count = { text = element.text }, 0
  rawset(element, 'text', nil)
  setmetatable(element, {
    __index = stored,
    __newindex = function(_, key, item)
      if key == 'text' then count = count + 1 end
      stored[key] = item
    end,
  })
  return function() return count end
end

describe('reactive platform overview', function()
  it('skips all twelve inventories and renders for a hidden balance, then updates the existing visible slot', function()
    local s = scene()
    s.tick()
    s.open(1)
    local before, created = renders(s.state), s.adapter.creates
    s.stocks[1] = 25
    s.tick()
    assert_eq(s.reads, {})
    assert_eq(renders(s.state), before)
    assert_eq(s.adapter.creates, created)

    toggle(s, s.host, 1)
    assert_eq(s.reads, { 1 })
    local function balance() return s.data.forces[FORCE].rows[1].detail.assignments[1].blocks[1].live[ITEM_KEY].stored end
    local name = 'shm_ol_v2_quota_1_1_1__slot_1'
    local slot = assert(find(s.host, name))
    local neighbour = assert(find(s.host, 'shm_ol_row_2'))
    local row_renders = renders(s.state, 'PlatformRow')
    local list_renders = renders(s.state, 'PlatformList')
    assert_eq(balance(), 25)
    s.stocks[1] = 31
    s.tick()
    assert_eq(s.reads, { 1, 1 })
    assert_eq(balance(), 31)
    assert_true(find(s.host, name) == slot)
    assert_true(find(s.host, 'shm_ol_row_2') == neighbour)
    assert_eq(renders(s.state, 'PlatformRow'), row_renders)
    assert_eq(renders(s.state, 'PlatformList'), list_renders)
    local other = game.forces[FORCE].platforms[2]
    other.name = 'Second platform'
    model.on_platform_changed_state({ platform = other })
    assert_eq(s.reads, { 1, 1 })
    assert_eq(find(neighbour, 'shm_ol_row_name').caption, 'Second platform')
  end)

  it('reads a shared visible detail once per tick and preserves each player’s expansion across closing', function()
    local s = scene()
    local first = s.open(1)
    local second = s.open(2)
    toggle(s, s.host, 1)
    assert_nil(find(s.other_host, 'shm_ol_row_detail'))
    toggle(s, s.other_host, 1)
    s.tick()
    assert_eq(s.reads, { 1, 1, 1 })
    s.engine:close(first)
    s.tick()
    assert_eq(#s.reads, 4)
    s.engine:close(second)
    s.tick()
    assert_eq(#s.reads, 4)
    s.stocks[1] = 42
    s.open(1)
    assert_eq(#s.reads, 5)
    assert_eq(s.data.forces[FORCE].rows[1].detail.assignments[1].blocks[1].live[ITEM_KEY].stored, 42)
    toggle(s, s.host, 1)
    s.tick()
    assert_eq(#s.reads, 5)
  end)

  it('highlights a newly filled slot at the end of dispatch, keeps the typed amount text and confirms the same popup after reattaching', function()
    local s = scene()
    s.open(1)
    toggle(s, s.host, 1)
    local prefix = 'shm_ol_v2_quota_1_1_1__slot_'
    local picker = assert(find(s.host, prefix .. '2_0'))
    local neighbour = assert(find(s.host, prefix .. '3_0'))
    picker.elem_value = { name = 'copper', quality = 'normal' }
    assert_true(facade.dispatch('on_gui_elem_changed', { player_index = 1, element = picker }))
    local slot = assert(find(s.host, prefix .. '2'))
    assert_true(slot.toggled)
    assert_true(neighbour.valid)
    local field = assert(find(s.host, 'shm_ol_amount_value'))
    local writes = text_writes(field)
    field.text = '17'
    local typed = writes()
    assert_true(facade.dispatch('on_gui_text_changed', { player_index = 1, element = field }))
    assert_eq(writes(), typed, 'typing must not rewrite the amount field: a script write moves the caret to the end')
    s.attach()
    assert_true(facade.popup_element(1) == find(s.host, 'shm_ol_amount'))
    assert_true(facade.confirm_amount(1))
    assert_nil(facade.popup_element(1))
    assert_false(slot.toggled)
    assert_eq(s.data.forces[FORCE].rows[1].detail.assignments[1].blocks[1].items[2].min, 17)
  end)
end)

model.attach(nil, nil)
prototypes, helpers, settings = nil, nil, nil
stubs.remove()
