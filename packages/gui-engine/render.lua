local CONSTANTS = require("gui-engine.shared.constants")
local VALUE = require("gui-engine.value")

local render = {}

local function creation_only(options, key)
  return CONSTANTS.CREATION_KEYS[key]
    or (options.type == "choose-elem-button" and CONSTANTS.SELECTION_KEYS[key])
end

local function runtime_property(options, key)
  if options.type == "slider" and key == "value" then return "slider_value" end
  return key
end

function render.valid(element) return element ~= nil and element.valid end
function render.owner(parent) return parent.player_index end
function render.visible(element, visible) if render.valid(element) then element.visible = visible end end
function render.destroy(element) if render.valid(element) then element.destroy() end end
function render.children(element) return element.children end

function render.create(parent, options)
  local parameters = {}
  for key, item in pairs(options) do
    if key ~= "style" and key ~= "location" then parameters[key] = item end
  end
  local element = parent.add(parameters)
  return element, element.style.name
end

function render.recreate(before, after)
  for key in pairs(CONSTANTS.CREATION_KEYS) do
    if not VALUE.equal(before[key], after[key]) then return true end
  end
  if after.type == "choose-elem-button" then
    for key in pairs(CONSTANTS.SELECTION_KEYS) do
      if not VALUE.equal(before[key], after[key]) then return true end
    end
  end
  return false
end

local function validate_style(mods)
  assert(not (mods.width ~= nil and (mods.minimal_width ~= nil or mods.maximal_width ~= nil)),
    "[gui-engine] ambiguous width style overrides")
  assert(not (mods.height ~= nil and (mods.minimal_height ~= nil or mods.maximal_height ~= nil)),
    "[gui-engine] ambiguous height style overrides")
  if mods.padding ~= nil then
    assert(mods.left_padding == nil and mods.right_padding == nil and mods.top_padding == nil and mods.bottom_padding == nil,
      "[gui-engine] ambiguous padding style overrides")
  end
end

function render.holds_text(element, kind, text)
  return CONSTANTS.TEXT_TYPES[kind] == true and element.text == text
end

function render.patch(element, before, after, old_mods, mods, default_style)
  validate_style(mods)
  assert(after.type ~= "slider" or after.value == nil or after.slider_value == nil,
    "[gui-engine] use slider value or slider_value, not both")
  local reset_style = before.style ~= after.style
  for key in pairs(old_mods) do if mods[key] == nil then reset_style = true end end
  for _, key in ipairs(VALUE.keys(before)) do
    if after[key] == nil and not creation_only(before, key) and key ~= "style" then
      local default = CONSTANTS.PROPERTY_DEFAULTS[key]
      local resets_to_nil = CONSTANTS.PROPERTY_NIL[key] == true
      assert(default ~= nil or resets_to_nil, "[gui-engine] unsupported property reset: " .. key)
      element[runtime_property(before, key)] = default
    end
  end
  for _, key in ipairs(VALUE.keys(after)) do
    local changed = key ~= "style" and not creation_only(after, key) and not VALUE.equal(before[key], after[key])
    if changed and not (key == "text" and render.holds_text(element, after.type, after[key])) then
      element[runtime_property(after, key)] = after[key]
    end
  end
  if reset_style then element.style = after.style or default_style end
  for _, key in ipairs(VALUE.keys(mods)) do
    if reset_style or not VALUE.equal(old_mods[key], mods[key]) then element.style[key] = mods[key] end
  end
end

function render.reorder(parent, elements)
  for index, element in ipairs(elements) do
    local current = element.get_index_in_parent()
    if current ~= index then parent.swap_children(current, index) end
  end
end

return render
