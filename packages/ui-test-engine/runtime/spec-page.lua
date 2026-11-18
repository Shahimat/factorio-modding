local LOCATOR = require("locator")
local ROLES = {button = {button = true, ["sprite-button"] = true}, textbox = {textfield = true, ["text-box"] = true},
  slider = {slider = true}, checkbox = {checkbox = true}, label = {label = true}}

local page = {}

local function walk(root, result)
  for _, child in ipairs(root.children) do result[#result + 1] = child; walk(child, result) end
end

local function enabled(element, property)
  while element do
    if not element.valid or not element[property] then return false end
    element = element.parent
  end
  return true
end

function page.new(player, emit, observed, clock, capture_role)
  assert(capture_role == nil or capture_role == "before" or capture_role == "after", "[e2e] invalid configured capture role")
  local backend = {playerIndex = player.index, emit = emit, tick = clock}
  local clicking
  local requested_capture
  local function find(description)
    if description.kind == "nth" then
      local matches = find(description.parent)
      return matches[description.index + 1] and {matches[description.index + 1]} or {}
    end
    local candidates, result = {}, {}
    local parents = description.parent and find(description.parent) or {player.gui.screen}
    for _, parent in ipairs(parents) do walk(parent, candidates) end
    for _, element in ipairs(candidates) do
      local matched = description.kind == "id" and element.name == description.name
      if description.kind == "text" then matched = element.caption == description.text end
      if description.kind == "role" then
        assert(ROLES[description.role], "[e2e] unsupported role: " .. tostring(description.role))
        matched = ROLES[description.role][element.type]
          and (description.name == nil or element.caption == description.name)
      end
      if matched then result[#result + 1] = element end
    end
    return result
  end
  function backend.read(description, property)
    local matches = find(description)
    if property == "count" then return #matches end
    assert(#matches <= 1, "[e2e] strict locator matched multiple elements")
    if property == "visible" then return #matches == 1 and enabled(matches[1], "visible") end
    assert(#matches == 1, "[e2e] locator did not find an element")
    local element = matches[1]
    if property == "enabled" then return enabled(element, "enabled") end
    if property == "text" then return element.caption end
    if property == "value" then
      if element.type == "slider" then return element.slider_value end
      if element.type == "choose-elem-button" then return element.elem_value end
      return element.text
    end
    error("[e2e] unsupported locator property: " .. tostring(property))
  end
  function backend.cancel()
    if clicking then LOCATOR.clear(clicking.target); clicking = nil end
  end
  function backend.click(description, step)
    if not clicking then
      local matches = find(description)
      assert(#matches <= 1, "[e2e] strict click locator matched multiple elements")
      if #matches == 0 or not enabled(matches[1], "visible") or not enabled(matches[1], "enabled") then return false end
      local element = matches[1]
      -- Всегда адресуем конкретный элемент: глобальный caption может совпасть вне scope.
      clicking = {element = element, target = LOCATOR.prepare(element), prepared = clock(), sequence = #observed,
        owner = element.get_mod(), name = element.name, step = step}
      return false
    end
    if not clicking.located and clock() > clicking.prepared then
      local position = LOCATOR.position(clicking.target)
      if not game.simulation.move_cursor{position = position, speed = 1000} then return false end
      clicking.located = clock()
      emit{type = "located", position = position, step = step}
      return false
    end
    if not clicking.sent and clicking.located and clock() > clicking.located then
      clicking.sequence = #observed
      game.simulation.mouse_click()
      clicking.sent = clock()
      emit{type = "input", action = "mouse_click", step = step}
      return false
    end
    if clicking.sent then
      for index = clicking.sequence + 1, #observed do
        local event = observed[index]
        if event.element == clicking.element and event.player_index == player.index then
          game.simulation.move_cursor{position = {1000, 1000}, speed = 10000}
          backend.cancel()
          return true
        end
      end
    end
    return false
  end
  function backend.capture(role)
    assert(role == "before" or role == "after", "[e2e] capture role must be before or after")
    assert(capture_role == nil or role == capture_role, "[e2e] capture role differs from configured terminal snapshot")
    assert(requested_capture == nil or requested_capture == role, "[e2e] only one terminal capture per process")
    if not requested_capture then
      requested_capture = role
      emit{type = "capture-request", role = role}
    end
    -- Это terminal request, не ACK: GUI больше не меняется до конца процесса.
    return true
  end
  return backend
end

return page
