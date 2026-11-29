local inputs = require('src.gui.custom_inputs')
local constants = require('src.gui.modal.shared.constants')

local function input(name)
  for _, candidate in ipairs(inputs) do
    if candidate.name == name then
      return candidate
    end
  end
  return nil
end

describe('GUI custom inputs', function()
  it('binds the drag press to the left mouse button as a lua input that lets the click through', function()
    local drag = assert(input('shm-ol-filter-drag'))
    assert_eq(drag.type, 'custom-input')
    assert_eq(drag.key_sequence, 'mouse-button-1')
    assert_eq(drag.action, 'lua')
    assert_eq(drag.consuming, 'none')
  end)

  it('binds Enter, with the numpad Enter as the alternative, without taking the key from the game', function()
    local confirm = assert(input('shm-ol-confirm'))
    assert_eq(confirm.type, 'custom-input')
    assert_eq(confirm.key_sequence, 'RETURN')
    assert_eq(confirm.alternative_key_sequence, 'KP_ENTER')
    assert_eq(confirm.action, 'lua')
    assert_eq(confirm.consuming, 'none')
  end)

  it('the data stage carries exactly the three inputs the runtime names', function()
    assert_eq(#inputs, 3)
    assert_eq(constants.INPUT_DRAG, 'shm-ol-filter-drag')
    assert_eq(constants.INPUT_CONFIRM, 'shm-ol-confirm')
    assert_eq(constants.INPUT_PIPETTE, 'shm-ol-pipette')
  end)

  it('binds the pipette to Q without taking the key from the game', function()
    local pipette = assert(input('shm-ol-pipette'))
    assert_eq(pipette.type, 'custom-input')
    assert_eq(pipette.key_sequence, 'Q')
    assert_eq(pipette.action, 'lua')
    assert_eq(pipette.consuming, 'none')
  end)
end)
