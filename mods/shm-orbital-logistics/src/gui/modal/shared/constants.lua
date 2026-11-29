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

-- The custom input bound to Q: the game's pipette key over the planets of
-- the route and the pickers and over the items of the board.
constants.INPUT_PIPETTE = 'shm-ol-pipette'

-- The hidden item "planet icon" of the planet pipette: the name is this
-- prefix plus the name of the planet or space location with an icon
-- (src/gui/pipette_items.lua). The prefixes of the three item kinds do not
-- start with each other: the kind of a proxy is read by its prefix.
constants.PIPETTE_ITEM = 'shm-ol-planet-'

-- The hidden items "moon icon" of the planet pipette — a pool for the moons
-- the game creates at runtime out of a planet procession: the name is this
-- prefix plus a number; which moon is in the hand is remembered per player.
constants.PIPETTE_MOON = 'shm-ol-pipette-moon-'
constants.PIPETTE_MOONS = 16

-- The hidden items "planet icon" for planets without an icon of their own
-- (a modded planet): a pool as well.
constants.PIPETTE_GENERIC = 'shm-ol-pipette-planet-'
constants.PIPETTE_GENERICS = 16

return constants
