local scenario = {
  name = "orbital",
  capture = {before = 575},
  result_at = 700,
  deadline = {before = 2700, complete = 3200}
}
local platform_index
local negative
local header_position
local route_elements
local retired_hub
local retired_off
local retired_own_group
local retired_mirror_group
local RETIRED_OWN = "⚙ Orbital Logistics — auto #"
local RETIRED_DEPOT = "⚙ Orbital Logistics — depot #"
local PLANET_ICON = "shm-ol-planet-"
local hand = {}
local close_checks = {}
local assignment

local function find(root, name)
  if not (root and root.valid) then return nil end
  if root.name == name then return root end
  for _, child in pairs(root.children) do
    local found = find(child, name)
    if found then return found end
  end
end

local function section_of(group)
  local sections = retired_hub.get_logistic_sections()
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    if section.group == group then return section end
  end
  return nil
end

local function window(player)
  return assert(find(player.gui.screen, "shm_ol_overview"), "Overview window is missing")
end

local function row(player)
  return assert(find(window(player), "shm_ol_row_" .. platform_index), "Platform row is missing")
end

local function toggle(player)
  return assert(find(row(player), "shm_ol_row_toggle"), "Row toggle is missing")
end

local function read_hand(player, key)
  hand[key] = remote.call("shm-orbital-ui-tests", "debug_cursor_read", player.index)
end

local function overview_button(player)
  return assert(find(player.gui.top, "shm_ol_overview_button"), "Overview button is missing")
end

local function close_button(player)
  return assert(find(window(player), "shm_ol_modal_close"), "Close button is missing")
end

local function board_slot(player)
  return assert(find(row(player), "shm_ol_v2_quota_" .. platform_index .. "_" .. assignment .. "_1__slot_1"),
    "Filled slot for the pipette is missing")
end

local function check_close(name, expected, actual)
  close_checks[#close_checks + 1] = {name = name, expected = expected, actual = actual}
end

local function check_stack(player, label, held)
  local stack = remote.call("shm-orbital-ui-tests", "debug_cursor_hand", player.index)
  local inventory = player.character.get_main_inventory()
  check_close(label .. ": stack in hand", held and "stack:iron-plate|rare|7" or "", stack)
  check_close(label .. ": plates in inventory", held and 0 or 7, inventory.get_item_count{name = "iron-plate", quality = "rare"})
end

local function check_hidden(player, label)
  check_close(label .. ": overview hidden", false, window(player).visible)
  check_close(label .. ": native GUI released", true, player.opened == nil)
  check_stack(player, label, false)
end

local function check_reopened(player, label)
  local frame = window(player)
  check_close(label .. ": expanded overview active again", true,
    frame.visible and player.opened == frame and board_slot(player).valid)
  check_stack(player, label, false)
end

local function stops(player)
  local found = {}
  local function walk(root)
    for _, child in ipairs(root.children) do
      if child.tags.route_stop then found[#found + 1] = child end
      walk(child)
    end
  end
  walk(assert(find(row(player), "shm_ol_route")))
  table.sort(found, function(a, b) return a.tags.route_stop < b.tags.route_stop end)
  return found
end

local function add_button(player)
  return assert(find(row(player), "shm_ol_assignment_add_" .. platform_index), "Add button is missing")
end

local function header_center()
  return assert(game.simulation.get_widget_position{type = "text-button", text = "UI collapse probe"}, "Platform name button is not rendered")
end

local function list_scroll(player)
  local parent = row(player).parent
  while parent and parent.type ~= "scroll-pane" do parent = parent.parent end
  return assert(parent, "Platform list scroll-pane is missing")
end

local function route_parts(player)
  local parts = {planets = {}, arrows = {}}
  local function walk(root)
    for _, child in ipairs(root.children) do
      if child.tags.route_stop then parts.planets[#parts.planets + 1] = child end
      if child.tags.route_leg then parts.arrows[#parts.arrows + 1] = child end
      walk(child)
    end
  end
  walk(assert(find(row(player), "shm_ol_route")))
  return parts
end

local function route_checks(player)
  local parts = route_parts(player)
  local sprites, styles, toggled, arrows, same = {}, {}, {}, {}, true
  local sized = true
  for index, planet in ipairs(parts.planets) do
    sprites[#sprites + 1] = planet.sprite
    styles[#styles + 1] = planet.style.name
    toggled[#toggled + 1] = tostring(planet.toggled)
    sized = sized and planet.style.minimal_width == 32 and planet.style.minimal_height == 32
      and planet.style.left_padding == 0 and planet.style.right_padding == 0
      and planet.style.top_padding == 0 and planet.style.bottom_padding == 0
    if planet ~= route_elements.planets[index] then same = false end
  end
  for index, arrow in ipairs(parts.arrows) do
    arrows[#arrows + 1] = arrow.sprite
    if arrow ~= route_elements.arrows[index] then same = false end
  end
  return {
    {name = "complete schedule stays in record order", expected = "space-location/nauvis,space-location/vulcanus,space-location/fulgora", actual = table.concat(sprites, ",")},
    {name = "schedule includes its closing circular arrow", expected = "shm-ol-route-arrow,shm-ol-route-arrow,shm-ol-route-loop", actual = table.concat(arrows, ",")},
    {name = "every planet is drawn the same way, as a slot button", expected = "slot_button,slot_button,slot_button", actual = table.concat(styles, ",")},
    {name = "only the occupied planet is toggled", expected = "true,false,false", actual = table.concat(toggled, ",")},
    {name = "planets keep 32x32 and zero padding", expected = true, actual = sized},
    {name = "native clicks and refresh preserve route elements", expected = true, actual = same}
  }
end

local function with_route_checks(checks, player)
  for _, check in ipairs(route_checks(player)) do checks[#checks + 1] = check end
  return checks
end

function scenario.setup(player, options)
  negative = options.negative
  local owner = remote.call("shm-orbital-ui-tests", "prepare_player", player.index)
  assert(owner == "shm-orbital-logistics", "Setup did not create the production overview button")
  player.force.research_all_technologies()
  local platform = assert(player.force.create_space_platform{
    name = "UI collapse probe", planet = "nauvis", starter_pack = "space-platform-starter-pack"
  })
  platform.apply_starter_pack()
  platform.schedule = {current = 1, records = {
    {station = "nauvis", wait_conditions = {{type = "time", ticks = 600}}},
    {station = "vulcanus", wait_conditions = {{type = "time", ticks = 600}}},
    {station = "fulgora", wait_conditions = {{type = "time", ticks = 600}}}
  }}
  platform.paused = true
  platform_index = platform.index
  local hub = assert(platform.hub)
  hub.request_missing_construction_materials = false
  hub.providing_to_other_platforms = false
  local section = hub.get_logistic_sections().add_section("UI reserve")
  section.set_slot(1, {
    value = {type = "item", name = "iron-plate", quality = "normal", comparator = "="},
    min = 100, request_from = "planet", import_from = "nauvis"
  })
  hub.insert{name = "iron-plate", count = 50}
  retired_hub = hub
  local sections = hub.get_logistic_sections()
  local function player_section(name)
    local added = assert(sections.add_section(name))
    added.set_slot(1, {
      value = {type = "item", name = "copper-plate", quality = "normal", comparator = "="},
      min = 50, request_from = "all"
    })
    return added
  end
  retired_off = player_section("UI cargo held")
  retired_off.active = false
  local manual = player_section("UI cargo off by hand")
  manual.active = false
  retired_own_group = RETIRED_OWN .. platform.index
  assert(sections.add_section(retired_own_group))
  retired_mirror_group = RETIRED_DEPOT .. platform.index .. " — control 1"
  assert(sections.add_section(retired_mirror_group))
  remote.call("shm-orbital-ui-tests", "debug_legacy_seed", platform.index, hub.unit_number, "UI cargo held")
  remote.call("shm-orbital-logistics", "pass")
end

scenario.actions = {
  {id = "open", locate_at = 30, click_at = 45, element = overview_button},
  {id = "expand", locate_at = 75, click_at = 90, element = function(player)
    header_position = header_center()
    route_elements = route_parts(player)
    return toggle(player)
  end, after = function(player)
    remote.call("shm-orbital-ui-tests", "debug_migrate")
  end},
  {id = "take-for-cross", locate_at = 125, click_at = 136, control = "pipette", element = board_slot,
    before = function(player)
      player.cheat_mode = false
      local inventory = player.character.get_main_inventory()
      assert(inventory.insert{name = "iron-plate", quality = "rare", count = 7} == 7)
      assignment = remote.call("shm-orbital-ui-tests", "debug_assignment_add", player.index, platform_index)
      remote.call("shm-orbital-ui-tests", "debug_board_set", player.index, platform_index, assignment, 1,
        {{name = "iron-plate", quality = "rare", min = 0}})
    end},
  {id = "close-cross", locate_at = 147, click_at = 154, element = close_button,
    before = function(player) check_stack(player, "before the cross", true) end,
    after = function(player) check_hidden(player, "cross") end},
  {id = "reopen-cross", locate_at = 166, click_at = 177, element = overview_button,
    after = function(player) check_reopened(player, "after the cross") end},
  {id = "take-for-key", locate_at = 190, click_at = 200, control = "pipette", element = board_slot},
  {id = "close-key", locate_at = 211, click_at = 220, control = "toggle-menu", element = close_button,
    before = function(player)
      check_stack(player, "before the close control", true)
      check_close("overview owns the close control", true, player.opened == window(player))
    end,
    after = function(player) check_hidden(player, "close control") end},
  {id = "reopen-key", locate_at = 232, click_at = 242, element = overview_button,
    after = function(player)
      check_reopened(player, "after the close control")
      remote.call("shm-orbital-ui-tests", "debug_assignment_remove", player.index, platform_index, assignment)
    end},
  {id = "q-first", locate_at = 255, click_at = 265, control = "pipette", element = function(player)
    return assert(stops(player)[1], "First route stop is missing")
  end, after = function(player) read_hand(player, "first") end},
  {id = "hub-name", locate_at = 275, click_at = 280, element = function(player)
    return assert(find(row(player), "shm_ol_row_name"), "Platform name button is missing")
  end, before = function(player) read_hand(player, "first_kept") end,
    after = function(player)
      read_hand(player, "after_hub")
      check_close("opening the hub leaves the overview visible beside it", true,
        player.opened == retired_hub and window(player).visible)
    end,
    hooks = { [335] = function(player) player.opened = nil end }},
  {id = "q-remote", locate_at = 360, click_at = 370, control = "pipette", element = function(player)
    return assert(stops(player)[1], "First route stop is missing")
  end, after = function(player)
    read_hand(player, "remote")
    check_close("closing the hub restores the active overview", true, player.opened == window(player))
  end},
  {id = "stop-click", locate_at = 380, click_at = 390, element = function(player)
    return assert(stops(player)[2], "Second route stop is missing")
  end, before = function(player) read_hand(player, "remote_kept") end,
    after = function(player) read_hand(player, "after_stop") end},
  {id = "q-after-stop", locate_at = 405, click_at = 415, control = "pipette", element = function(player)
    return assert(stops(player)[1], "First route stop is missing")
  end, after = function(player)
    read_hand(player, "after_stop_q")
    check_close("the route stop leaves the overview active in remote view", true,
      player.controller_type == defines.controllers.remote and player.opened == window(player))
    header_position = header_center()
    route_elements = route_parts(player)
  end},
  {id = "q-release", locate_at = 425, click_at = 435, control = "pipette", element = add_button,
    after = function(player) read_hand(player, "released") end},
  {id = "collapse", locate_at = 620, click_at = 650, element = function(player)
    local button = toggle(player)
    if negative then button.enabled = false end
    return button
  end}
}

function scenario.frame(player)
  local frame = assert(player.gui.screen.shm_ol_overview)
  local location = frame.location
  return {x = location.x, y = location.y, width = frame.style.minimal_width, height = frame.style.minimal_height}
end

function scenario.reference_title(player)
  local frame = assert(player.gui.screen.shm_ol_overview)
  local title = frame.children[1].children[1]
  assert(title.type == "label" and title.get_mod() == "shm-orbital-logistics", "Production title is missing")
  return {caption = title.caption, style = title.style.name}
end

function scenario.before(player)
  local item = row(player)
  local button = assert(find(player.gui.top, "shm_ol_overview_button"))
  local scroll = list_scroll(player)
  local position = header_center()
  return with_route_checks({
    {name = "overview button uses shared mod-gui frame", expected = "mod_gui_inner_frame", actual = button.parent.name},
    {name = "overview button style", expected = "shm_ol_mod_button", actual = button.style.name},
    {name = "overview button width", expected = 37, actual = button.style.minimal_width},
    {name = "overview button height", expected = 37, actual = button.style.minimal_height},
    {name = "legacy top-level button removed", expected = true, actual = player.gui.top.shm_ol_overview_button == nil},
    {name = "platform list has no activation frame", expected = "naked_scroll_pane", actual = scroll.style.name},
    {name = "platform list forbids horizontal scrolling", expected = "never", actual = scroll.horizontal_scroll_policy},
    {name = "platform list reserves its vertical gutter", expected = "auto-and-reserve-space", actual = scroll.vertical_scroll_policy},
    {name = "scroll activation does not add left padding", expected = 0, actual = scroll.style.extra_left_padding_when_activated or false},
    {name = "scroll activation does not add right padding", expected = 0, actual = scroll.style.extra_right_padding_when_activated or false},
    {name = "platform header x stays fixed on expand", expected = header_position.x, actual = position.x},
    {name = "platform header y stays fixed on expand", expected = header_position.y, actual = position.y},
    {name = "expanded row shows its detail area", expected = true, actual = find(item, "shm_ol_row_detail") ~= nil},
    {name = "expanded row belongs to the production mod", expected = "shm-orbital-logistics", actual = item.get_mod()},
    {name = "the section the retired resolver turned off is back on", expected = "true/true",
      actual = tostring(retired_off.valid) .. "/" .. tostring(retired_off.valid and retired_off.active)},
    {name = "the section switched off by hand stays off", expected = "true/false",
      actual = tostring(section_of("UI cargo off by hand") ~= nil) .. "/"
        .. tostring(section_of("UI cargo off by hand") and section_of("UI cargo off by hand").active)},
    {name = "the service sections of the retired schemes are gone from the hub", expected = "0/0",
      actual = tostring(section_of(retired_own_group) ~= nil and 1 or 0) .. "/"
        .. tostring(section_of(retired_mirror_group) ~= nil and 1 or 0)},
    {name = "their groups are gone from the force", expected = "nil/nil",
      actual = tostring(player.force.get_logistic_group(retired_own_group) == nil and "nil" or "present") .. "/"
        .. tostring(player.force.get_logistic_group(retired_mirror_group) == nil and "nil" or "present")},
    {name = "the player's groups stay on the hub", expected = "3",
      actual = tostring((section_of("UI reserve") ~= nil and 1 or 0) + (section_of("UI cargo held") ~= nil and 1 or 0)
        + (section_of("UI cargo off by hand") ~= nil and 1 or 0))},
    {name = "the storages of the retired schemes are forgotten", expected = "false",
      actual = tostring(remote.call("shm-orbital-ui-tests", "debug_legacy_pending"))}
  }, player)
end

function scenario.checks(player, observed)
  local item = row(player)
  local position = header_center()
  local names = {}
  local all_owned = true
  for _, event in ipairs(observed) do
    names[#names + 1] = event.name
    if event.owner ~= "shm-orbital-logistics" then all_owned = false end
  end
  local checks = with_route_checks({
    {name = "production mod loaded", expected = true, actual = script.active_mods["shm-orbital-logistics"] ~= nil},
    {name = "production GUI owner", expected = "shm-orbital-logistics", actual = item.get_mod()},
    {name = "overview still visible", expected = true, actual = player.gui.screen.shm_ol_overview.visible},
    {name = "platform header x stays fixed on collapse", expected = header_position.x, actual = position.x},
    {name = "platform header y stays fixed on collapse", expected = header_position.y, actual = position.y},
    {name = "row collapsed", expected = false, actual = find(item, "shm_ol_row_detail") ~= nil},
    {name = "expand tooltip restored", expected = "shm-orbital-logistics.expand", actual = toggle(player).tooltip[1]},
    {name = "native GUI targets", expected = "shm_ol_overview_button,shm_ol_row_toggle,shm_ol_modal_close,"
      .. "shm_ol_overview_button,shm_ol_overview_button,shm_ol_row_name,shm_ol_route_planet,shm_ol_row_toggle", actual = table.concat(names, ",")},
    {name = "native GUI events belong to production mod", expected = true, actual = all_owned},
    {name = "Q over a route stop puts the planet icon into the hand", expected = PLANET_ICON .. "nauvisx1", actual = hand.first},
    {name = "the icon stays in the hand", expected = PLANET_ICON .. "nauvisx1", actual = hand.first_kept},
    {name = "the icon survives the switch to the remote view", expected = PLANET_ICON .. "nauvisx1", actual = hand.after_hub},
    {name = "Q after the hub button puts the icon into the hand in the remote view", expected = PLANET_ICON .. "nauvisx1", actual = hand.remote},
    {name = "the icon stays in the hand in the remote view", expected = PLANET_ICON .. "nauvisx1", actual = hand.remote_kept},
    {name = "Q after a stop click puts the icon into the hand", expected = PLANET_ICON .. "nauvisx1", actual = hand.after_stop_q},
    {name = "Q off the stops releases the icon", expected = "", actual = hand.released}
  }, player)
  for _, check in ipairs(close_checks) do checks[#checks + 1] = check end
  return checks
end

return scenario
