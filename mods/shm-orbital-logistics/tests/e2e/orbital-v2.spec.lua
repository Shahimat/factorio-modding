local scenario = {
  name = "orbital-v2",
  capture = {before = 340},
  result_at = 4480,
  deadline = {before = 1800, complete = 18000}
}
local OWNER = "shm-orbital-logistics"
local MARKER_TAG, MARKER_SPAN = 2 ^ 29, 2 ^ 13
local SIGNALS = {
  reserve = {hold = "signal-battery-full", req = "signal-battery-low"},
  transport = {hold = "signal-lock", req = "signal-unlock"},
  depot = {hold = "signal-hourglass", req = "signal-input"},
}
local SERVICE_MARK = "⚙ Orbital Logistics"
local PLAIN_RESERVE = "Plain reserve"
local PLAIN_DEPOT = "Plain depot"
local SEEDED_GROUP = SERVICE_MARK .. " — v2 seeded negative"
local LOOP_STOPS = {
  "nauvis", "vulcanus", "nauvis", "fulgora", "nauvis", "gleba", "nauvis", "aquilo",
  "nauvis", "vulcanus", "nauvis", "fulgora", "nauvis", "gleba", "nauvis", "vulcanus",
}
local platform
local hub
local plain
local plain_hub
local loop
local negative
local renamed_caption
local transport_status
local interim = {}
local amount_location
local rejected_at

local planet_view
local hub_view
local pick_view
local pick_closed
local picked_view
local inactive_view
local inactive_click
local inactive_closed
local inactive_since
local drag_view
local quality_view
local quality_window
local quality_closed
local quality_changed
local pipette_planet
local pipette_place
local pipette_replace
local pipette_released
local pipette_unknown
local pipette_character
local pipette_character_cleared
local pipette_item_early
local pipette_item_view
local pipette_item_kept
local pipette_item_free
local pipette_item_taken
local pipette_item_placed
local pipette_item_slot
local pipette_item_window
local pipette_item_hand
local pipette_item_cleared
local pipette_item_stocked
local pipette_item_stock
local pipette_close_taken
local pipette_close_cleared
local pipette_close_hidden
local pipette_reopened
local pipette_own_inserted
local pipette_own_before
local pipette_own_taken
local pipette_own_back
local pipette_missing
local pipette_missing_stock
local pipette_missing_cleared
local pipette_missing_after
local drag_character_hand
local drag_character_released
local drag_character_moved
local drag_back_hand
local drag_character_back
local drag_character_hand_end
local drag_character_stock
local drag_cancel_view
local drag_window_kept
local drag_window_slot
local drag_window_expired
local drag_window_stock
local remote_drag_hand
local remote_drag_released
local remote_drag_stock
local remote_cancel_view
local remote_cancel_stock
local remote_window_kept
local remote_window_slot
local remote_window_expired
local pipette_item_stock_before
local pipette_item_stock_after
local reserve_request
local reserve_hold
local rename_writes
local force_groups
local depot_tooltip
local LOCATOR = require("locator")
local create_planet_stock = require("__shm-orbital-logistics__/tests/e2e/support/planet_stock")
local reorder = require("__shm-orbital-logistics__/tests/e2e/support/reorder")
local planet_stock
local aim = {}

local function name_of(value)
  return type(value) == "string" and value or value and value.name or nil
end

local function atom(value)
  return value == nil and "<nil>" or value
end

local function find(root, name)
  if not (root and root.valid) then return nil end
  if root.name == name then return root end
  for _, child in pairs(root.children) do
    local found = find(child, name)
    if found then return found end
  end
end

local function hand(player)
  return remote.call("shm-orbital-ui-tests", "debug_cursor_hand", player.index)
end

local function stock(player, name)
  return remote.call("shm-orbital-ui-tests", "debug_inventory_quality", player.index, name)
end

local function modal_visible(player)
  local frame = player.gui.screen.shm_ol_overview
  return frame ~= nil and frame.visible
end

local function hover(element)
  if aim.target then LOCATOR.clear(aim.target) end
  aim.target = LOCATOR.prepare(element)
  assert(game.simulation.move_cursor{position = LOCATOR.position(aim.target), speed = 1000}, "Cursor did not reach the target")
end

local function press_q()
  game.simulation.control_press{ control = "pipette", notify = true }
end

local function unhover()
  if not aim.target then return end
  LOCATOR.clear(aim.target)
  aim.target = nil
end

local function click()
  game.simulation.mouse_click()
  unhover()
end

local function card(player, value)
  return assert(find(player.gui.screen.shm_ol_overview, "shm_ol_row_" .. value.index), "Production platform row is missing")
end

local function title_label(player)
  local bar = assert(find(player.gui.screen.shm_ol_overview, "shm_ol_title_bar"), "Title bar is missing")
  for _, child in pairs(bar.children) do
    if child.type == "label" then return child end
  end
  return assert(nil, "Title label is missing")
end

local function block_label(player, value)
  return assert(find(card(player, value), "shm_ol_v2_block_name_" .. value.index .. "_1_1"), "Block label is missing")
end

local function add_group(player, value)
  return assert(find(card(player, value), "shm_ol_v2_group_add_" .. value.index .. "_1"), "Add group button is missing")
end

local function row_toggle(player, value)
  return assert(find(card(player, value), "shm_ol_row_toggle"), "Row toggle is missing")
end

local function element(player, name)
  return assert(find(card(player, platform), name), "Production control is missing: " .. name)
end

local function assignment_row_count(root, index)
  local count = 0
  if not (root and root.valid) then return count end
  for _, child in pairs(root.children) do
    if type(child.name) == "string" and string.match(child.name, "^shm_ol_assignment_" .. index .. "_%d+$") then
      count = count + 1
    end
    count = count + assignment_row_count(child, index)
  end
  return count
end

local function check(list, name, expected, actual)
  list[#list + 1] = {name = name, expected = expected, actual = actual}
end

local function child_types(element, grip)
  local kinds = {}
  for _, child in ipairs(element.children) do kinds[#kinds + 1] = child == grip and 'grip' or child.type end
  return table.concat(kinds, ",")
end

local function source_states(player)
  local group = find(card(player, platform), "shm_ol_v2_source_" .. platform.index .. "_1")
  if not group then return "<missing>" end
  local states = {}
  for _, child in ipairs(group.children) do states[#states + 1] = tostring(child.state) end
  return table.concat(states, ",")
end

local function board_slot(root, prefix, row)
  if not (root and root.valid) then return nil end
  local filled = "^" .. prefix .. "__slot_" .. row .. "$"
  local empty = "^" .. prefix .. "__slot_" .. row .. "_%d+$"
  for _, child in pairs(root.children) do
    if type(child.name) == "string" and (string.match(child.name, filled) or string.match(child.name, empty)) then
      return child
    end
    local found = board_slot(child, prefix, row)
    if found then return found end
  end
  return nil
end

local function board_slot_count(root, prefix)
  local count = 0
  if not (root and root.valid) then return count end
  for _, child in pairs(root.children) do
    if type(child.name) == "string" and string.match(child.name, "^" .. prefix .. "__slot_%d+_?%d*$") then
      count = count + 1
    end
    count = count + board_slot_count(child, prefix)
  end
  return count
end

local function tooltip_text(value)
  if type(value) ~= "table" then return tostring(value) end
  if value[1] ~= "" then return "{" .. value[1] .. "}" end
  local parts = {}
  for index = 2, #value do parts[#parts + 1] = tooltip_text(value[index]) end
  return table.concat(parts)
end

local function check_stock_lines(checks, name, slot, stored, incoming, on_planet)
  local text = tooltip_text(slot and slot.tooltip)
  local expected = table.concat({
    "{description.logistic-request-tooltip-satisfaction}{colon} " .. stored,
    "{entity-status.on-the-way}{colon} " .. incoming,
    "{description.logistic-request-tooltip-on-planet}{colon} " .. on_planet,
    "{shm-orbital-logistics.board-slot-tooltip}",
  }, "\n")
  check(checks, name, expected, text:match("^[^\n]+\n(.*)$") or text)
end

local function native_item_tooltip(slot)
  local tip = slot and slot.elem_tooltip
  if not tip then return "<missing>" end
  return tostring(tip.type) .. "/" .. tostring(tip.name)
end

local function picker_add(root, prefix)
  if not (root and root.valid) then return nil end
  for _, child in pairs(root.children) do
    if type(child.name) == "string" and string.sub(child.name, 1, #prefix + 6) == prefix .. "__add_" then
      return child
    end
    local found = picker_add(child, prefix)
    if found then return found end
  end
  return nil
end

local function slot_style(root, prefix, row)
  local slot = board_slot(root, prefix, row)
  return slot and slot.style and slot.style.name or "<missing>"
end

local function marks(value)
  local found, sections = {}, value.hub.get_logistic_sections()
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    local slot = section.get_slot(1)
    local signal = slot and slot.value
    if section.is_manual and signal and signal.type == "virtual" and slot.min >= MARKER_TAG and slot.min < 2 * MARKER_TAG then
      local rest = slot.min - MARKER_TAG
      local platform_index, id = math.floor(rest / MARKER_SPAN), rest % MARKER_SPAN
      if platform_index == value.index then
        for kind, roles in pairs(SIGNALS) do
          for base, name in pairs(roles) do
            if signal.name == name then
              local item = section.get_slot(2)
              local place = base == "req" and name_of(item and item.import_from) or nil
              found[#found + 1] = { id = id, kind = kind, base = base, place = place, section = section,
                text = id .. " " .. kind .. " " .. base .. (place and " " .. place or "") }
            end
          end
        end
      end
    end
  end
  table.sort(found, function(a, b) return a.text < b.text end)
  return found
end

local function marks_of(value)
  local texts = {}
  for _, own in ipairs(marks(value)) do texts[#texts + 1] = own.text end
  return table.concat(texts, "|")
end

local function section_of(value, id, base, place)
  for _, own in ipairs(marks(value)) do
    if own.id == id and own.base == base and (base ~= "req" or own.place == place) then return own.section end
  end
  return nil
end

local function slot_json(value, id, base, place, item_name)
  local section = section_of(value, id, base, place)
  if not section then return "<missing>" end
  for _, slot in pairs(section.filters) do
    if slot.value and slot.value.name == item_name then
      return helpers.table_to_json({
        atom(slot.value.name), atom(slot.min), atom(slot.request_from or "planet"),
        atom(slot.import_from and slot.import_from.name or nil)
      })
    end
  end
  return "<no " .. item_name .. ">"
end

local function hub_slot_quality(value, base, place, item_name)
  local list = {}
  for _, own in ipairs(marks(value)) do
    if own.base == base and (base ~= "req" or own.place == place) then
      for _, slot in pairs(own.section.filters) do
        if slot.value and slot.value.name == item_name then
          list[#list + 1] = tostring(slot.value.quality or "normal") .. "/" .. tostring(slot.min)
        end
      end
    end
  end
  table.sort(list)
  return #list > 0 and table.concat(list, ",") or "<none>"
end

local function service_groups(value)
  local count = 0
  for _, name in ipairs(value.hub.force.get_logistic_groups()) do
    if string.sub(name, 1, #SERVICE_MARK) == SERVICE_MARK then count = count + 1 end
  end
  return count
end

local function service_sections_named(value)
  local count = 0
  for _, own in ipairs(marks(value)) do
    if own.section.group ~= "" then count = count + 1 end
  end
  return count
end

local function seed_service_group(value)
  if negative and not value.hub.force.get_logistic_group(SEEDED_GROUP) then
    value.hub.force.create_logistic_group(SEEDED_GROUP)
  end
end

local function assignment_tooltip(player, id)
  local button = find(card(player, platform), "shm_ol_assignment_name_" .. platform.index .. "_" .. id)
  local tip = button and button.tooltip or nil
  if type(tip) ~= "table" then
    return "<missing>: " .. tostring(tip)
  end
  return tostring(tip[1]) .. "/" .. tostring(tip[2] and tip[2][1])
end

local function status_key(root)
  local label = find(root, "shm_ol_assignment_status")
  return label and label.caption[4] and label.caption[4][1] or "<missing>"
end

local function probe()
  return helpers.json_to_table(remote.call("shm-orbital-ui-tests", "debug_v2"))
end

local function group_items(name)
  local group = hub.force.get_logistic_group(name)
  if not group then return "<missing>" end
  local list = {}
  for slot, filter in pairs(group.filters) do
    list[#list + 1] = (filter.value and filter.value.name or "?") .. "@" .. slot .. "/" .. tostring(filter.min)
  end
  table.sort(list)
  return table.concat(list, ",")
end

local function hub_group_sections(name)
  local count = 0
  local sections = hub.get_logistic_sections()
  for index = 1, sections.sections_count do
    if sections.get_section(index).group == name then count = count + 1 end
  end
  return count
end

local function group_filter_count(name)
  local group = hub.force.get_logistic_group(name)
  local count = 0
  for _ in pairs(group and group.filters or {}) do
    count = count + 1
  end
  return count
end

local function has_group(value, name)
  for _, group in pairs(probe().platforms) do
    if group.unit == value.hub.unit_number then
      for _, candidate in pairs(group.groups) do
        if candidate == name then return true end
      end
    end
  end
  return false
end

local function trace(value)
  for _, group in pairs(probe().platforms) do
    if group.unit == value.hub.unit_number then return group end
  end
  return nil
end

local function plain_service_groups(value)
  local names = {}
  for _, name in ipairs(trace(value).groups) do
    if string.sub(name, 1, #SERVICE_MARK) == SERVICE_MARK then names[#names + 1] = name end
  end
  table.sort(names)
  return names
end

local function registry_assignment(state, index, id)
  for _, filter in pairs(state.v2[tostring(index)].filters) do
    if filter.id == id then return filter end
  end
  return nil
end

local block_id
local linked_group
local LOST_GROUP = "Lost stock"
local LOST_ITEMS = "iron-plate|epic@2/150,copper-plate|normal@3/0,iron-plate|normal@4/10,steel-plate|normal@5/0"
local LOST_BOARD = "sprite-button/item/iron-plate/iron-plate|epic,sprite-button/item/copper-plate/copper-plate|normal,"
  .. "sprite-button/item/iron-plate/iron-plate|normal,sprite-button/item/steel-plate/steel-plate|normal"
local LOST_KEPT = "key:shm-orbital-logistics.block-unassigned/true/false/" .. LOST_BOARD .. "/-/" .. LOST_ITEMS
local lost_linked
local lost_registry
local lost_marks
local lost_window
local lost_closed_at
local lost_closed
local lost_circled
local lost_writes

local function put_slot(value, name, minimum, source)
  value.set_slot(1, {value = {type = "item", name = name, quality = "normal", comparator = "="}, min = minimum, request_from = source})
end

local function check_shared_quotas(player)
  local adapter = "shm-orbital-ui-tests"
  local row = card(player, platform)
  local function put(id, block, items)
    remote.call(adapter, "debug_board_set", player.index, platform.index, id, block, items)
  end
  local function click_control(name)
    assert(remote.call(adapter, "debug_click", player.index, name), "Control did not handle the click: " .. name)
  end
  local function check_slot(phase, id, block, pos, minimum, total, lines)
    local board = "shm_ol_v2_quota_" .. platform.index .. "_" .. id .. "_" .. block
    local subject = phase .. ": iron in assignment " .. id .. ", group " .. block .. ", slot " .. pos
    local slot = board_slot(row, board, pos)
    local shared
    for _, part in ipairs(slot and slot.tooltip or {}) do
      if type(part) == "table" and part[1] == OWNER .. ".board-shared-target" then shared = part end
    end
    local caption = find(row, board .. "__count_" .. pos)
    check(interim, subject .. " shows its local minimum, the hub target and each contribution",
      minimum .. "/" .. total .. "/" .. lines,
      shared and caption and caption.caption .. "/" .. shared[2] .. "/" .. tooltip_text(shared[3]) or "<missing>")
    check(interim, subject .. " is red with only 100 plates on the hub",
      "red_slot_button", slot and slot.style.name or "<missing>")
    check(interim, subject .. " is accepted without a warning", true, find(row, "shm_ol_assignment_notice") == nil)
  end
  put(1, 2, {{name = "iron-plate", min = 37, pos = 3}})
  check_slot("Two groups in one assignment", 1, 2, 3, 37, 137, "Iron renamed — 137\n")
  local other = registry_assignment(probe(), platform.index, 2)
  local original = other.blocks[1].items
  check(interim, "the second contributor is a planet-fed transport from Nauvis delivering to either recipient",
    "transport/nauvis/planet/any", table.concat({other.kind, other.from, other.source, other.sink}, "/"))
  put(2, 1, {original[1], {name = "iron-plate", min = negative and 12 or 11, pos = 2}})
  local lines = "Iron renamed — 137\nCopper — 11\n"
  local phase = "Two compatible assignments"
  check_slot(phase, 1, 1, 1, 100, 148, lines)
  check_slot(phase, 1, 2, 3, 37, 148, lines)
  click_control("shm_ol_v2_quota_" .. platform.index .. "_1_2__slot_3")
  local field = find(player.gui.screen.shm_ol_amount, "shm_ol_amount_value")
  check(interim, "the amount window edits the selected slot's 37, not the hub's 148", "37", field and field.text or "<missing>")
  remote.call(adapter, "debug_close_amount", player.index)
  click_control("shm_ol_assignment_name_" .. platform.index .. "_2")
  check_slot(phase, 2, 1, 2, 11, 148, lines)
  put(2, 1, original)
  click_control("shm_ol_assignment_name_" .. platform.index .. "_1")
  put(1, 2, {})
end

local function placed_items(player)
  local parts = {}
  for _, entry in ipairs(registry_assignment(probe(), plain.index, 1).blocks[1].items) do
    parts[#parts + 1] = { pos = entry.pos, text = entry.name .. "|" .. tostring(entry.quality) .. "@" .. tostring(entry.pos) .. "/" .. tostring(entry.min) }
  end
  table.sort(parts, function(a, b) return a.pos < b.pos end)
  local texts = {}
  for index, part in ipairs(parts) do texts[index] = part.text end
  return table.concat(texts, ",")
end

local function slot_view(player, row)
  local slot = board_slot(card(player, plain), "shm_ol_v2_quota_" .. plain.index .. "_1_1", row)
  if not slot then return "<missing>" end
  local sprite = slot.type == "sprite-button" and tostring(slot.sprite) or "<" .. slot.type .. ">"
  return slot.type .. "/" .. sprite .. "/" .. tostring(slot.tags.board_item) .. "|" .. tostring(slot.tags.board_quality)
end

local function first_slot_view(player, row)
  local slot = board_slot(card(player, platform), "shm_ol_v2_quota" .. block_id, row)
  if not slot then return "<missing>" end
  local sprite = slot.type == "sprite-button" and tostring(slot.sprite) or "<" .. slot.type .. ">"
  return slot.type .. "/" .. sprite .. "/" .. tostring(slot.tags.board_item) .. "|" .. tostring(slot.tags.board_quality)
end

local character_pipette = {
  [1122] = function(player)
    pipette_own_inserted = tostring(player.character.get_main_inventory().insert{ name = "iron-plate", quality = "normal", count = 30 })
    pipette_own_before = stock(player, "iron-plate")
  end,
  [1126] = function(player) hover(board_slot(card(player, platform), "shm_ol_v2_quota" .. block_id, 2)) end,
  [1129] = press_q,
  [1131] = function(player)
    pipette_character = hand(player)
    pipette_own_taken = stock(player, "iron-plate")
  end,
  [1133] = function(player) hover(add_group(player, platform)) end,
  [1136] = press_q,
  [1138] = function(player)
    pipette_character_cleared = hand(player)
    pipette_own_back = stock(player, "iron-plate")
  end,
  [1140] = function(player)
    unhover()
    pipette_item_stocked = tostring(player.character.get_main_inventory().insert{ name = "iron-plate", quality = "epic", count = 10 })
  end,
  [1143] = function(player) hover(board_slot(card(player, platform), "shm_ol_v2_quota" .. block_id, 1)) end,
  [1146] = press_q,
  [1148] = function(player)
    pipette_missing = hand(player)
    pipette_missing_stock = stock(player, "copper-plate")
  end,
  [1150] = function(player) hover(add_group(player, platform)) end,
  [1153] = press_q,
  [1155] = function(player)
    pipette_missing_cleared = hand(player)
    pipette_missing_after = stock(player, "copper-plate")
  end,
  [1157] = function(player) hover(board_slot(card(player, platform), "shm_ol_v2_quota" .. block_id, 1)) end,
  [1161] = function() game.simulation.mouse_down() end,
  [1163] = function(player) drag_character_hand = hand(player) end,
  [1164] = function(player) hover(board_slot(card(player, platform), "shm_ol_v2_quota" .. block_id, 3)) end,
  [1170] = function() game.simulation.mouse_up() end,
  [1172] = function(player)
    drag_character_released = hand(player)
    drag_character_moved = first_slot_view(player, 3)
  end,
  [1174] = function(player) hover(board_slot(card(player, platform), "shm_ol_v2_quota" .. block_id, 3)) end,
  [1178] = function() game.simulation.mouse_down() end,
  [1180] = function(player) drag_back_hand = hand(player) end,
  [1181] = function(player) hover(board_slot(card(player, platform), "shm_ol_v2_quota" .. block_id, 1)) end,
  [1187] = function() game.simulation.mouse_up() end,
  [1189] = function(player)
    unhover()
    drag_character_back = first_slot_view(player, 1) .. "/" .. first_slot_view(player, 2) .. "/" .. first_slot_view(player, 3)
    drag_character_hand_end = hand(player)
    drag_character_stock = stock(player, "copper-plate")
  end,
}

local character_drag_cancel = {
  [1218] = function(player) hover(board_slot(card(player, platform), "shm_ol_v2_quota" .. block_id, 1)) end,
  [1224] = function() game.simulation.mouse_down() end,
  [1226] = function(player) drag_cancel_view = hand(player) end,
  [1228] = function(player) hover(block_label(player, platform)) end,
  [1238] = function() game.simulation.mouse_up() end,
  [1240] = function(player)
    unhover()
    drag_cancel_view = drag_cancel_view .. "/" .. hand(player) .. "/" .. first_slot_view(player, 1)
  end,
}

local character_drag_window = {
  [1666] = function(player) hover(board_slot(card(player, platform), "shm_ol_v2_quota" .. block_id, 1)) end,
  [1667] = function() game.simulation.mouse_down() end,
  [1672] = function(player) hover(title_label(player)) end,
  [1680] = function() game.simulation.mouse_up() end,
  [1682] = function(player)
    drag_window_kept = hand(player)
    drag_window_slot = first_slot_view(player, 1)
  end,
  [1730] = function(player)
    unhover()
    drag_window_expired = hand(player)
    drag_window_stock = stock(player, "iron-plate")
  end,
}

local remote_drag = {
  [3102] = function(player) remote_drag_hand = hand(player) end,
  [3114] = function(player) remote_drag_released = hand(player) end,
  [3116] = function(player) remote_drag_stock = stock(player, "copper-plate") end,
}

local remote_drag_cancel = {
  [3122] = function(player) hover(board_slot(card(player, plain), "shm_ol_v2_quota_" .. plain.index .. "_1_1", 3)) end,
  [3126] = function() game.simulation.mouse_down() end,
  [3128] = function(player) remote_cancel_view = hand(player) end,
  [3130] = function(player) hover(block_label(player, plain)) end,
  [3138] = function() game.simulation.mouse_up() end,
  [3140] = function(player)
    unhover()
    remote_cancel_view = remote_cancel_view .. "/" .. hand(player) .. "/" .. slot_view(player, 3)
    remote_cancel_stock = stock(player, "copper-plate")
  end,
}

local remote_drag_window = {
  [3286] = function(player) hover(board_slot(card(player, plain), "shm_ol_v2_quota_" .. plain.index .. "_1_1", 3)) end,
  [3287] = function() game.simulation.mouse_down() end,
  [3292] = function(player) hover(title_label(player)) end,
  [3300] = function() game.simulation.mouse_up() end,
  [3302] = function(player)
    remote_window_kept = hand(player)
    remote_window_slot = slot_view(player, 3)
  end,
  [3350] = function(player)
    unhover()
    remote_window_expired = hand(player)
  end,
  [3368] = function(player) pipette_item_stock_before = stock(player, "iron-plate") end,
  [3372] = function(player)
    pipette_item_early = hand(player)
    pipette_item_stock = stock(player, "iron-plate")
  end,
}

local ghost_placement = {
  [3826] = function(player)
    remote.call("shm-orbital-ui-tests", "debug_pipette", player.index)
    hover(add_group(player, plain))
  end,
  [3828] = press_q,
  [3830] = function(player) pipette_item_free = hand(player) end,
  [3832] = function(player) hover(row_toggle(player, platform)) end,
  [3834] = click,
  [3836] = function(player)
    hover(assert(find(card(player, platform), "shm_ol_assignment_name_" .. platform.index .. "_2"), "Second assignment is missing"))
  end,
  [3838] = click,
  [3840] = function(player)
    hover(assert(board_slot(card(player, platform), "shm_ol_v2_quota_" .. platform.index .. "_2_1", 1), "Steel slot is missing"))
  end,
  [3843] = press_q,
  [3845] = function(player) pipette_item_taken = hand(player) end,
  [3847] = function(player) hover(row_toggle(player, platform)) end,
  [3849] = click,
  [3851] = function(player)
    hover(assert(board_slot(card(player, plain), "shm_ol_v2_quota_" .. plain.index .. "_1_1", 5), "Fifth slot is missing"))
  end,
  [3854] = click,
  [3856] = function(player)
    pipette_item_slot = slot_view(player, 5)
    pipette_item_placed = placed_items(player)
    pipette_item_window = tostring(player.gui.screen.shm_ol_amount ~= nil)
    pipette_item_hand = hand(player)
  end,
  [3860] = function(player) remote.call("shm-orbital-ui-tests", "debug_close_amount", player.index) end,
  [3862] = function(player) hover(add_group(player, plain)) end,
  [3865] = press_q,
  [3867] = function(player)
    pipette_item_cleared = hand(player)
    pipette_item_stock_after = stock(player, "iron-plate")
  end,
  [3871] = function(player)
    hover(assert(board_slot(card(player, plain), "shm_ol_v2_quota_" .. plain.index .. "_1_1", 2), "Slot of the epic plate is missing"))
  end,
  [3873] = press_q,
  [3875] = function(player) pipette_close_taken = hand(player) end,
  [3877] = function(player)
    hover(assert(find(player.gui.screen.shm_ol_overview, "shm_ol_modal_close"), "Close button is missing"))
  end,
  [3879] = click,
  [3881] = function(player)
    pipette_close_cleared = hand(player)
    pipette_close_hidden = tostring(not modal_visible(player))
  end,
  [3883] = function(player) remote.call("shm-orbital-ui-tests", "debug_modal_open", player.index) end,
  [3889] = function(player) pipette_reopened = tostring(modal_visible(player)) end,
  [3891] = function(player) hover(add_group(player, plain)) end,
  [3895] = function() seed_service_group(platform) end,
}

local function lost_items()
  local block = registry_assignment(probe(), plain.index, 1).blocks[1]
  local parts = {}
  for _, entry in ipairs(block.items or block.snapshot or {}) do
    parts[#parts + 1] = entry.name .. "|" .. tostring(entry.quality) .. "@" .. tostring(entry.pos) .. "/" .. tostring(entry.min)
  end
  return (block.group or "-") .. "/" .. table.concat(parts, ",")
end

local function lost_view(player)
  local row = card(player, plain)
  local id = "_" .. plain.index .. "_1_1"
  local label = find(row, "shm_ol_v2_block_name" .. id)
  local box = find(row, "shm_ol_v2_block_active" .. id)
  local ok, color = pcall(function() return label.style.font_color end)
  local red = ok and color and math.abs(color.r - 1) < 0.01 and math.abs(color.g - 0.3) < 0.01 and math.abs(color.b - 0.3) < 0.01
  local slots = {}
  for position = 2, 5 do slots[#slots + 1] = slot_view(player, position) end
  return (type(label.caption) == "table" and "key:" .. tostring(label.caption[1]) or "name:" .. label.caption) .. "/"
    .. tostring(box.state) .. "/" .. tostring(red == true) .. "/" .. table.concat(slots, ",")
end

local function seed_lost_group()
  local sections = plain_hub.get_logistic_sections()
  local section = assert(sections.add_section(LOST_GROUP), "Could not seed the group " .. LOST_GROUP)
  local function put(position, name, quality, minimum)
    section.set_slot(position, {value = {type = "item", name = name, quality = quality, comparator = "="}, min = minimum})
  end
  put(2, "iron-plate", "epic", 150)
  put(3, "copper-plate", "normal", 0)
  put(4, "iron-plate", "normal", 10)
  put(5, "steel-plate", "normal", 0)
  assert(sections.remove_section(section.index))
  return plain.force.get_logistic_group(LOST_GROUP) ~= nil
end

local lost_group = {
  [3920] = function(player)
    if negative then remote.call("shm-orbital-ui-tests", "debug_restore", false) end
    assert(seed_lost_group(), "The group of the test did not survive its section")
    remote.call("shm-orbital-ui-tests", "debug_group", player.index, plain.index, 1, 1, LOST_GROUP, false)
  end,
  [3935] = function(player)
    lost_linked = lost_view(player)
    lost_registry = lost_items()
    lost_marks = marks_of(plain)
    remote.call("shm-orbital-ui-tests", "debug_slot_writes", plain_hub.unit_number)
    player.force.delete_logistic_group(LOST_GROUP)
  end,
  [3948] = function(player)
    player.opened = plain_hub
    lost_window = tostring(player.opened == plain_hub)
  end,
  [3954] = function(player)
    player.opened = nil
    lost_closed_at = game.tick
  end,
  [3957] = function(player)
    local same_circle = math.floor(game.tick / 60) == math.floor(lost_closed_at / 60)
    lost_closed = lost_view(player) .. "/" .. lost_items() .. "/" .. game.tick - lost_closed_at .. "/" .. tostring(same_circle)
    local writes = remote.call("shm-orbital-ui-tests", "debug_slot_writes")
    lost_writes = writes.set .. "/" .. writes.clear
  end,
  [3985] = function(player)
    assert(seed_lost_group(), "The group of the test did not survive its section")
    remote.call("shm-orbital-ui-tests", "debug_group", player.index, plain.index, 1, 1, LOST_GROUP, false)
  end,
  [3995] = function(player) remote.call("shm-orbital-ui-tests", "debug_slot_writes", plain_hub.unit_number) end,
  [4000] = function(player) player.force.delete_logistic_group(LOST_GROUP) end,
  [4008] = function() remote.call(OWNER, "pass") end,
  [4030] = function(player)
    lost_circled = lost_view(player) .. "/" .. lost_items()
    local writes = remote.call("shm-orbital-ui-tests", "debug_slot_writes")
    lost_writes = lost_writes .. "/" .. writes.set .. "/" .. writes.clear
  end,
}
for tick, hook in pairs(ghost_placement) do lost_group[tick] = hook end

function scenario.setup(player, options)
  assert(options.display_scale == 1, "orbital-v2 currently accepts display-scale 1 only")
  negative = options.negative
  local owner = remote.call("shm-orbital-ui-tests", "prepare_player", player.index)
  assert(owner == OWNER, "Setup did not create the production overview button")
  player.force.research_all_technologies()
  planet_stock = create_planet_stock(player.force)
  assert(planet_stock.insert{name = "iron-plate", quality = "rare", count = 63} == 63)
  local value = assert(player.force.create_space_platform{
    name = "UI v2 probe", planet = "nauvis", starter_pack = "space-platform-starter-pack"
  })
  value.apply_starter_pack()
  value.paused = true
  hub = assert(value.hub)
  hub.request_missing_construction_materials = false
  hub.providing_to_other_platforms = false
  hub.get_inventory(defines.inventory.hub_main).clear()
  assert(hub.get_inventory(defines.inventory.hub_main).insert{name = "iron-plate", quality = "normal", count = 100} == 100,
    "Normal iron did not fit the hub")
  assert(hub.get_inventory(defines.inventory.hub_main).insert{name = "iron-plate", quality = "rare", count = 100} == 100,
    "Rare iron did not fit the hub")
  local sections = hub.get_logistic_sections()
  for index = sections.sections_count, 1, -1 do sections.remove_section(index) end
  platform = value
  block_id = "_" .. platform.index .. "_1_1"
  local function seed(spec)
    local id = remote.call("shm-orbital-ui-tests", "debug_assignment_add", player.index, platform.index)
    local items = {}
    for index, entry in ipairs(spec.items) do items[index] = {name = entry[1], min = entry[2]} end
    remote.call("shm-orbital-ui-tests", "debug_assignment", player.index, platform.index, {
      id = id, name = spec.name, kind = spec.kind, from = spec.from, source = "planet", supply = "platform",
      blocks = { {active = true, items = items} },
    })
    return id
  end
  seed({name = "Iron", kind = "reserve", from = {nauvis = true}, items = {{"copper-plate", 50}, {"iron-plate", 100}}})
  seed({name = "Copper", kind = "depot", from = {nauvis = true}, items = {{"steel-plate", 50}}})
  plain = assert(player.force.create_space_platform{
    name = "UI v2 plain", planet = "nauvis", starter_pack = "space-platform-starter-pack"
  })
  plain.apply_starter_pack()
  plain.paused = true
  plain_hub = assert(plain.hub)
  plain_hub.request_missing_construction_materials = false
  plain_hub.get_inventory(defines.inventory.hub_main).clear()
  local plain_sections = plain_hub.get_logistic_sections()
  for index = plain_sections.sections_count, 1, -1 do plain_sections.remove_section(index) end
  put_slot(assert(plain_sections.add_section(PLAIN_RESERVE)), "iron-plate", 100, "planet")
  put_slot(assert(plain_sections.add_section(PLAIN_DEPOT)), "copper-plate", 50, "planet")
  loop = assert(player.force.create_space_platform{
    name = "UI v2 loop", planet = "nauvis", starter_pack = "space-platform-starter-pack"
  })
  loop.apply_starter_pack()
  loop.paused = true
  local records = {}
  for _, name in ipairs(LOOP_STOPS) do
    records[#records + 1] = {station = name, wait_conditions = {{type = "time", ticks = 600}}}
  end
  loop.schedule = {current = 1, records = records}
  remote.call(OWNER, "pass")
  reorder.add_actions(scenario.actions, plain, loop, card, find, LOCATOR, function(name, expected, actual)
    check(interim, name, expected, actual)
  end, negative)
end

scenario.actions = {
  {id = "open", locate_at = 30, click_at = 45, element = function(player)
    return assert(find(player.gui.top, "shm_ol_overview_button"), "Production overview button is missing")
  end, after = function(player)
    local before = remote.call("shm-orbital-ui-tests", "debug_overview_counts", player.index)
    assert(hub.get_inventory(defines.inventory.hub_main).remove{name = "iron-plate", quality = "normal", count = 1} == 1)
    assert(planet_stock.insert{name = "iron-plate", quality = "normal", count = 31} == 31)
    remote.call("shm-orbital-ui-tests", "debug_refresh_overview", player.force.name)
    local after = remote.call("shm-orbital-ui-tests", "debug_overview_counts", player.index)
    check(interim, "a hidden balance change reads no hub inventories", 0, after.reads - before.reads)
    check(interim, "a hidden balance change renders no components", 0, after.renders - before.renders)
  end},
  {id = "expand", locate_at = 75, click_at = 90, element = function(player)
    return assert(find(card(player, platform), "shm_ol_row_toggle"), "Production row toggle is missing")
  end, after = function(player)
    local row = card(player, platform)
    local name = "shm_ol_v2_quota" .. block_id
    local slot = board_slot(row, name, 2)
    check_stock_lines(interim, "expansion reads the hub and silo network balances changed while hidden", slot, "99", "0", "31")
    local plain_row = card(player, plain)
    local before = remote.call("shm-orbital-ui-tests", "debug_overview_counts", player.index)
    assert(hub.get_inventory(defines.inventory.hub_main).insert{name = "iron-plate", quality = "normal", count = 1} == 1)
    remote.call("shm-orbital-ui-tests", "debug_refresh_overview", player.force.name)
    local after = remote.call("shm-orbital-ui-tests", "debug_overview_counts", player.index)
    check(interim, "an overview update reads only the expanded hub", 1, after.reads - before.reads)
    check(interim, "the native slot and its neighbouring row survive a balance change", true,
      slot ~= nil and slot.valid and board_slot(row, name, 2) == slot and card(player, plain) == plain_row)
    check_stock_lines(interim, "the same native slot shows the new hub balance", board_slot(row, name, 2), "100", "0", "31")
    assert(planet_stock.remove{name = "iron-plate", quality = "normal", count = 17} == 17)
  end},
  {id = "add", locate_at = 365, click_at = 385, element = function(player)
    return element(player, "shm_ol_assignment_add_" .. platform.index)
  end, after = function(player)
    local row = card(player, platform)
    check(interim, "the add button lists the new filter at once", 3, assignment_row_count(row, platform.index))
    check(interim, "adding to a nonempty list selects the newly created assignment", true,
      element(player, "shm_ol_assignment_name_" .. platform.index .. "_3").toggled)
    check(interim, "the add button registers an empty filter without hub sections",
      "1 reserve hold|1 reserve req nauvis|2 depot hold|2 depot req nauvis", marks_of(platform))
    local added = registry_assignment(probe(), platform.index, 3)
    check(interim, "a new filter starts with one inline block", "1/true",
      #added.blocks .. "/" .. tostring(added.blocks[1].active))
    remote.call("shm-orbital-ui-tests", "debug_board_pick", player.index, platform.index, 3, 1, "steel-plate", 1, 600, 300)
    check(interim, "the first refused steel pick shows its warning on the selected reserve", true,
      find(row, "shm_ol_assignment_notice") ~= nil)
  end},
  {id = "reject-depot-item", locate_at = 425, click_at = 445, element = function(player)
    local inventory = player.character.get_main_inventory()
    assert(inventory.insert{name = "steel-plate", count = 1} == 1)
    assert(player.pipette(prototypes.item["steel-plate"], "normal", true))
    return board_slot(card(player, platform), "shm_ol_v2_quota_" .. platform.index .. "_3_1", 1)
  end, hooks = {
    [2242] = function(player)
      local notice = find(card(player, platform), "shm_ol_assignment_notice")
      local age = rejected_at and game.tick - rejected_at
      check(interim, "the rejection is still visible just before the deadline measured from the pick", true,
        age ~= nil and age > 1790 and age < 1800 and notice ~= nil and notice.visible)
    end,
    [2249] = function(player)
      local row = card(player, platform)
      local age = rejected_at and game.tick - rejected_at
      check(interim, "the rejection disappears from the still-open reserve without another click", true,
        age ~= nil and age >= 1800 and age < 1810 and find(row, "shm_ol_assignment_notice") == nil
          and element(player, "shm_ol_assignment_name_" .. platform.index .. "_3").toggled)
      check(interim, "the reserve's working status survives notice expiry", "shm-orbital-logistics.state-reserve-planet", status_key(row))
    end,
  }, after = function(player)
    local notice = find(card(player, platform), "shm_ol_assignment_notice")
    local colour = notice and notice.style.font_color
    check(interim, "pasting steel from the depot into the reserve shows the rejection in its open card", true,
      notice ~= nil and notice.visible and notice.caption[2][1] == "shm-orbital-logistics.warning-rejected"
        and colour ~= nil and colour.r > 0.99 and colour.g < 0.31 and colour.b < 0.31)
    local all = helpers.json_to_table(remote.call("shm-orbital-ui-tests", "debug_notices"))[player.force.name] or {}
    local entries = all[platform.index] or all[tostring(platform.index)] or {}
    local refusal = entries[3] or entries["3"]
    rejected_at = refusal and refusal.tick
    check(interim, "the native paste renews the earlier refusal", true, rejected_at ~= nil and game.tick - rejected_at <= 6)
    local reason = notice and notice.caption[4]
    check(interim, "the rejection names the conflicting assignment type", "shm-orbital-logistics.pane-kind",
      reason and reason[2] and reason[2][1] or "<missing>")
    local refused = registry_assignment(probe(), platform.index, 3)
    check(interim, "the refused paste keeps the reserve and its physical block empty", "0/0",
      #refused.items .. "/" .. #refused.blocks[1].items)
    check(interim, "a refused paste does not open the amount window", true, player.gui.screen.shm_ol_amount == nil)
    check(interim, "the refused paste writes no section", "1 reserve hold|1 reserve req nauvis|2 depot hold|2 depot req nauvis",
      marks_of(platform))
    player.clear_cursor()
    assert(player.character.get_main_inventory().remove{name = "steel-plate", count = 1} == 1)
  end},
  {id = "select-depot", locate_at = 560, click_at = 590, hooks = {
    [628] = function(player) depot_tooltip = assignment_tooltip(player, 2) end,
  }, element = function(player)
    return element(player, "shm_ol_assignment_name_" .. platform.index .. "_2")
  end, after = function(player)
    local row = card(player, platform)
    check(interim, "the selected row is a toggled name button", true,
      (find(row, "shm_ol_assignment_name_" .. platform.index .. "_2") or {}).toggled)
    check(interim, "the other row is not toggled", false,
      (find(row, "shm_ol_assignment_name_" .. platform.index .. "_1") or {}).toggled or false)
    check(interim, "the depot assignment pane shows the supply radio group", true,
      find(row, "shm_ol_v2_supply_" .. platform.index .. "_2") ~= nil)
    check(interim, "the pane hides the source radios for a depot", true,
      find(row, "shm_ol_v2_source_" .. platform.index .. "_2") == nil)
  end},
  {id = "supply", locate_at = 650, click_at = 670, element = function(player)
    local button = element(player, "shm_ol_v2_supply_" .. platform.index .. "_2__2")
    if negative then button.enabled = false end
    return button
  end, after = function(player)
    check(interim, "supply planet removes the planet request section", false, section_of(platform, 2, "req", "nauvis") ~= nil)
    check(interim, "supply planet keeps the pad lock section", true, section_of(platform, 2, "hold") ~= nil)
    check(interim, "after the supply change the hub carries the lock of the depot and the reserve of the first assignment",
      "1 reserve hold|1 reserve req nauvis|2 depot hold", marks_of(platform))
    local supply = find(card(player, platform), "shm_ol_v2_supply_" .. platform.index .. "_2")
    check(interim, "the chosen supply radio is the only one checked", "radiobutton/radiobutton/true,false",
      supply and (supply.children[2].type .. "/" .. supply.children[1].type .. "/"
        .. tostring(supply.children[2].state) .. "," .. tostring(supply.children[1].state)) or "<missing>")
  end},
  {id = "proxy", locate_at = 740, click_at = 760, element = function(player)
    return element(player, "shm_ol_v2_proxy_" .. platform.index .. "_2")
  end, after = function()
    check(interim, "the proxy checkbox leaves the hub providing flag off", false, hub.providing_to_other_platforms)
    check(interim, "checking proxy records the selected value", true, registry_assignment(probe(), platform.index, 2).proxy)
  end},
  {id = "proxy-off", locate_at = 775, click_at = 787, element = function(player)
    return element(player, "shm_ol_v2_proxy_" .. platform.index .. "_2")
  end, after = function()
    check(interim, "unchecking proxy writes false to the assignment", false, registry_assignment(probe(), platform.index, 2).proxy)
  end},
  {id = "proxy-on", locate_at = 800, click_at = 815, element = function(player)
    return element(player, "shm_ol_v2_proxy_" .. platform.index .. "_2")
  end},
  {id = "edit", locate_at = 830, click_at = 850, element = function(player)
    return element(player, "shm_ol_assignment_pencil_" .. platform.index .. "_2")
  end, after = function(player)
    local row = card(player, platform)
    check(interim, "the pencil shows the inline name field", true,
      (find(row, "shm_ol_assignment_edit_" .. platform.index .. "_2") or {}).visible)
    check(interim, "the name button is absent while editing", true,
      find(row, "shm_ol_assignment_name_" .. platform.index .. "_2") == nil)
    check(interim, "the pencil is toggled while editing", true,
      (find(row, "shm_ol_assignment_pencil_" .. platform.index .. "_2") or {}).toggled)
    check(interim, "the pencil keeps the type strip unmounted", true,
      find(row, "shm_ol_assignment_kinds_" .. platform.index .. "_2") == nil)
    check(interim, "the type glyph is not toggled by the pencil", false,
      (find(row, "shm_ol_assignment_kind_" .. platform.index .. "_2") or {}).toggled or false)
  end},
  {id = "pick", locate_at = 900, click_at = 920, element = function(player)
    return element(player, "shm_ol_assignment_kind_" .. platform.index .. "_2")
  end, after = function(player)
    local row = card(player, platform)
    check(interim, "the type glyph shows the type strip", true,
      (find(row, "shm_ol_assignment_kinds_" .. platform.index .. "_2") or {}).visible)
    check(interim, "the type glyph removes the inline name field", true,
      find(row, "shm_ol_assignment_edit_" .. platform.index .. "_2") == nil)
    check(interim, "the name button is back with the strip open", true,
      (find(row, "shm_ol_assignment_name_" .. platform.index .. "_2") or {}).visible)
    check(interim, "the pencil is not toggled by the type glyph", false,
      (find(row, "shm_ol_assignment_pencil_" .. platform.index .. "_2") or {}).toggled or false)
    check(interim, "the type glyph is toggled with the strip open", true,
      (find(row, "shm_ol_assignment_kind_" .. platform.index .. "_2") or {}).toggled)
    check(interim, "the strip marks the current type", "false,false,true", table.concat({
      tostring((find(row, "shm_ol_assignment_pick_" .. platform.index .. "_2_reserve") or {}).toggled),
      tostring((find(row, "shm_ol_assignment_pick_" .. platform.index .. "_2_transport") or {}).toggled),
      tostring((find(row, "shm_ol_assignment_pick_" .. platform.index .. "_2_depot") or {}).toggled),
    }, ","))
  end},
  {id = "kind", locate_at = 950, click_at = 970, element = function(player)
    return element(player, "shm_ol_assignment_pick_" .. platform.index .. "_2_transport")
  end, after = function(player)
    check(interim, "the type change removes the strip", true,
      find(card(player, platform), "shm_ol_assignment_kinds_" .. platform.index .. "_2") == nil)
    check(interim, "a type change leaves the request of the assignment alone on the hub and makes it a transport request",
      "1 reserve hold|1 reserve req nauvis|2 transport req nauvis", marks_of(platform))
    check(interim, "a type change keeps the item in a request section of the assignment", '["steel-plate",50,"planet","nauvis"]',
      slot_json(platform, 2, "req", "nauvis", "steel-plate"))
    check(interim, "a transport with an empty To writes no lock", false, section_of(platform, 2, "hold") ~= nil)
    local filter = registry_assignment(probe(), platform.index, 2)
    check(interim, "the type change keeps the items", "transport/1/steel-plate/50",
      filter.kind .. "/" .. #filter.items .. "/" .. filter.items[1].name .. "/" .. filter.items[1].min)
    local seeded = "1 reserve hold|1 reserve req nauvis|2 transport req nauvis"
    reserve_request, reserve_hold = section_of(platform, 1, "req", "nauvis"), section_of(platform, 1, "hold")
    remote.call("shm-orbital-ui-tests", "debug_slot_writes", hub.unit_number)
    if negative then
      remote.call("shm-orbital-ui-tests", "debug_assignment", player.index, platform.index, {id = 1, name = "Iron renamed", blocks = {
        {active = true, items = { {name = "copper-plate", min = 51}, {name = "iron-plate", min = 100} }}
      }})
    else
      remote.call("shm-orbital-ui-tests", "debug_assignment", player.index, platform.index, {id = 1, name = "Iron renamed"})
    end
    rename_writes = remote.call("shm-orbital-ui-tests", "debug_slot_writes")
    check(interim, "a rename writes no slot of the hub", "0/0", rename_writes.set .. "/" .. rename_writes.clear)
    check(interim, "a rename leaves the sections of the hub as they were", seeded, marks_of(platform))
    check(interim, "a rename keeps the request section in place", true, section_of(platform, 1, "req", "nauvis") == reserve_request)
    check(interim, "a rename keeps the lock section in place", true, section_of(platform, 1, "hold") == reserve_hold)
    remote.call("shm-orbital-ui-tests", "debug_assignment", player.index, platform.index, {id = 1, kind = "transport"})
    check(interim, "a kind change removes the lock of the former reserve", "1 transport req nauvis|2 transport req nauvis",
      marks_of(platform))
    check(interim, "a kind change keeps the request section in place", true, section_of(platform, 1, "req", "nauvis") == reserve_request)
    check(interim, "a kind change keeps the item in the request section", '["iron-plate",100,"planet","nauvis"]',
      slot_json(platform, 1, "req", "nauvis", "iron-plate"))
  end},
  {id = "select-first", locate_at = 1100, click_at = 1120, element = function(player)
    return element(player, "shm_ol_assignment_name_" .. platform.index .. "_1")
  end, hooks = character_pipette, after = function(player)
    local row = card(player, platform)
    local board = "shm_ol_v2_quota" .. block_id
    local first, second = board_slot(row, board, 1), board_slot(row, board, 2)
    check(interim, "the first assignment's board lists the items by name", "item/copper-plate,item/iron-plate",
      (first and first.sprite or "<none>") .. "," .. (second and second.sprite or "<none>"))
    check(interim, "a selected row leaves editing on the other row", true,
      find(row, "shm_ol_assignment_kinds_" .. platform.index .. "_2") == nil)
    local picker = find(row, "shm_ol_v2_from_" .. platform.index .. "_1__add_0")
    local slot = board_slot(row, board, 3)
    local same = picker and slot
      and picker.style.minimal_width == slot.style.minimal_width
      and picker.style.minimal_height == slot.style.minimal_height
      and picker.style.maximal_width == slot.style.maximal_width
      and picker.style.maximal_height == slot.style.maximal_height
    check(interim, "a planet slot has the size of an item slot", "same", same and "same" or "different")
    check(interim, "the items header carries no plus button", true,
      find(row, "shm_ol_v2_block_add_" .. platform.index .. "_1") == nil)
    local pencil = find(row, "shm_ol_v2_block_pencil" .. block_id)
    local grip = find(row, "shm_ol_v2_block_grip" .. block_id)
    local trash = find(row, "shm_ol_v2_block_trash" .. block_id)
    local square = pencil and trash
      and pencil.style.minimal_width == trash.style.minimal_width
      and pencil.style.maximal_width == trash.style.maximal_width
    local adjacent = pencil and grip and trash and grip.get_index_in_parent() == pencil.get_index_in_parent() + 1
      and trash.get_index_in_parent() == grip.get_index_in_parent() + 1
    check(interim, "the group trash is the pencil's square", "same", square and "same" or "different")
    check(interim, "the group grip lies directly between the pencil and the trash", true, adjacent)
    local empty = board_slot(row, board, 3)
    local offered = {}
    for _, condition in ipairs(empty and empty.elem_filters or {}) do
      for _, name in ipairs(type(condition.name) == 'table' and condition.name or { condition.name }) do
        offered[name] = true
      end
    end
    check(interim, "an empty slot offers researched items and no hidden one",
      "iron-plate=true/rocket-fuel=true/coin=nil/rocket-part=nil",
      "iron-plate=" .. tostring(offered["iron-plate"] ~= nil) .. "/rocket-fuel=" .. tostring(offered["rocket-fuel"] ~= nil)
        .. "/coin=" .. tostring(offered["coin"]) .. "/rocket-part=" .. tostring(offered["rocket-part"]))
    check_stock_lines(interim, "the filled copper slot shows three stock lines before the board hints", first, "0", "0", "0")
    check(interim, "the filled slot keeps the native description of its item", "item/copper-plate", native_item_tooltip(first))
    remote.call("shm-orbital-ui-tests", "debug_assignment", player.index, platform.index,
      {id = 1, from = {fulgora = true, nauvis = true}})
  end},
  {id = "remove-fulgora", locate_at = 1190, click_at = 1210, hooks = character_drag_cancel, element = function(player)
    return element(player, "shm_ol_v2_from_" .. platform.index .. "_1__fulgora")
  end, after = function(player)
    local picker = find(card(player, platform), "shm_ol_v2_from_" .. platform.index .. "_1")
    local kinds = {}
    for _, child in ipairs(picker and picker.children or {}) do kinds[#kinds + 1] = child.type end
    check(interim, "removing the first planet keeps the second one and the free slot", "sprite-button,choose-elem-button",
      table.concat(kinds, ","))
    check(interim, "the removal reaches the registry", "nauvis", registry_assignment(probe(), platform.index, 1).from)
    local healthy = pcall(remote.call, OWNER, "on_sim_tick")
    check(interim, "the engine pass stays healthy after the shift", true, healthy)
  end},
  {id = "source-platforms", locate_at = 1280, click_at = 1300, element = function(player)
    return element(player, "shm_ol_v2_source_" .. platform.index .. "_1__2")
  end, after = function(player)
    check(interim, "the source radio switches the intake to platforms", "platforms",
      registry_assignment(probe(), platform.index, 1).source)
    check(interim, "only the chosen source radio is checked", "false,true,false", source_states(player))
    check(interim, "pod-only intake from Nauvis replaces the planet request with a source-orbit lock",
      "1 transport hold|2 transport req nauvis", marks_of(platform))
    local lock = section_of(platform, 1, "hold")
    check(interim, "the source-orbit lock is active on Nauvis while only pods can replenish the transport",
      true, lock ~= nil and lock.active)
    check_stock_lines(interim, "platform-only intake has no applicable planetary stock",
      board_slot(card(player, platform), "shm_ol_v2_quota" .. block_id, 2), "100", "0", "—")
    remote.call("shm-orbital-ui-tests", "debug_assignment", player.index, platform.index, {id = 1, from = {}})
    local filter = registry_assignment(probe(), platform.index, 1)
    local destinations = element(player, "shm_ol_v2_to_" .. platform.index .. "_1").children
    local empty_to = #destinations == 1 and destinations[1].type == "choose-elem-button"
    check(interim, "the unrestricted pod transport has empty From and To lists and allows either recipient",
      "transport//empty/platforms/any", table.concat({filter.kind, filter.from, empty_to and "empty" or "not empty", filter.source, filter.sink}, "/"))
    check(interim, "unrestricted pod intake and delivery to either recipient need no section for this transport",
      "2 transport req nauvis", marks_of(platform))
    remote.call("shm-orbital-ui-tests", "debug_assignment", player.index, platform.index, {id = 1, from = {nauvis = true}})
  end},
  {id = "source-planets", locate_at = 1370, click_at = 1390, element = function(player)
    return element(player, "shm_ol_v2_source_" .. platform.index .. "_1__1")
  end, after = function(player)
    check(interim, "the source radio switches back to planets", "planet", registry_assignment(probe(), platform.index, 1).source)
    check(interim, "only the planet radio is checked again", "true,false,false", source_states(player))
  end},
  {id = "sink-platforms", locate_at = 1460, click_at = 1480, element = function(player)
    return element(player, "shm_ol_v2_sink_" .. platform.index .. "_1__2")
  end, after = function(player)
    local group = find(card(player, platform), "shm_ol_v2_sink_" .. platform.index .. "_1")
    local states = {}
    for _, child in ipairs(group.children) do states[#states + 1] = tostring(child.state) end
    check(interim, "the transport gets the delivery radio: planet, platforms, either", "3/false,true,false",
      #group.children .. "/" .. table.concat(states, ","))
    check(interim, "the delivery radio switches the transport to platforms", "platforms",
      registry_assignment(probe(), platform.index, 1).sink)
    check(interim, "platform-only delivery with empty To keeps both requests and prepares a lock",
      "1 transport hold|1 transport req nauvis|2 transport req nauvis", marks_of(platform))
    local lock = section_of(platform, 1, "hold")
    local request = section_of(platform, 1, "req", "nauvis")
    check(interim, "the platform-only delivery lock yields to the planet request on the intake orbit",
      true, lock ~= nil and not lock.active and request ~= nil and request.active)
    local column = group and group.parent and group.parent.parent or nil
    check(interim, "the delivery radio sits in the To column under its picker", "true/true",
      tostring(column ~= nil and find(column, "shm_ol_v2_to_" .. platform.index .. "_1") ~= nil) .. "/"
        .. tostring(column ~= nil and find(column, "shm_ol_v2_from_" .. platform.index .. "_1") == nil))
  end},
  {id = "sink-either", locate_at = 1500, click_at = 1520, element = function(player)
    return element(player, "shm_ol_v2_sink_" .. platform.index .. "_1__3")
  end, after = function(player)
    local filter = registry_assignment(probe(), platform.index, 1)
    local group = element(player, "shm_ol_v2_sink_" .. platform.index .. "_1")
    check(interim, "the native Either radio restores the planet-fed Nauvis transport before editing groups", "transport/nauvis/planet/any",
      table.concat({filter.kind, filter.from, filter.source, filter.sink}, "/"))
    check(interim, "only Either is checked after restoring delivery to both recipients", true,
      not group.children[1].state and not group.children[2].state and group.children[3].state)
    check(interim, "restoring Either with empty To removes the lock and leaves both planet requests",
      "1 transport req nauvis|2 transport req nauvis", marks_of(platform))
  end},
  {id = "amount", locate_at = 1550, click_at = 1570, element = function(player)
    return element(player, "shm_ol_v2_quota" .. block_id .. "__slot_1")
  end, after = function(player)
    local window = player.gui.screen.shm_ol_amount
    check(interim, "a click on a filled slot opens the amount window", "frame", window and window.type or "<missing>")
    local item = window and find(window, "shm_ol_amount_item")
    local quality = window and find(window, "shm_ol_amount_quality")
    local field = window and find(window, "shm_ol_amount_value")
    local slider = window and find(window, "shm_ol_amount_slider")
    check(interim, "the window shows the item with its quality, its minimum and a ten-notch stack slider",
      "copper-plate|normal/quality=normal/50/1/9",
      item and item.elem_value and (item.elem_value.name .. "|" .. tostring(item.elem_value.quality) .. "/quality=" .. tostring(quality and quality.elem_value)
        .. "/" .. field.text .. "/" .. tostring(slider.slider_value) .. "/" .. tostring(slider.get_slider_maximum())) or "<missing>")
    amount_location = window and window.location and (window.location.x .. "," .. window.location.y) or "<missing>"
  end},
  {id = "confirm", locate_at = 1640, click_at = 1660, hooks = character_drag_window, element = function(player)
    return assert(find(player.gui.screen.shm_ol_amount, "shm_ol_amount_confirm"), "Amount confirm button is missing")
  end, after = function(player)
    local row = card(player, platform)
    local board = "shm_ol_v2_quota" .. block_id
    check(interim, "the confirm closes the amount window", true, player.gui.screen.shm_ol_amount == nil)
    check(interim, "the confirm keeps the untouched minimum", 50, registry_assignment(probe(), platform.index, 1).items[1].min)
    remote.call("shm-orbital-ui-tests", "debug_board_move", player.index, platform.index, 1, 1, 1, 2)
    check(interim, "a drag swaps the two items", "item/iron-plate,item/copper-plate",
      (board_slot(row, board, 1) or {}).sprite .. "," .. (board_slot(row, board, 2) or {}).sprite)
    check(interim, "the swap rewrites the hub section with the same values",
      '["iron-plate",100,"planet","nauvis"]|["copper-plate",50,"planet","nauvis"]',
      slot_json(platform, 1, "req", "nauvis", "iron-plate") .. "|" .. slot_json(platform, 1, "req", "nauvis", "copper-plate"))
    local filter = registry_assignment(probe(), platform.index, 1)
    check(interim, "the registry keeps the swapped order and positions in the block", "iron-plate@1,copper-plate@2",
      filter.blocks[1].items[1].name .. "@" .. tostring(filter.blocks[1].items[1].pos) .. ","
        .. filter.blocks[1].items[2].name .. "@" .. tostring(filter.blocks[1].items[2].pos))
  end},
  {id = "group", locate_at = 1730, click_at = 1750, element = function(player)
    return element(player, "shm_ol_v2_block_pencil" .. block_id)
  end, after = function(player)
    local window = player.gui.screen.shm_ol_group
    local name = window and find(window, "shm_ol_group_name")
    local list = window and find(window, "shm_ol_group_list")
    check(interim, "the pencil opens the change-group window with the group unnamed", "frame/",
      window and (window.type .. "/" .. name.text) or "<missing>")
    check(interim, "the group name field has the native icon selector", true, name ~= nil and name.icon_selector)
    check(interim, "the list of groups is visible as soon as the pencil opens the window", "list-box",
      window and window.visible and list and list.visible and list.type or "<missing>")
    local items = list and list.items or {}
    check(interim, "the first group row is the unassigned entry", "{shm-orbital-logistics.block-unassigned}", tooltip_text(items[1]))
    check(interim, "the unnamed block starts with the first row selected", 1, list and list.selected_index or "<missing>")
    local expected, listed = {}, {}
    for _, group in ipairs(player.force.get_logistic_groups()) do
      if group:sub(1, #SERVICE_MARK) ~= SERVICE_MARK then expected[#expected + 1] = group end
    end
    for index = 2, #items do listed[#listed + 1] = tooltip_text(items[index]) end
    table.sort(expected)
    table.sort(listed)
    check(interim, "the remaining rows contain every player group of the force exactly once",
      helpers.table_to_json(expected), helpers.table_to_json(listed))
    check(interim, "the focus lookup finds the name field of the popup window", "textfield",
      remote.call("shm-orbital-ui-tests", "debug_find", player.index, "shm_ol_group_name"))
    local target = negative and PLAIN_RESERVE or PLAIN_DEPOT
    local position = assert(game.simulation.get_widget_position{type = "text-button", text = target},
      "Native locator did not find the group row: " .. target)
    assert(game.simulation.move_cursor{position = position, speed = 1000}, "Cursor did not reach the group row")
  end, hooks = {
    [1758] = function() game.simulation.mouse_click() end,
    [1762] = function(player)
      local window = player.gui.screen.shm_ol_group
      local list = find(window, "shm_ol_group_list")
      local name = find(window, "shm_ol_group_name")
      check(interim, "clicking a group row leaves the change-group window open", true, window ~= nil and window.visible)
      check(interim, "the native list selected the clicked group row", PLAIN_DEPOT,
        list and tooltip_text(list.items[list.selected_index]) or "<missing>")
      check(interim, "clicking the group row copies its name into the field", PLAIN_DEPOT, name and name.text or "<missing>")
      check(interim, "choosing a row leaves the assignment block unlinked until confirmation", "<unassigned>",
        registry_assignment(probe(), platform.index, 1).blocks[1].group or "<unassigned>")
      game.simulation.write{text = "Iron renamed"}
    end,
    [1766] = function(player)
      local window = player.gui.screen.shm_ol_group
      local list = find(window, "shm_ol_group_list")
      local name = find(window, "shm_ol_group_name")
      check(interim, "typing after a row click edits the name without refocusing the field", "Iron renamed", name and name.text or "<missing>")
      check(interim, "a draft name with no matching group selects no row", 0, list and list.selected_index or "<missing>")
      check(interim, "typing a draft group name creates no force group", true, player.force.get_logistic_group("Iron renamed") == nil)
      hover(assert(find(window, "shm_ol_group_confirm"), "Group confirm button is missing"))
    end,
    [1769] = click,
    [1773] = function(player)
      local filter = registry_assignment(probe(), platform.index, 1)
      linked_group = filter.blocks[1].group
      check(interim, "the confirm closes the change-group window", true, player.gui.screen.shm_ol_group == nil)
      check(interim, "an unknown name creates a vanilla logistic group and links the group to it", "Iron renamed", linked_group)
      check(interim, "the vanilla group carries the items on their slots", "copper-plate@2/50,iron-plate@1/100", group_items(linked_group))
      check(interim, "the vanilla group is not attached to the hub", 0, hub_group_sections(linked_group))
      check(interim, "the link leaves the sections of the assignments alone",
        "1 transport req nauvis|2 transport req nauvis", marks_of(platform))
      local label = find(card(player, platform), "shm_ol_v2_block_name" .. block_id)
      check(interim, "the group header names the linked group", "Iron renamed", label and label.caption or "<missing>")
    end,
  }},
  {id = "add-group", locate_at = 1820, click_at = 1840, element = function(player)
    return element(player, "shm_ol_v2_group_add_" .. platform.index .. "_1")
  end, after = function(player)
    local row = card(player, platform)
    local filter = registry_assignment(probe(), platform.index, 1)
    check(interim, "Add group appends an unnamed empty group", "2/nil/0",
      #filter.blocks .. "/" .. tostring(filter.blocks[2].group) .. "/" .. #filter.blocks[2].items)
    check(interim, "the Add group button stays after adding", true,
      find(row, "shm_ol_v2_group_add_" .. platform.index .. "_1") ~= nil)
    local titles = {}
    local function collect(node)
      if not (node and node.valid) then return end
      if type(node.name) == "string" and string.match(node.name, "^shm_ol_v2_block_name_") then
        local caption = node.caption
        titles[#titles + 1] = node.name .. "=" .. (type(caption) == "table" and tostring(caption[1]) or tostring(caption))
      end
      for _, child in pairs(node.children) do collect(child) end
    end
    collect(row)
    table.sort(titles)
    check(interim, "every group is titled: the linked one by its name, the new one as unassigned",
      "shm_ol_v2_block_name_" .. platform.index .. "_1_1=Iron renamed,shm_ol_v2_block_name_" .. platform.index .. "_1_2=shm-orbital-logistics.block-unassigned",
      table.concat(titles, ","))
    check_shared_quotas(player)
  end},
  {id = "off", locate_at = 1910, click_at = 1930, element = function(player)
    return element(player, "shm_ol_v2_block_active" .. block_id)
  end, after = function(player)
    local filter = registry_assignment(probe(), platform.index, 1)
    check(interim, "the checkbox switches the block off in the registry", false, filter.blocks[1].active)
    check(interim, "the checkbox is unchecked", false,
      (find(card(player, platform), "shm_ol_v2_block_active" .. block_id) or {}).state)
    check(interim, "an off block requests nothing: the sections of the assignment are gone", "2 transport req nauvis",
      marks_of(platform))
    check(interim, "an off block keeps the vanilla group", "copper-plate@2/50,iron-plate@1/100", group_items(linked_group))
    check_stock_lines(interim, "the hover target of a switched-off group has no planetary stock even at its source",
      find(card(player, platform), "shm_ol_v2_quota" .. block_id .. "__hit_1"), "100", "0", "—")
  end},
  {id = "on", locate_at = 2000, click_at = 2020, element = function(player)
    return element(player, "shm_ol_v2_block_active" .. block_id)
  end, after = function()
    local filter = registry_assignment(probe(), platform.index, 1)
    check(interim, "the checkbox switches the block back on", true, filter.blocks[1].active)
    check(interim, "an on block requests again", "1 transport req nauvis|2 transport req nauvis", marks_of(platform))
    check(interim, "a transport with an empty To has no lock section", false, section_of(platform, 1, "hold") ~= nil)
    check(interim, "the re-enabled section lists the items in board order", '["iron-plate",100,"planet","nauvis"]',
      slot_json(platform, 1, "req", "nauvis", "iron-plate"))
  end},
  {id = "block-trash", locate_at = 2090, click_at = 2110, element = function(player)
    return element(player, "shm_ol_v2_block_trash_" .. platform.index .. "_1_2")
  end, after = function(player)
    local row = card(player, platform)
    check(interim, "the trash removes an empty group from the assignment", 1,
      #registry_assignment(probe(), platform.index, 1).blocks)
    check(interim, "the Add group button stays after the removal", true,
      find(row, "shm_ol_v2_group_add_" .. platform.index .. "_1") ~= nil)
    check(interim, "the removed group's header is gone", true,
      find(row, "shm_ol_v2_block_" .. platform.index .. "_1_2") == nil)
  end},
  {id = "select-third", locate_at = 2180, click_at = 2200, element = function(player)
    return element(player, "shm_ol_assignment_name_" .. platform.index .. "_3")
  end, after = function(player)
    local notice = find(card(player, platform), "shm_ol_assignment_notice")
    check(interim, "the refused pick leaves a red notice in the pane of the refused assignment",
      "label/shm-orbital-logistics.warning-rejected", notice and notice.type .. "/" .. tostring(notice.caption[2][1]) or "<missing>")
    check(interim, "the refused assignment still has no items", 0, #registry_assignment(probe(), platform.index, 3).items)
    if negative then
      remote.call("shm-orbital-ui-tests", "debug_board_pick", player.index, platform.index, 3, 1, "steel-plate", 1, 600, 300)
    end
  end},
  {id = "remove", locate_at = 2270, click_at = 2290, element = function(player)
    return element(player, "shm_ol_assignment_trash_" .. platform.index .. "_3")
  end, after = function(player)
    check(interim, "the trash removes the assignment from the registry", 2, #probe().v2[tostring(platform.index)].filters)
    check(interim, "the trash removes its row at once", 2, assignment_row_count(card(player, platform), platform.index))
    check(interim, "the trash leaves the sections of the other assignments alone",
      "1 transport req nauvis|2 transport req nauvis", marks_of(platform))
  end},
  {id = "collapse", locate_at = 2360, click_at = 2380, element = function(player)
    local row = assert(find(card(player, platform), "shm_ol_assignment_name_" .. platform.index .. "_1"), "Renamed row is missing")
    renamed_caption = row.caption
    transport_status = status_key(card(player, platform))
    return assert(find(card(player, platform), "shm_ol_row_toggle"), "Production row toggle is missing")
  end},
  {id = "expand-plain", locate_at = 2450, click_at = 2470, element = function(player)
    return assert(find(card(player, plain), "shm_ol_row_toggle"), "Plain row toggle is missing")
  end, after = function(player)
    check(interim, "the plain platform lists no assignments", 0, assignment_row_count(card(player, plain), plain.index))
    check(interim, "the plain platform offers the add button", true,
      find(card(player, plain), "shm_ol_assignment_add_" .. plain.index) ~= nil)
    check(interim, "the player's groups on the plain hub stay as they are", "true/true",
      tostring(has_group(plain, PLAIN_RESERVE)) .. "/" .. tostring(has_group(plain, PLAIN_DEPOT)))
    force_groups = #player.force.get_logistic_groups()
  end},
  {id = "add-first", locate_at = 2540, click_at = 2560, element = function(player)
    return assert(find(card(player, plain), "shm_ol_assignment_add_" .. plain.index), "Production add button is missing")
  end, after = function(player)
    local state = probe()
    local row = card(player, plain)
    check(interim, "the first assignment registers on the plain platform", 1, #(state.v2[tostring(plain.index)].filters))
    check(interim, "the new assignment starts with the default name", "Assignment 1", registry_assignment(state, plain.index, 1).name)
    check(interim, "the player's reserve group stays on the hub", true, has_group(plain, PLAIN_RESERVE))
    check(interim, "the player's depot group stays on the hub", true, has_group(plain, PLAIN_DEPOT))
    check(interim, "an empty first filter leaves no section and no service group", "/0",
      marks_of(plain) .. "/" .. #plain_service_groups(plain))
    check(interim, "adding an assignment adds no group to the force", force_groups,
      #player.force.get_logistic_groups())
    check(interim, "the new filter is listed at once", 1, assignment_row_count(row, plain.index))
    check(interim, "the new selected row is a toggled button", true,
      (find(row, "shm_ol_assignment_name_" .. plain.index .. "_1") or {}).toggled)
    check(interim, "the new row has no name field until editing starts", true,
      find(row, "shm_ol_assignment_edit_" .. plain.index .. "_1") == nil)
  end},
  {id = "planet", locate_at = 2630, click_at = 2650, element = function(player)
    return assert(find(card(player, platform), "shm_ol_route_planet"), "Production route stop is missing")
  end, after = function(player)
    planet_view = tostring(player.controller_type == defines.controllers.remote) .. "/"
      .. (player.surface and player.surface.name or "<none>") .. "/"
      .. tostring(player.gui.screen.shm_ol_overview ~= nil)
  end},
  {id = "name", locate_at = 2720, click_at = 2740, element = function(player)
    return assert(find(card(player, plain), "shm_ol_row_name"), "Plain row name is missing")
  end, after = function(player)
    local on_platform = player.surface and plain_hub.surface and player.surface.name == plain_hub.surface.name
    hub_view = tostring(player.controller_type == defines.controllers.remote) .. "/"
      .. tostring(on_platform) .. "/"
      .. tostring(player.opened == plain_hub) .. "/"
      .. tostring(player.gui.screen.shm_ol_overview ~= nil) .. "/"
      .. tostring(player.gui.screen.shm_ol_overview and player.gui.screen.shm_ol_overview.style.minimal_width or 0)
    player.opened = nil
    remote.call("shm-orbital-ui-tests", "debug_board_pick", player.index, plain.index, 1, 1, "copper-plate", 1, 600, 300)
  end},
  {id = "pick-confirm", locate_at = 2810, click_at = 2830, element = function(player)
    local window = player.gui.screen.shm_ol_amount
    local slot = board_slot(card(player, plain), "shm_ol_v2_quota_" .. plain.index .. "_1_1", 1)
    local item = window and find(window, "shm_ol_amount_item")
    local field = window and find(window, "shm_ol_amount_value")
    pick_view = (slot and slot.sprite or "<missing>") .. "/"
      .. (item and item.elem_value and (item.elem_value.name .. "|" .. tostring(item.elem_value.quality)) or "<missing>") .. "/"
      .. (field and field.text or "<missing>") .. "/" .. tostring(slot and slot.toggled)
    return assert(find(window, "shm_ol_amount_confirm"), "Amount confirm button is missing after the pick")
  end, after = function(player)
    local slot = board_slot(card(player, plain), "shm_ol_v2_quota_" .. plain.index .. "_1_1", 1)
    pick_closed = tostring(player.gui.screen.shm_ol_amount == nil) .. "/" .. tostring(slot and slot.toggled)
    local entry = registry_assignment(probe(), plain.index, 1).blocks[1].items[1]
    picked_view = entry and (entry.name .. "@" .. tostring(entry.pos) .. "/" .. tostring(entry.min)) or nil
    remote.call("shm-orbital-ui-tests", "debug_assignment", player.index, plain.index, { id = 1, from = { vulcanus = true } })
  end},
  {id = "inactive-click", locate_at = 2900, click_at = 2920, element = function(player)
    local row = card(player, plain)
    local board = "shm_ol_v2_quota_" .. plain.index .. "_1_1"
    local slot = board_slot(row, board, 1)
    inactive_view = tostring(slot and slot.enabled) .. "/"
      .. tostring(find(row, board .. "__hit_1") ~= nil) .. "/"
      .. tostring(slot and slot.style.name)
    inactive_since = game.tick
    return assert(slot, "Picked slot is missing")
  end, after = function(player)
    local overlay = "shm_ol_v2_quota_" .. plain.index .. "_1_1__hit_1"
    local hit = false
    for _, name in ipairs(remote.call("shm-orbital-ui-tests", "debug_hovers", inactive_since)) do
      if string.sub(name, 1, #overlay) == overlay then hit = true end
    end
    inactive_click = tostring(player.gui.screen.shm_ol_amount ~= nil) .. "/" .. tostring(hit)
  end},
  {id = "inactive-confirm", locate_at = 2990, click_at = 3010, element = function(player)
    return assert(find(player.gui.screen.shm_ol_amount, "shm_ol_amount_confirm"), "Amount confirm button is missing after the inactive click")
  end, after = function(player)
    local slot = board_slot(card(player, plain), "shm_ol_v2_quota_" .. plain.index .. "_1_1", 1)
    inactive_closed = tostring(player.gui.screen.shm_ol_amount == nil) .. "/" .. tostring(slot and slot.enabled) .. "/"
      .. tostring(slot and slot.toggled)
  end},
  {id = "drag", locate_at = 3080, click_at = 3100, hooks = remote_drag, element = function(player)
    local board = "shm_ol_v2_quota_" .. plain.index .. "_1_1"
    return assert(board_slot(card(player, plain), board, 1), "Picked slot is missing before the drag")
  end, drag_to = function(player)
    local board = "shm_ol_v2_quota_" .. plain.index .. "_1_1"
    return assert(board_slot(card(player, plain), board, 3), "Third slot is missing before the drag")
  end, after = function(player)
    local board = "shm_ol_v2_quota_" .. plain.index .. "_1_1"
    local first = board_slot(card(player, plain), board, 1)
    local third = board_slot(card(player, plain), board, 3)
    drag_view = (third and (third.type == 'sprite-button' and third.sprite or third.type) or "<none>") .. "/"
      .. (first and (first.type == 'sprite-button' and first.sprite or first.type) or "<none>") .. "/"
      .. tostring(player.gui.screen.shm_ol_amount == nil)
    local items = {}
    for _, entry in ipairs(registry_assignment(probe(), plain.index, 1).blocks[1].items) do
      items[#items + 1] = { name = entry.name, quality = entry.quality, min = entry.min, pos = entry.pos }
    end
    items[#items + 1] = { name = "iron-plate", quality = "rare", min = 150, pos = 2 }
    items[#items + 1] = { name = "iron-plate", quality = "normal", min = 10, pos = 4 }
    local inventory = plain_hub.get_inventory(defines.inventory.hub_main)
    assert(inventory.insert{name = "iron-plate", quality = "normal", count = 200} == 200)
    assert(inventory.insert{name = "iron-plate", quality = "rare", count = 1500} == 1500)
    remote.call("shm-orbital-ui-tests", "debug_board_set", player.index, plain.index, 1, 1, items)
  end},
  {id = "quality", locate_at = 3170, click_at = 3190, hooks = remote_drag_cancel, element = function(player)
    local row = card(player, plain)
    local board = "shm_ol_v2_quota_" .. plain.index .. "_1_1"
    local slot = board_slot(row, board, 2)
    local entry
    for _, held in ipairs(registry_assignment(probe(), plain.index, 1).blocks[1].items) do
      if held.name == "iron-plate" and held.quality == "rare" then entry = held end
    end
    local hit = find(row, board .. "__hit_2")
    check_stock_lines(interim, "the inactive hover target counts only rare iron and has no stock from this orbit", hit, "1.5k", "0", "—")
    check(interim, "the inactive slot names the rare pair in its tooltip heading",
      "[img=item/iron-plate] [item=iron-plate,quality=rare]", tooltip_text(hit and hit.tooltip):match("^[^\n]+"))
    quality_view = (slot and slot.sprite or "<none>") .. "/" .. tostring(slot and slot.quality and slot.quality.name) .. "/"
      .. native_item_tooltip(hit) .. "/"
      .. ((entry and (entry.name .. "|" .. tostring(entry.quality) .. "/" .. tostring(entry.min))) or "<none>") .. "/"
      .. hub_slot_quality(plain, "req", "vulcanus", "iron-plate")
    return assert(slot, "Slot of the rare plate is missing")
  end, after = function(player)
    local window = player.gui.screen.shm_ol_amount
    local item = window and find(window, "shm_ol_amount_item")
    local quality = window and find(window, "shm_ol_amount_quality")
    quality_window = (window and (item and item.elem_value and (item.elem_value.name .. "|" .. tostring(item.elem_value.quality)) or "<none>")
      or "<missing>") .. "/" .. tostring(quality and quality.elem_value or "<missing>")
    return assert(window and find(window, "shm_ol_amount_confirm"), "Amount confirm button is missing after the quality click")
  end},
  {id = "quality-confirm", locate_at = 3260, click_at = 3280, element = function(player)
    return assert(find(player.gui.screen.shm_ol_amount, "shm_ol_amount_confirm"), "Amount confirm button is missing")
  end, after = function(player)
    quality_closed = tostring(player.gui.screen.shm_ol_amount == nil)
    local epic = remote.call("shm-orbital-ui-tests", "debug_board_quality", player.index, plain.index, 1, 1, 2, "epic")
    local normal = remote.call("shm-orbital-ui-tests", "debug_board_quality", player.index, plain.index, 1, 1, 2, "normal")
    local row = card(player, plain)
    local board = "shm_ol_v2_quota_" .. plain.index .. "_1_1"
    local slot = board_slot(row, board, 2)
    quality_changed = tostring(epic) .. "/" .. tostring(normal) .. "/" .. tostring(slot and slot.quality and slot.quality.name) .. "/"
      .. hub_slot_quality(plain, "req", "vulcanus", "iron-plate")
  end},
  {id = "pipette-item", locate_at = 3350, click_at = 3370, control = "pipette", hooks = remote_drag_window, element = function(player)
    return assert(board_slot(card(player, plain), "shm_ol_v2_quota_" .. plain.index .. "_1_1", 2), "Slot of the epic plate is missing")
  end, after = function(player) pipette_item_view = hand(player) end},
  {id = "pipette-planet", locate_at = 3440, click_at = 3460, control = "pipette", element = function(player)
    return assert(find(card(player, platform), "shm_ol_route_planet"), "Route stop is missing")
  end, before = function(player) pipette_item_kept = hand(player) end, after = function(player)
    remote.call("shm-orbital-ui-tests", "debug_pipette", player.index, "nauvis")
    pipette_planet = remote.call("shm-orbital-ui-tests", "debug_pipette_planet", player.index) .. "/"
      .. registry_assignment(probe(), plain.index, 1).from .. "/"
      .. tostring(picker_add(card(player, plain), "shm_ol_v2_from_" .. plain.index .. "_1") ~= nil)
  end},
  {id = "pipette-place", locate_at = 3530, click_at = 3550, element = function(player)
    return assert(picker_add(card(player, plain), "shm_ol_v2_from_" .. plain.index .. "_1"), "Plus of the From picker is missing")
  end, after = function(player)
    pipette_place = registry_assignment(probe(), plain.index, 1).from .. "/"
      .. remote.call("shm-orbital-ui-tests", "debug_pipette_planet", player.index) .. "/"
      .. tostring(picker_add(card(player, plain), "shm_ol_v2_from_" .. plain.index .. "_1") ~= nil)
  end},
  {id = "pipette-replace", locate_at = 3620, click_at = 3640, element = function(player)
    return assert(find(card(player, plain), "shm_ol_v2_from_" .. plain.index .. "_1__vulcanus"), "Chosen planet is missing")
  end, after = function(player)
    pipette_replace = registry_assignment(probe(), plain.index, 1).from .. "/"
      .. tostring(picker_add(card(player, plain), "shm_ol_v2_from_" .. plain.index .. "_1") ~= nil)
  end},
  {id = "pipette-release", locate_at = 3710, click_at = 3730, control = "pipette", element = function(player)
    return assert(find(card(player, plain), "shm_ol_v2_group_add_" .. plain.index .. "_1"), "Add group button is missing")
  end, after = function(player)
    pipette_released = remote.call("shm-orbital-ui-tests", "debug_pipette_planet", player.index)
  end},
  {id = "pipette-unknown", locate_at = 3800, click_at = 3820, element = function(player)
    remote.call("shm-orbital-ui-tests", "debug_pipette", player.index, "muluna")
    return assert(picker_add(card(player, plain), "shm_ol_v2_from_" .. plain.index .. "_1"), "Plus of the From picker is missing")
  end, hooks = lost_group, after = function(player)
    pipette_unknown = registry_assignment(probe(), plain.index, 1).from
  end}
}

function scenario.frame(player)
  local frame = assert(player.gui.screen.shm_ol_overview)
  return {x = frame.location.x, y = frame.location.y, width = frame.style.minimal_width, height = frame.style.minimal_height}
end

function scenario.reference_title(player)
  local title = assert(player.gui.screen.shm_ol_overview).children[1].children[1]
  assert(title.type == "label" and title.get_mod() == OWNER, "Production title is missing")
  return {caption = title.caption, style = title.style.name}
end

function scenario.before(player)
  local checks = {}
  local row = card(player, platform)
  local board = "shm_ol_v2_quota" .. block_id
  check(checks, "production mod is loaded", true, script.active_mods[OWNER] ~= nil)
  check(checks, "the single on_tick dispatcher runs model, engine, button and focus without errors", 0,
    select(2, pcall(remote.call, OWNER, "on_game_tick")))
  seed_service_group(platform)
  check(checks, "expanded platform row belongs to the production mod", OWNER, row.get_mod())
  check(checks, "platform row is expanded by native input", true, find(row, "shm_ol_row_detail") ~= nil)
  check(checks, "the adapter registered the seeded filters", 2, assignment_row_count(row, platform.index))
  check(checks, "the first row is selected and toggled", true,
    (find(row, "shm_ol_assignment_name_" .. platform.index .. "_1") or {}).toggled)
  check(checks, "no name field is mounted before a click", true,
    find(row, "shm_ol_assignment_edit_" .. platform.index .. "_1") == nil)
  check(checks, "the reserve pane shows the source group", true,
    find(row, "shm_ol_v2_source_" .. platform.index .. "_1") ~= nil)
  check(checks, "the reserve pane shows no delivery radio: only a transport delivers", true,
    find(row, "shm_ol_v2_sink_" .. platform.index .. "_1") == nil)
  local add = find(row, "shm_ol_assignment_add_" .. platform.index)
  check(checks, "the add button is an icon button in the list header", "sprite-button/shm_ol_assignment_header_" .. platform.index,
    add and add.type .. "/" .. add.parent.name or "<missing>")
  local source = find(row, "shm_ol_v2_source_" .. platform.index .. "_1")
  check(checks, "the source is a radio group with the planet option checked", "radiobutton/3/true,false",
    source and source.children[1].type .. "/" .. #source.children .. "/"
      .. tostring(source.children[1].state) .. "," .. tostring(source.children[2].state) or "<missing>")
  local trash = find(row, "shm_ol_assignment_trash_" .. platform.index .. "_1")
  check(checks, "every filter row carries a red trash", "red_slot_button", trash and trash.style.name or "<missing>")
  check(checks, "the pane has no big remove button", true, find(row, "shm_ol_v2_remove_" .. platform.index .. "_1") == nil)
  check(checks, "the old panel giving block is gone", true, find(row, "shm_ol_now") == nil)
  check(checks, "hub providing starts from the seeded state", false, hub.providing_to_other_platforms)
  check(checks, "the hub carries the four sections of the two seeded assignments, each under its marker",
    "1 reserve hold|1 reserve req nauvis|2 depot hold|2 depot req nauvis", marks_of(platform))
  check(checks, "every service section of the hub is unnamed and the force lists no service group of the mod", "0/0",
    service_sections_named(platform) .. "/" .. service_groups(platform))
  check(checks, "the iron request slot carries its source planet behind the marker", '["iron-plate",100,"planet","nauvis"]',
    slot_json(platform, 1, "req", "nauvis", "iron-plate"))
  check(checks, "the name button of an assignment carries the tooltip key of its kind with the kind name as its parameter, no section name",
    "shm-orbital-logistics.assignment-tooltip-reserve/shm-orbital-logistics.kind-reserve", assignment_tooltip(player, 1))
  check(checks, "the item board shows the items and the empty rest of the row", 10, board_slot_count(row, board))
  check(checks, "the board lists the items by name", "item/copper-plate,item/iron-plate",
    (board_slot(row, board, 1) or {}).sprite .. "," .. (board_slot(row, board, 2) or {}).sprite)
  local first = find(row, board .. "__count_1")
  local second = find(row, board .. "__count_2")
  check(checks, "the minimum sits inside the first slot as a caption", "label/50",
    first and (first.type .. "/" .. first.caption) or "<missing>")
  check(checks, "the second slot shows its minimum too", "label/100",
    second and (second.type .. "/" .. second.caption) or "<missing>")
  remote.call("shm-orbital-ui-tests", "debug_refresh_overview", player.force.name)
  check_stock_lines(checks, "the open slot follows a planet-only stock change and omits the rare plates in both inventories",
    board_slot(row, board, 2), "100", "0", "14")
  check(checks, "the minimum is the board caption, right-aligned in the slot by its style", "label/shm_ol_board_caption",
    first and (first.type .. "/" .. first.style.name) or "<missing>")
  check(checks, "a slot short of its minimum with nothing on the way is red", "red_slot_button", slot_style(row, board, 1))
  check(checks, "a slot with its minimum on the hub stays plain", "slot_button", slot_style(row, board, 2))
  check(checks, "the slot carries no in-transit number: the count stays in the tooltip", true,
    find(row, board .. "__transit_1") == nil and find(row, board .. "__transit_2") == nil)
  check(checks, "the board has no add-item button or per-row trash", true,
    find(row, board .. "__add_0") == nil and find(row, board .. "__remove_1") == nil)
  check(checks, "the empty slot is a picker without a minimum field", "choose-elem-button",
    (board_slot(row, board, 3) or {}).type)
  local group_name = find(row, "shm_ol_v2_block_name" .. block_id)
  check(checks, "an unnamed group is titled like a hub section", "shm-orbital-logistics.block-unassigned",
    group_name and group_name.caption[1] or "<missing>")
  local group_header = find(row, "shm_ol_v2_block" .. block_id)
  local grip = find(row, "shm_ol_v2_block_grip" .. block_id)
  local group_trash = find(row, "shm_ol_v2_block_trash" .. block_id)
  check(checks, "the group header keeps its checkbox, name, pencil and red trash alongside the grip",
    "checkbox,label,sprite-button,grip,sprite-button/red_slot_button",
    group_header and grip and group_trash and (child_types(group_header, grip) .. "/" .. group_trash.style.name) or "<missing>")
  check(checks, "Add group sits under the groups", "button",
    (find(row, "shm_ol_v2_group_add_" .. platform.index .. "_1") or {}).type)
  check(checks, "no amount window is open before a click", true, player.gui.screen.shm_ol_amount == nil)
  check(checks, "the state is one status line", "shm-orbital-logistics.state-reserve-planet", status_key(row))
  local arrow = find(card(player, loop), "shm_ol_route_arrow")
  local tip = arrow and arrow.tooltip or nil
  check(checks, "the leg tooltip names both planets in words", "space-location-name.nauvis/ → /space-location-name.gleba",
    type(tip) == "table" and type(tip[2]) == "table" and (tostring(tip[2][1]) .. "/" .. tostring(tip[3]) .. "/" .. tostring(tip[4][1])) or "<missing>")
  local planets, arrows, toggled = {}, 0, 0
  local function collect(node)
    if not (node and node.valid) then return end
    if node.name == "shm_ol_route_planet" then
      planets[#planets + 1] = node.sprite
      if node.toggled then toggled = #planets end
    elseif node.name == "shm_ol_route_arrow" then
      arrows = arrows + 1
    end
    for _, child in pairs(node.children) do collect(child) end
  end
  collect(card(player, loop))
  check(checks, "a long loop is a window of seven stops around the current one", "7/8/4",
    #planets .. "/" .. arrows .. "/" .. toggled)
  check(checks, "the window closes over the end of the schedule: stops 14–16 and 1–4",
    "space-location/gleba,space-location/nauvis,space-location/vulcanus,space-location/nauvis,"
      .. "space-location/vulcanus,space-location/nauvis,space-location/fulgora", table.concat(planets, ","))
  return checks
end

function scenario.checks(player, observed)
  local checks = {}
  for _, value in ipairs(interim) do checks[#checks + 1] = value end
  local names, owned, checkbox_clicks = {}, true, 0
  for _, event in ipairs(observed) do
    owned = owned and event.owner == OWNER
    if event.tick < reorder.started then
      if event.name == "shm_ol_v2_block_active" .. block_id then
        checkbox_clicks = checkbox_clicks + 1
      elseif event.name ~= "shm_ol_v2_quota_" .. plain.index .. "_1_1__hit_2"
        and not event.name:match("^shm_ol_v2_quota_" .. platform.index .. "_3_1__slot_1_%d+$")
        and event.name ~= "shm_ol_assignment_pick_" .. platform.index .. "_2_transport" then
        names[#names + 1] = event.name
      end
    end
  end
  check(checks, "native editor clicks before the reorder cases hit real production targets in order", table.concat({
    "shm_ol_overview_button", "shm_ol_row_toggle", "shm_ol_assignment_add_" .. platform.index,
    "shm_ol_assignment_name_" .. platform.index .. "_2",
    "shm_ol_v2_supply_" .. platform.index .. "_2__2",
    "shm_ol_v2_proxy_" .. platform.index .. "_2",
    "shm_ol_v2_proxy_" .. platform.index .. "_2",
    "shm_ol_v2_proxy_" .. platform.index .. "_2",
    "shm_ol_assignment_pencil_" .. platform.index .. "_2",
    "shm_ol_assignment_kind_" .. platform.index .. "_2",
    "shm_ol_assignment_name_" .. platform.index .. "_1",
    "shm_ol_v2_source_" .. platform.index .. "_1__2",
    "shm_ol_v2_source_" .. platform.index .. "_1__1",
    "shm_ol_v2_sink_" .. platform.index .. "_1__2",
    "shm_ol_v2_sink_" .. platform.index .. "_1__3",
    "shm_ol_v2_quota" .. block_id .. "__slot_1",
    "shm_ol_v2_block_pencil" .. block_id,
    "shm_ol_v2_group_add_" .. platform.index .. "_1",
    "shm_ol_assignment_name_" .. platform.index .. "_3",
    "shm_ol_row_toggle", "shm_ol_row_toggle",
    "shm_ol_assignment_add_" .. plain.index, "shm_ol_route_planet", "shm_ol_row_name",
    "shm_ol_v2_quota_" .. plain.index .. "_1_1__hit_1",
    "shm_ol_row_toggle", "shm_ol_assignment_name_" .. platform.index .. "_2", "shm_ol_row_toggle",
    "shm_ol_modal_close"
  }, ","), table.concat(names, ","))
  check(checks, "all on_gui_click events belong to the production mod", true, owned)
  check(checks, "a click on a route stop opens the planet in remote view and keeps the modal",
    "true/nauvis/true", planet_view or "<missing>")
  check(checks, "a click on a platform name opens its hub, brings the view to the platform and keeps the modal",
    "true/true/true/true/560", hub_view or "<missing>")
  check(checks, "a pick in an empty slot adds the item with zero and opens its amount window on the highlighted slot",
    "item/copper-plate/copper-plate|normal/0/true", pick_view or "<missing>")
  check(checks, "confirming the picked slot closes the window and clears its highlight", "true/false", pick_closed or "<missing>")
  check(checks, "the picked item is registered on its slot with the minimum zero", "copper-plate@1/0",
    picked_view or "<missing>")
  check(checks, "a slot where the assignment cannot take the item is switched off with a click overlay in the plain style",
    "false/true/slot_button", inactive_view or "<missing>")
  check(checks, "a click on an inactive slot opens its amount window and the overlay raises hover",
    "true/true", inactive_click or "<missing>")
  check(checks, "confirming closes the window; the inactive slot stays switched off without highlight",
    "true/false/false", inactive_closed or "<missing>")
  check(checks, "a press-and-hold drag moves the item to the third slot and opens no amount window",
    "item/copper-plate/choose-elem-button/true", drag_view or "<missing>")
  check(checks, "a rare slot keeps the quality mark and native item description; the registry and the hub hold the pair",
    "item/iron-plate/rare/item/iron-plate/iron-plate|rare/150/normal/10,rare/150", quality_view or "<missing>")
  check(checks, "the second modal of the filter names the pair and shows the quality choice",
    "iron-plate|rare/rare", quality_window or "<missing>")
  check(checks, "confirming closes the second modal", "true", quality_closed or "<missing>")
  check(checks, "the quality choice writes another quality and refuses the quality held on another slot",
    "true/false/epic/epic/150,normal/10", quality_changed or "<missing>")
  check(checks, "the pipette key over a route stop puts the planet icon into the hand; the picker keeps its places and its plus",
    "nauvis/vulcanus/true", pipette_planet or "<missing>")
  check(checks, "a left click on the plus under the planet pipette adds the planet and keeps the hand and the plus",
    "nauvis,vulcanus/nauvis/true", pipette_place or "<missing>")
  check(checks, "a click on a chosen planet under the planet pipette replaces it", "nauvis/true", pipette_replace or "<missing>")
  check(checks, "the pipette key away from the planets releases the hand", "", pipette_released or "<missing>")
  check(checks, "a name that is no space location never reaches the picker", "nauvis", pipette_unknown or "<missing>")
  check(checks, "thirty normal plates are put into the character's inventory before the pipette key", "30",
    pipette_own_inserted or "<missing>")
  check(checks, "thirty normal plates lie in the character's inventory before the pipette key", "normal=30",
    pipette_own_before or "<missing>")
  check(checks, "Q over a filled slot in the character view takes the player's own stack of the pair into the hand",
    "stack:iron-plate|normal|30", pipette_character or "<missing>")
  check(checks, "the taken stack left the character's inventory", "", pipette_own_taken or "<missing>")
  check(checks, "Q away from the slots empties the hand in the character view", "", pipette_character_cleared or "<missing>")
  check(checks, "the own stack is back in the character's inventory after the hand is returned", "normal=30",
    pipette_own_back or "<missing>")
  check(checks, "Q over a filled slot whose pair is not in the inventory gives a ghost of the pair in the character view",
    "ghost:copper-plate|normal", pipette_missing or "<missing>")
  check(checks, "the ghost takes no plate: the inventory of the pair stays empty", "", pipette_missing_stock or "<missing>")
  check(checks, "Q away empties the hand after the ghost in the character view", "", pipette_missing_cleared or "<missing>")
  check(checks, "no plate appears in the inventory after the ghost is gone", "", pipette_missing_after or "<missing>")
  check(checks, "ten epic plates are put into the character's inventory before the remote view", "10",
    pipette_item_stocked or "<missing>")
  check(checks, "a press on a filled slot puts a ghost of the pair into the hand in the character view",
    "ghost:copper-plate|normal", drag_character_hand or "<missing>")
  check(checks, "the release over another slot empties the hand", "", drag_character_released or "<missing>")
  check(checks, "the dragged pair stands on the third slot", "sprite-button/item/copper-plate/copper-plate|normal",
    drag_character_moved or "<missing>")
  check(checks, "a second press on the moved pair puts its ghost into the hand again", "ghost:copper-plate|normal",
    drag_back_hand or "<missing>")
  check(checks, "a second drag puts the pair back and leaves the first row as it was",
    "sprite-button/item/copper-plate/copper-plate|normal/sprite-button/item/iron-plate/iron-plate|normal/choose-elem-button/<choose-elem-button>/nil|nil",
    drag_character_back or "<missing>")
  check(checks, "the second drag ends with an empty hand", "", drag_character_hand_end or "<missing>")
  check(checks, "the drags in the character view create no plate in the inventory", "", drag_character_stock or "<missing>")
  check(checks, "a drag cancelled over the block label shows the ghost, then empties the hand and keeps the pair on its slot",
    "ghost:copper-plate|normal//sprite-button/item/copper-plate/copper-plate|normal", drag_cancel_view or "<missing>")
  check(checks, "a drag released off the board keeps the ghost of the pair in the hand",
    "ghost:iron-plate|normal", drag_window_kept or "<missing>")
  check(checks, "the off-board release moves no pair", "sprite-button/item/iron-plate/iron-plate|normal",
    drag_window_slot or "<missing>")
  check(checks, "the hand is empty three ticks after the sixty-tick window", "", drag_window_expired or "<missing>")
  check(checks, "the off-board release changes no stock of the plates", "epic=10,normal=30", drag_window_stock or "<missing>")
  check(checks, "the stock of the plates before the pipette key in the remote view", "epic=10,normal=30",
    pipette_item_stock_before or "<missing>")
  check(checks, "Q over a filled slot in the remote view puts a ghost of the pair into the hand at once",
    "ghost:iron-plate|epic", pipette_item_early or "<missing>")
  check(checks, "the plates stay in the character's inventory: the ghost took no real stack", "epic=10,normal=30",
    pipette_item_stock or "<missing>")
  check(checks, "the ghost of the pair is read from the hand five ticks after Q in the remote view",
    "ghost:iron-plate|epic", pipette_item_view or "<missing>")
  check(checks, "the ghost of the pair is still in the hand seventy ticks later", "ghost:iron-plate|epic", pipette_item_kept or "<missing>")
  check(checks, "the hand is empty before a pair is taken from another platform", "", pipette_item_free or "<missing>")
  check(checks, "Q over a filled slot of another platform takes its pair as a ghost", "ghost:steel-plate|normal",
    pipette_item_taken or "<missing>")
  check(checks, "a left click with the ghost on an empty slot of another platform puts the pair there as a filled slot",
    "sprite-button/item/steel-plate/steel-plate|normal", pipette_item_slot or "<missing>")
  check(checks, "the placed pair is registered on the fifth slot of the other platform with zero",
    "iron-plate|epic@2/150,copper-plate|normal@3/0,iron-plate|normal@4/10,steel-plate|normal@5/0", pipette_item_placed or "<missing>")
  check(checks, "the placement opens the amount window under the clicked slot", "true", pipette_item_window or "<missing>")
  check(checks, "the placement keeps the ghost in the hand", "ghost:steel-plate|normal", pipette_item_hand or "<missing>")
  check(checks, "Q away from the slots empties the hand in the remote view", "", pipette_item_cleared or "<missing>")
  check(checks, "the stock of the plates is the same after the hand is returned in the remote view", "epic=10,normal=30",
    pipette_item_stock_after or "<missing>")
  check(checks, "the press-and-hold drag in the remote view shows a ghost of the pair in the hand",
    "ghost:copper-plate|normal", remote_drag_hand or "<missing>")
  check(checks, "the hand is empty after the drag over another slot in the remote view", "", remote_drag_released or "<missing>")
  check(checks, "the drag over another slot creates no plate in the remote view", "", remote_drag_stock or "<missing>")
  check(checks, "a drag cancelled over the block label in the remote view shows the ghost, then empties the hand",
    "ghost:copper-plate|normal//sprite-button/item/copper-plate/copper-plate|normal", remote_cancel_view or "<missing>")
  check(checks, "the cancelled drag in the remote view creates no plate", "", remote_cancel_stock or "<missing>")
  check(checks, "a drag released off the board in the remote view keeps the ghost of the pair in the hand",
    "ghost:copper-plate|normal", remote_window_kept or "<missing>")
  check(checks, "the off-board release in the remote view moves no pair", "sprite-button/item/copper-plate/copper-plate|normal",
    remote_window_slot or "<missing>")
  check(checks, "the hand is empty three ticks after the sixty-tick window in the remote view", "",
    remote_window_expired or "<missing>")
  check(checks, "Q over a filled slot takes the ghost again before the window is closed", "ghost:iron-plate|epic",
    pipette_close_taken or "<missing>")
  check(checks, "closing the window with the ghost in the hand empties the hand", "", pipette_close_cleared or "<missing>")
  check(checks, "the window is hidden by its close button", "true", pipette_close_hidden or "<missing>")
  check(checks, "the window is shown again after the test adapter opens it", "true", pipette_reopened or "<missing>")
  check(checks, "the hub providing flag stays off with the proxy on", false, hub.providing_to_other_platforms)
  check(checks, "the renamed filter is listed under its new name", "Iron renamed", renamed_caption or "<missing>")
  check(checks, "the transport status names the source planet the platform orbits",
    "shm-orbital-logistics.state-transport-source", transport_status or "<missing>")
  local slot_click
  for _, event in ipairs(observed) do
    if not slot_click and event.name == "shm_ol_v2_quota" .. block_id .. "__slot_1" then slot_click = event end
  end
  check(checks, "the amount window opened right under the clicked slot",
    slot_click and slot_click.cursor and ((slot_click.cursor.x - 202) .. "," .. (slot_click.cursor.y + 24)) or "<no cursor>",
    amount_location or "<missing>")
  check(checks, "the linked vanilla group stays in the force without hub sections", "0/2",
    hub_group_sections(linked_group) .. "/" .. group_filter_count(linked_group))
  check(checks, "a block linked to a vanilla group is titled by the group name, switched on, with its items on their slots",
    "name:" .. LOST_GROUP .. "/true/false/" .. LOST_BOARD, lost_linked or "<missing>")
  check(checks, "the registry keeps the copy of the linked items with their positions", LOST_GROUP .. "/" .. LOST_ITEMS,
    lost_registry or "<missing>")
  check(checks, "the hub window of the platform opens by script for the vanilla path", "true", lost_window or "<missing>")
  check(checks, "closing the hub window right after the group was deleted outside the mod makes the block unassigned at once, three ticks later and before any controller circle: not red, the same flag, board and items",
    LOST_KEPT .. "/3/true", lost_closed or "<missing>")
  check(checks, "the next controller circle does the same for a group lost while no window is open", LOST_KEPT, lost_circled or "<missing>")
  check(checks, "losing a group writes no slot of the hub, by the window and by the circle, and leaves its sections as they were",
    "0/0/0/0/" .. (lost_marks or ""), (lost_writes or "") .. "/" .. marks_of(plain))
  check(checks, "the hub ends with the two request sections of the transport assignments and no lock",
    "1 transport req nauvis|2 transport req nauvis", marks_of(platform))
  check(checks, "the force lists no service group of the mod at the end", 0, service_groups(platform))
  check(checks, "the name button of the depot row carries the tooltip key of the depot kind",
    "shm-orbital-logistics.assignment-tooltip-depot/shm-orbital-logistics.kind-depot", depot_tooltip or "<missing>")
  local state = probe()
  check(checks, "the registry ends with the two seeded filters", 2, #state.v2[tostring(platform.index)].filters)
  check(checks, "the plain platform ends with one filter", 1, #state.v2[tostring(plain.index)].filters)
  return checks
end

return scenario
