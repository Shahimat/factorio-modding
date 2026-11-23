-- A test player in simulation never gets the startup button through the
-- normal lifecycle. Preparation calls the real renderer in the mod's
-- sandbox, not input handlers.
local open_button = require('src.gui.btn-modal-open.button')
local controller = require('prototypes.controller')
local adapter = {}

function adapter.register()
  remote.add_interface('shm-orbital-ui-tests', {
    prepare_player = function(player_index)
      local player = assert(game.get_player(player_index))
      storage.platforms = storage.platforms or {}
      storage.panel_block_collapsed = storage.panel_block_collapsed or {}
      return open_button.ensure(player).get_mod()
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
