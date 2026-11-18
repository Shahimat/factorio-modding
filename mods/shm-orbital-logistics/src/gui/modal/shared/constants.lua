-- Shared constants of the platform modal. gui-engine library sources live in
-- gui-engine/ and are required by its own directory name.
local constants = {}

constants.L = 'shm-orbital-logistics.'

-- The modal window element name in player.gui.screen; the open button name
-- belongs to btn-modal-open.
constants.NAME = 'shm_ol_overview'

-- Root key of the modal instance in engine storage, per player.
constants.ROOT_KEY = 'shm_ol_modal'

-- storage.model root key with per-force data.
constants.MODEL_FORCES = 'forces'

return constants
