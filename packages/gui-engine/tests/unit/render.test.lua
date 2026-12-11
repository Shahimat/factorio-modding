local RENDER = require("gui-engine.render")

local function text_holder(kind, text)
  local written, values = {}, {type = kind, text = text}
  local element = setmetatable({}, {
    __index = values,
    __newindex = function(_, key, item)
      written[#written + 1] = key .. "=" .. tostring(item)
      values[key] = item
    end,
  })
  return element, written
end

describe("gui-engine native property classification", function()
  it("does not write creation-only slider parameters and maps value to slider_value", function()
    local written = {}
    local element = setmetatable({}, {__newindex = function(_, key, item)
      assert(key == "slider_value", "unsupported runtime property: " .. key)
      written[key] = item
    end})
    local initial = {type = "slider", minimum_value = 0, maximum_value = 10, value_step = 2, discrete_values = true, value = 6}
    RENDER.patch(element, {}, initial, {}, {}, "slider")
    assert_eq(written.slider_value, 6)
    local next_options = {type = "slider", minimum_value = 0, maximum_value = 10, value_step = 2, discrete_values = true, value = 8}
    RENDER.patch(element, initial, next_options, {}, {}, "slider")
    assert_eq(written.slider_value, 8)
    assert_true(RENDER.recreate(initial, {type = "slider", maximum_value = 20}))
  end)

  it("leaves textfield icon_selector and choose-elem creation values to add", function()
    local written = {}
    local element = setmetatable({}, {__newindex = function(_, key, item)
      assert(key == "text", "unsupported runtime property: " .. key)
      written[key] = item
    end})
    RENDER.patch(element, {}, {type = "textfield", icon_selector = true, text = "value"}, {}, {}, "textfield")
    assert_eq(written.text, "value")
    assert_true(RENDER.recreate({type = "textfield", icon_selector = true}, {type = "textfield", icon_selector = false}))
    RENDER.patch(element, {}, {type = "choose-elem-button", elem_type = "item", item = "iron-plate"}, {}, {}, "slot_button")
    assert_true(RENDER.recreate(
      {type = "choose-elem-button", elem_type = "item", item = "iron-plate"},
      {type = "choose-elem-button", elem_type = "item", item = "copper-plate"}))
  end)

  it("keeps the caret of a textfield by not rewriting the text it already holds", function()
    local element, written = text_holder("textfield", "Typed")
    RENDER.patch(element, {type = "textfield", text = "Typ"}, {type = "textfield", text = "Typed"}, {}, {}, "textfield")
    assert_eq(written, {}, "a script write of the text the player just typed moves the caret to the end")
    RENDER.patch(element, {type = "textfield", text = "Typed"}, {type = "textfield", text = "Renamed"}, {}, {}, "textfield")
    assert_eq(written, {"text=Renamed"})
    RENDER.patch(element, {type = "textfield", text = "Renamed"}, {type = "textfield"}, {}, {}, "textfield")
    assert_eq(written, {"text=Renamed", "text="})
  end)

  it("reads the held text only on textfield and text-box", function()
    local box, written = text_holder("text-box", "Typed")
    RENDER.patch(box, {type = "text-box", text = "Typ"}, {type = "text-box", text = "Typed"}, {}, {}, "text-box")
    assert_eq(written, {}, "a text-box keeps its caret like a textfield")
    local reads = 0
    local label = setmetatable({}, {
      __index = function() reads = reads + 1; return nil end,
      __newindex = function(_, key, item) written[#written + 1] = key .. "=" .. tostring(item) end,
    })
    RENDER.patch(label, {type = "label", text = "Typ"}, {type = "label", text = "Typed"}, {}, {}, "label")
    assert_eq(reads, 0, "the API refuses text on any other element type")
    assert_eq(written, {"text=Typed"})
  end)

  it("resets the quality mark of a sprite button to nil and refuses the reset of an unknown property", function()
    local written = {}
    local element = setmetatable({}, {__newindex = function(_, key, item)
      assert(key == "quality", "unsupported runtime property: " .. key)
      written[#written + 1] = key
      written.quality = item
    end})
    local before = {type = "sprite-button", sprite = "item/iron-plate", quality = "rare"}
    RENDER.patch(element, before, {type = "sprite-button", sprite = "item/iron-plate"}, {}, {}, "slot_button")
    assert_eq(#written, 1)
    assert_nil(written.quality)
    assert_error(function()
      RENDER.patch(element, {type = "sprite-button", sprite = "item/iron-plate", hovered_sprite = "x"},
        {type = "sprite-button", sprite = "item/iron-plate"}, {}, {}, "slot_button")
    end, "unsupported property reset")
  end)
end)
