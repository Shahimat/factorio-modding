local OWNER = 'shm-orbital-logistics'
local stubs = require('stubs.factorio')

stubs.install()
script.mod_name = OWNER

local legacy_cleanup = require('src.gui.legacy_cleanup')

local function element(owner, name)
  local element = { name = name, owner_checks = 0, destroyed = 0 }
  function element.get_mod()
    element.owner_checks = element.owner_checks + 1
    return owner
  end
  function element.destroy()
    element.destroyed = element.destroyed + 1
  end
  return element
end

local function layer(children)
  local layer = { children = {} }
  for name, child in pairs(children) do
    layer[name] = child
    layer.children[#layer.children + 1] = child
  end
  function layer.destroy()
    error('a root layer was destroyed')
  end
  return layer
end

local function untouched(elements)
  for _, item in ipairs(elements) do
    assert_eq({ item.destroyed, item.owner_checks }, { 0, 0 }, 'a live element was touched')
  end
end

describe('the roots left by old versions', function()
  it('removes its own roots from every existing player of the sparse table, offline included, and keeps the live GUI', function()
    local kept, removed = {}, {}
    local function player(index, connected)
      local function live(name, owner)
        local item = element(owner or OWNER, name)
        kept[#kept + 1] = item
        return item
      end
      local function root(name)
        local item = element(OWNER, name)
        removed[#removed + 1] = item
        return item
      end
      local relative = layer{ shm_ol_panel = root('shm_ol_panel'), shm_ol_hub_hint = live('shm_ol_hub_hint') }
      local screen = layer{
        shm_ol_panel = root('shm_ol_panel'), shm_ol_lines = root('shm_ol_lines'),
        shm_ol_overview = live('shm_ol_overview'), shm_ol_amount_1 = live('shm_ol_amount_1'),
        shm_ol_group_1 = live('shm_ol_group_1'), other_mod_window = live('other_mod_window', 'other-mod'),
      }
      local button = live('shm_ol_overview_button')
      local top = layer{ mod_gui_top_frame = { mod_gui_inner_frame = { shm_ol_overview_button = button } } }
      return { index = index, connected = connected, gui = { relative = relative, screen = screen, top = top } }
    end
    game.players = { [2] = player(2, true), [5] = player(5, false) }
    legacy_cleanup.remove_all()
    assert_eq(#removed, 6)
    for _, item in ipairs(removed) do
      assert_eq({ item.destroyed, item.owner_checks }, { 1, 1 }, 'a root of the old versions was left behind')
    end
    assert_eq(#kept, 12)
    untouched(kept)
  end)

  it('keeps a root of the same name that another mod or the scenario script owns', function()
    local foreign, scenario = {}, {}
    local function player(index, owner, target)
      local function root(name)
        local item = element(owner, name)
        target[#target + 1] = item
        return item
      end
      local gui = {
        relative = layer{ shm_ol_panel = root('shm_ol_panel') },
        screen = layer{ shm_ol_panel = root('shm_ol_panel'), shm_ol_lines = root('shm_ol_lines') },
        top = layer{},
      }
      return { index = index, gui = gui }
    end
    game.players = { [3] = player(3, 'other-mod', foreign), [7] = player(7, nil, scenario) }
    legacy_cleanup.remove_all()
    assert_eq(#foreign, 3)
    assert_eq(#scenario, 3)
    for _, list in ipairs({ foreign, scenario }) do
      for _, item in ipairs(list) do
        assert_eq({ item.destroyed, item.owner_checks }, { 0, 1 })
      end
    end
  end)

  it('leaves a map without old roots untouched', function()
    local kept = {}
    local function live(name)
      local item = element(OWNER, name)
      kept[#kept + 1] = item
      return item
    end
    local button = live('shm_ol_overview_button')
    local relative = layer{ shm_ol_hub_hint = live('shm_ol_hub_hint') }
    local screen = layer{ shm_ol_overview = live('shm_ol_overview'), shm_ol_amount_1 = live('shm_ol_amount_1') }
    local top = layer{ mod_gui_top_frame = { mod_gui_inner_frame = { shm_ol_overview_button = button } } }
    game.players = { [4] = { index = 4, gui = { relative = relative, screen = screen, top = top } } }
    legacy_cleanup.remove_all()
    assert_eq(#kept, 4)
    untouched(kept)
  end)
end)

stubs.remove()
