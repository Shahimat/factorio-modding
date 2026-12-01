local constants = {}

constants.PREFIX = 'shm-orbital-logistics'
constants.NAME = 'shm_ol_overview'
constants.ROOT_KEY = 'shm_ol_modal'
constants.MODEL_FORCES = 'forces'

constants.KINDS = { 'reserve', 'transport', 'depot' }
constants.KIND_SPRITES = {
  reserve = 'shm-ol-kind-reserve',
  transport = 'shm-ol-kind-transport',
  depot = 'shm-ol-kind-depot',
}

constants.SPRITE_EDIT = 'utility/rename_icon'
constants.SPRITE_ADD = 'utility/add'
constants.SPRITE_REMOVE = 'utility/trash_white'
constants.STYLE_REMOVE = 'red_slot_button'

constants.INPUT_DRAG = 'shm-ol-filter-drag'
constants.INPUT_CONFIRM = 'shm-ol-confirm'
constants.INPUT_PIPETTE = 'shm-ol-pipette'

constants.PIPETTE_ITEM = 'shm-ol-planet-'
constants.PIPETTE_MOON = 'shm-ol-pipette-moon-'
constants.PIPETTE_MOONS = 16
constants.PIPETTE_GENERIC = 'shm-ol-pipette-planet-'
constants.PIPETTE_GENERICS = 16

return constants
