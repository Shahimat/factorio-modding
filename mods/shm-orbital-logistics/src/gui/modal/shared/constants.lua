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

return constants
