local VALUE = require("gui-engine.value")
local RENDER = require("gui-engine.render")

local fake = {}

function fake.new(player_index)
  local adapter = {writes = 0, creates = 0}
  local parent = {object_name = "LuaGuiElement", valid = true, player_index = player_index or 1, children = {}}

  function adapter.valid(element) return element ~= nil and element.valid end
  function adapter.owner(element) return element.player_index end
  function adapter.create(host, options)
    adapter.creates = adapter.creates + 1
    local element = {
      object_name = "LuaGuiElement", valid = true, player_index = host.player_index,
      parent = host, children = {}, style = {name = options.type}, type = options.type,
    }
    host.children[#host.children + 1] = element
    return element, options.type
  end
  function adapter.patch(element, before, after, old_mods, mods)
    if before.style ~= after.style then
      element.style.name = after.style or element.type
      adapter.writes = adapter.writes + 1
    end
    for key, item in pairs(after) do
      local changed = key ~= "style" and not VALUE.equal(before[key], item)
      if changed and not (key == "text" and RENDER.holds_text(element, after.type, item)) then
        element[key] = VALUE.copy(item)
        adapter.writes = adapter.writes + 1
      end
    end
    for key in pairs(before) do
      if key ~= "style" and after[key] == nil then element[key] = nil; adapter.writes = adapter.writes + 1 end
    end
    for key, item in pairs(mods) do
      if not VALUE.equal(old_mods[key], item) then
        element.style[key] = VALUE.copy(item)
        adapter.writes = adapter.writes + 1
      end
    end
  end
  function adapter.visible(element, visible)
    if adapter.valid(element) then element.visible = visible; adapter.writes = adapter.writes + 1 end
  end
  function adapter.destroy(element)
    if not adapter.valid(element) then return end
    for index = #element.children, 1, -1 do adapter.destroy(element.children[index]) end
    element.valid = false
    if element.parent then
      for index, child in ipairs(element.parent.children) do
        if child == element then table.remove(element.parent.children, index); break end
      end
    end
    adapter.writes = adapter.writes + 1
  end
  function adapter.reorder(host, children) host.children = children end
  function adapter.children(element) return element.children end
  adapter.recreate = RENDER.recreate
  return adapter, parent
end

return fake
