-- The real mod is loaded separately. Its modules and handlers are not
-- required here. The modal is one window of platform rows: the header keeps
-- the toggle, name, status and the always visible route loop; expanding a
-- row reveals its detail area. The same scene carries the traces of the
-- retired schemes as a save of 1.0.0 keeps them: the migration run by the
-- expand step must return the section the retired controller turned off,
-- remove its service sections and groups and forget the storages, leaving
-- the player's own switched-off section alone.
--
-- The host captures by its own tick while the actions run by simulation
-- ticks. A slow simulation (low FPS, power saving) lags behind by up to 4x,
-- so the capture timers carry that margin and the collapse waits for the
-- before capture at full speed too.
local scenario = {
  name = "orbital",
  capture = {before = 580, after = 3200},
  result_at = 700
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
-- The real hand of the test player (the character controller keeps a
-- script-made item in the simulation): what it holds after each Q.
local hand = {}

local function find(root, name)
  if not (root and root.valid) then return nil end
  if root.name == name then return root end
  for _, child in pairs(root.children) do
    local found = find(child, name)
    if found then return found end
  end
end

--- The section of the hub with this group name, nil when it is gone.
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

--- Содержимое курсора тестового игрока: имя предмета с числом или ''.
local function read_hand(player, key)
  hand[key] = remote.call("shm-orbital-ui-tests", "debug_cursor_read", player.index)
end

--- Остановки маршрута строки по порядку расписания.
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

--- Кнопка «+» назначений: поднимает наведение, но Q по ней ничего не берёт.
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

--- Planets (tagged route_stop) and legs (tagged route_leg) of the route bar.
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
  -- Traces of the retired schemes (versions 0.1–1.0.0) on the same hub: a
  -- player's group the retired resolver turned off, a player's group
  -- switched off by hand, the service section of the resolver and a mirror
  -- of a directed depot, and their storages.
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
  {id = "open", locate_at = 30, click_at = 45, element = function(player)
    return assert(find(player.gui.top, "shm_ol_overview_button"), "Overview button is missing")
  end},
  {id = "expand", locate_at = 75, click_at = 90, element = function(player)
    header_position = header_center()
    route_elements = route_parts(player)
    return toggle(player)
  end, after = function(player)
    -- The migration of a save as on_configuration_changed runs it.
    remote.call("shm-orbital-ui-tests", "debug_migrate")
  end},
  -- The pipette on the real hand, by the steps of the owner's report: Q over
  -- a stop puts the planet icon into the hand; the hub button switches the
  -- player to the remote view; Q must keep working there (and after a stop
  -- click, which is the remote view too). Q off the stops releases the icon.
  {id = "q-first", locate_at = 125, click_at = 135, control = "pipette", element = function(player)
    return assert(stops(player)[1], "First route stop is missing")
  end, after = function(player) read_hand(player, "first") end},
  {id = "hub-name", locate_at = 145, click_at = 150, element = function(player)
    return assert(find(row(player), "shm_ol_row_name"), "Platform name button is missing")
  end, before = function(player) read_hand(player, "first_kept") end,
    after = function(player) read_hand(player, "after_hub") end,
    -- The hub window stays open for a while, then closes: at the stand's
    -- width it covers the right part of the narrowed modal. The player stays
    -- in the remote view — the condition under test.
    hooks = { [205] = function(player) player.opened = nil end }},
  {id = "q-remote", locate_at = 230, click_at = 240, control = "pipette", element = function(player)
    return assert(stops(player)[1], "First route stop is missing")
  end, after = function(player) read_hand(player, "remote") end},
  {id = "stop-click", locate_at = 250, click_at = 260, element = function(player)
    return assert(stops(player)[2], "Second route stop is missing")
  end, before = function(player) read_hand(player, "remote_kept") end,
    after = function(player) read_hand(player, "after_stop") end},
  {id = "q-after-stop", locate_at = 275, click_at = 285, control = "pipette", element = function(player)
    return assert(stops(player)[1], "First route stop is missing")
  end, after = function(player)
    read_hand(player, "after_stop_q")
    -- The hub cycle is over: the stops must survive the collapse and the
    -- refreshes from here on.
    header_position = header_center()
    route_elements = route_parts(player)
  end},
  {id = "q-release", locate_at = 295, click_at = 305, control = "pipette", element = add_button,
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
  return with_route_checks({
    {name = "production mod loaded", expected = true, actual = script.active_mods["shm-orbital-logistics"] ~= nil},
    {name = "production GUI owner", expected = "shm-orbital-logistics", actual = item.get_mod()},
    {name = "overview still visible", expected = true, actual = player.gui.screen.shm_ol_overview.visible},
    {name = "platform header x stays fixed on collapse", expected = header_position.x, actual = position.x},
    {name = "platform header y stays fixed on collapse", expected = header_position.y, actual = position.y},
    {name = "row collapsed", expected = false, actual = find(item, "shm_ol_row_detail") ~= nil},
    {name = "expand tooltip restored", expected = "shm-orbital-logistics.expand", actual = toggle(player).tooltip[1]},
    {name = "native GUI targets", expected = "shm_ol_overview_button,shm_ol_row_toggle,shm_ol_row_name,shm_ol_route_planet,shm_ol_row_toggle", actual = table.concat(names, ",")},
    {name = "native GUI events belong to production mod", expected = true, actual = all_owned},
    {name = "Q over a route stop puts the planet icon into the hand", expected = PLANET_ICON .. "nauvisx1", actual = hand.first},
    {name = "the icon stays in the hand", expected = PLANET_ICON .. "nauvisx1", actual = hand.first_kept},
    {name = "the icon survives the switch to the remote view", expected = PLANET_ICON .. "nauvisx1", actual = hand.after_hub},
    {name = "Q after the hub button puts the icon into the hand in the remote view", expected = PLANET_ICON .. "nauvisx1", actual = hand.remote},
    {name = "the icon stays in the hand in the remote view", expected = PLANET_ICON .. "nauvisx1", actual = hand.remote_kept},
    {name = "Q after a stop click puts the icon into the hand", expected = PLANET_ICON .. "nauvisx1", actual = hand.after_stop_q},
    {name = "Q off the stops releases the icon", expected = "", actual = hand.released}
  }, player)
end

return scenario
