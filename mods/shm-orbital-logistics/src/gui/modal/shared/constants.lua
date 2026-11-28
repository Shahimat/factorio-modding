-- Shared constants of the platform modal. Locale prefix has no trailing dot:
-- it is concatenated with a key at the call site.
local constants = {}

constants.PREFIX = 'shm-orbital-logistics'

-- The modal window element name in player.gui.screen; the open button name
-- belongs to btn-modal-open.
constants.NAME = 'shm_ol_overview'

-- Root key of the modal instance in engine storage, per player.
constants.ROOT_KEY = 'shm_ol_modal'

-- storage.model root key with per-force data.
constants.MODEL_FORCES = 'forces'

-- Types of a v2 filter, in the order of the type strip.
constants.KINDS = { 'reserve', 'transport', 'depot' }

-- Glyph of each filter type: the mod's own art (npm run orbital-art).
constants.KIND_SPRITES = {
  reserve = 'shm-ol-kind-reserve',
  transport = 'shm-ol-kind-transport',
  depot = 'shm-ol-kind-depot',
}

-- The rename pencil of a filter row: the game's own rename icon.
constants.SPRITE_EDIT = 'utility/rename_icon'

-- The add button of the filter list header: the game's own plus.
constants.SPRITE_ADD = 'utility/add'

-- The remove button of a filter row: the game's trash on a red slot.
constants.SPRITE_REMOVE = 'utility/trash_white'
constants.STYLE_REMOVE = 'red_slot_button'

-- The custom input that reports a left button press on a board slot: the
-- press starts a drag, the game's own click only arrives on release.
constants.INPUT_DRAG = 'shm-ol-filter-drag'

-- The custom input bound to Enter: confirms the open amount window
-- whatever has the focus (the game's own confirm event needs the field).
constants.INPUT_CONFIRM = 'shm-ol-confirm'

return constants
