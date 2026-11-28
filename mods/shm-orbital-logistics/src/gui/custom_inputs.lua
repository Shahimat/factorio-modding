-- Custom inputs of the mod's GUI (data stage): the left mouse button press
-- that starts a drag of a board slot, and Enter that confirms the open
-- amount window. Pure list without game access; the data stage entry hands
-- it to data:extend. The drag input keeps its default binding — a rebinding
-- in the controls settings would leave the drag without a press signal. The
-- confirm input follows the binding the player sees in the controls
-- settings; the game still handles the key itself (a focused text field
-- confirms as before).
return {
  {
    type = 'custom-input',
    name = 'shm-ol-filter-drag',
    key_sequence = 'mouse-button-1',
    action = 'lua',
    consuming = 'none',
  },
  {
    type = 'custom-input',
    name = 'shm-ol-confirm',
    key_sequence = 'RETURN',
    alternative_key_sequence = 'KP_ENTER',
    action = 'lua',
    consuming = 'none',
  },
}
