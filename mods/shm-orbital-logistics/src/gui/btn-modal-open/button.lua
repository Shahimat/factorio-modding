-- The modal-open button: a sprite button in the shared mod-gui frame, like
-- Helmod's. Imperative on purpose — it lives outside the reactive modal.

local mod_gui = require('mod-gui')

local button = {}

button.NAME = 'shm_ol_overview_button'
local L = 'shm-orbital-logistics.'

-- Player index -> the button got its look in this session. The look is
-- applied when the button appears and once after a load: re-assigning the
-- style every tick cleared and rebuilt the mod-gui frame 60 times a second
-- and could close a vanilla item chooser opened next to the modal.
local styled = {}

function button.ensure(player)
  -- Saves older than mod-gui keep a standalone button directly in gui.top.
  -- The shared frame and other mods' buttons are left alone.
  local legacy = player.gui.top[button.NAME]
  if legacy and legacy.get_mod() == script.mod_name then
    legacy.destroy()
  end
  local flow = mod_gui.get_button_flow(player)
  local open = flow[button.NAME]
  if open == nil then
    open = flow.add({
      type = 'sprite-button',
      name = button.NAME,
      sprite = 'shm-ol-gui-button',
    })
    styled[player.index] = nil
  end
  if not styled[player.index] then
    -- Assigning a style also resets old runtime size overrides.
    open.style = 'shm_ol_mod_button'
    open.style.size = 37
    open.style.padding = -2
    open.sprite = 'shm-ol-gui-button'
    open.tooltip = { L .. 'overview-open' }
    styled[player.index] = true
  end
  return open
end

function button.ensure_all()
  for _, player in pairs(game.players) do
    button.ensure(player)
  end
end

--- Dev-игра и тестовый test player не получают кнопку обычным lifecycle —
--- Factorio создаёт её только в on_created.
function button.on_player_created(event)
  local player = game.get_player(event.player_index)
  if player then
    button.ensure(player)
  end
end

return button
