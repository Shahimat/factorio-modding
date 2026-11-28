-- A test player in simulation never gets the startup button through the
-- normal lifecycle. Preparation calls the real renderer in the mod's
-- sandbox, not input handlers.
local open_button = require('src.gui.btn-modal-open.button')
local apply = require('src.gui.modal.shared.apply')
local controller = require('prototypes.controller')
local own_sections = require('prototypes.own_sections')
local adapter = {}

local function platform_traces()
  local traces = {}
  for _, force in pairs(game.forces) do
    for index, platform in pairs(force.platforms) do
      if platform.valid and platform.hub and platform.hub.valid then
        local sections = platform.hub.get_logistic_sections()
        local own, groups = false, {}
        for position = 1, sections.sections_count do
          local section = sections.get_section(position)
          groups[#groups + 1] = section.group
          if section.group == own_sections.name_for(platform) then own = true end
        end
        traces[tostring(index)] = {
          unit = platform.hub.unit_number,
          own = own,
          state = storage.platforms ~= nil and storage.platforms[index] ~= nil,
          orbit = storage.orbit ~= nil and storage.orbit[index] ~= nil,
          groups = groups,
        }
      end
    end
  end
  return traces
end

function adapter.register()
  remote.add_interface('shm-orbital-ui-tests', {
    prepare_player = function(player_index)
      local player = assert(game.get_player(player_index))
      storage.platforms = storage.platforms or {}
      storage.panel_block_collapsed = storage.panel_block_collapsed or {}
      return open_button.ensure(player).get_mod()
    end,
    -- Dev-only probes for e2e scenarios: the v2 filter registry, the
    -- directed-depot states and the legacy traces of every platform as JSON.
    debug_v2 = function()
      local depot_states = {}
      for unit_number, state in pairs(storage.depot_hubs or {}) do
        depot_states[tostring(unit_number)] = { entries = #state.entries, cursor = state.cursor }
      end
      local function from_names(set)
        local names = {}
        for name in pairs(set or {}) do names[#names + 1] = name end
        table.sort(names)
        return table.concat(names, ",")
      end
      local out = { v2 = {}, depot_hubs = depot_states, platforms = platform_traces() }
      for index, entry in pairs(storage.v2 or {}) do
        local filters = {}
        for id, filter in pairs(entry.filters) do
          filters[#filters + 1] = { id = id, name = filter.name, kind = filter.kind,
            from = from_names(filter.from), source = filter.source, supply = filter.supply, proxy = filter.proxy,
            items = filter.items, blocks = filter.blocks }
        end
        out.v2[tostring(index)] = { next_id = entry.next_id, filters = filters }
      end
      return helpers.table_to_json(out)
    end,
    -- Dev-only: a filter patch through the same production path as the row
    -- (registry first, then the model rebuild in the same tick). The native
    -- run cannot type text or pick a slot item, so a rename or a kind change
    -- is sent here, never into the handlers.
    debug_filter = function(player_index, platform_index, patch)
      apply.filter_patch(assert(game.get_player(player_index)), platform_index, patch.id, patch)
    end,
    -- Dev-only: a slot drag and a group link through the production path —
    -- the native driver has no mouse-down/mouse-up and no drop-down choice.
    debug_board_move = function(player_index, platform_index, id, block, from, to)
      apply.board_move(assert(game.get_player(player_index)), platform_index, id, block, from, to)
    end,
    -- Dev-only: the typed group name through the production confirm path of
    -- the change-group window — the native driver cannot type.
    debug_group = function(player_index, platform_index, id, block, name, whole)
      local player = assert(game.get_player(player_index))
      apply.group_set(player, platform_index, id, block, name, whole == true)
      apply.close_amount(player_index)
    end,
    -- Factorio permits this write only inside the mod owning the setting.
    -- The engine delivers the real setting-change event; no handler is called.
    set_enabled = function(value)
      assert(type(value) == 'boolean', 'Expected a boolean setting value')
      settings.global[controller.SETTING] = { value = value }
    end,
  })
end

return adapter
