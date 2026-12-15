local options = require("run-options")
local request_minimum = require("__shm-orbital-logistics__/tests/ui/request-minimum")
local OWNER = "shm-orbital-logistics"
local IRON, COPPER = "iron-plate", "copper-plate"
local MIX = { IRON, COPPER, "steel-plate", "stone-brick", "coal", "battery", "plastic-bar" }
local FINISH_AT, RESULT_AT = 12000, 12700
local PROBE_AT = 600
local PROBE_MARK = "⚙ Orbital Logistics probe "
local PROBE_ITEMS = { IRON, COPPER, "steel-plate", "stone-brick", "coal" }
local MARKER = { type = "virtual", name = "signal-0" }
local PROBE_KEPT_FIRST = "A:invalid;B:valid,index=1,copper-plate/10;C:valid,index=2,steel-plate/10"
local PROBE_KEPT_SECOND = "A:invalid;B:invalid;C:valid,index=1,steel-plate/10"
local PROBE_KEPT_THIRD = "A:invalid;B:invalid;C:valid,index=1,steel-plate/10;D:valid,index=2,stone-brick/10;E:valid,index=3,coal/10"
local PROBE_MARKER_SLOT = "virtual:signal-0/0"
local PROBE_KEPT_MARKERS = "virtual:signal-0/0,virtual:signal-0/0,virtual:signal-0/0"
local PROBE_DETACHED = 'group="" manual=true type=manual(0) filters=2 slots=1=iron-plate/10,2=copper-plate/0 active=false members=0 group_filters=2'
local PROBE_DELETED = 'group="" manual=true type=manual(0) filters=2 slots=1=iron-plate/10,2=copper-plate/0 active=false members=gone group_filters=gone'
local PROBE_UNNAMED = 'group="" manual=true type=manual(0) filters=1 slots=1=iron-plate/7 active=true members=-,written=ok'
local PROBE_OTHER_TYPE = 'group="⚙ Orbital Logistics probe P6",type=manual(0),manual=true,written=ok,slot=iron-plate/5,with_trash=1,roboport=0,groups=1/1'
local PROBE_RARE = "signal-white-flag"
local PROBE_COUNTS = { 12345, 0, 1, 65535, 1000000000 }
local PROBE_RARE_COUNTS = { 0, 12345 }
local PROBE_LATE_OFFSETS = { 3000, 6000, 11400 }
local PROBE_SAMPLES = 18
local PROBE_NUMBER = 12345
local PROBE_NUMBERED_SLOT = "virtual:signal-0/12345"
local PROBE_NUMBERED_REQUEST = "iron-plate/200:planet:nauvis"
local PROBE_BRICKS = 50
local PROBE_DUMP_MAX = 10
local PROBE_TRASH_FLAG = "false>false"
local PROBE_REFUSAL = "error:Can't specify non zero request with non trivial item filter condition."
local PROBE_FORMS = { "bare", "quality", "quality+cmp" }
local PROBE_COST_REPEATS, PROBE_COST_STRUCTURAL, PROBE_COST_ROUNDS = 1000, 90, 5
local PROBE_SHARE_GROUP = 'group="⚙ Orbital Logistics probe P11"'
local PROBE_SHARE_PLAIN = 'group=""'
local PROBE_SHARE_SLOTS = "manual=true filters=2 slots=1=iron-plate/10,2=copper-plate/0"
local PROBE_SHARE_OWN_SLOTS = "manual=true filters=3 slots=1=iron-plate/10,2=copper-plate/0,3=stone-brick/5"
local PROBE_SHARE_GROUP_SLOTS = "manual=true filters=3 slots=1=iron-plate/10,2=copper-plate/0,3=steel-plate/5"
local PROBE_SHARE_JOINED = table.concat({
  PROBE_SHARE_GROUP .. " " .. PROBE_SHARE_SLOTS .. " active=false multiplier=3 members=3",
  PROBE_SHARE_GROUP .. " " .. PROBE_SHARE_SLOTS .. " active=true multiplier=2 members=3",
  PROBE_SHARE_GROUP .. " " .. PROBE_SHARE_SLOTS .. " active=false multiplier=1 members=3",
  "group_filters=2",
}, "|")
local PROBE_SHARE_DETACHED = table.concat({
  PROBE_SHARE_PLAIN .. " " .. PROBE_SHARE_SLOTS .. " active=false multiplier=3 members=2",
  PROBE_SHARE_GROUP .. " " .. PROBE_SHARE_SLOTS .. " active=true multiplier=2 members=2",
  PROBE_SHARE_GROUP .. " " .. PROBE_SHARE_SLOTS .. " active=false multiplier=1 members=2",
  "group_filters=2",
}, "|")
local PROBE_SHARE_EDITED = table.concat({
  PROBE_SHARE_PLAIN .. " " .. PROBE_SHARE_OWN_SLOTS .. " active=false multiplier=3 members=2",
  PROBE_SHARE_GROUP .. " " .. PROBE_SHARE_GROUP_SLOTS .. " active=true multiplier=2 members=2",
  PROBE_SHARE_GROUP .. " " .. PROBE_SHARE_GROUP_SLOTS .. " active=false multiplier=1 members=2",
  "group_filters=3",
}, "|")
local PROBE_SHARE_DELETED = table.concat({
  PROBE_SHARE_PLAIN .. " " .. PROBE_SHARE_OWN_SLOTS .. " active=false multiplier=3 members=gone",
  PROBE_SHARE_PLAIN .. " " .. PROBE_SHARE_GROUP_SLOTS .. " active=true multiplier=2 members=gone",
  PROBE_SHARE_PLAIN .. " " .. PROBE_SHARE_GROUP_SLOTS .. " active=false multiplier=1 members=gone",
  "group_filters=gone",
}, "|")
local ADAPTER, SERVICE, SERVICE_ALIAS = "shm-orbital-ui-tests", "⚙ Orbital Logistics — v2 ", "⚙ Orbital Logistics — v2 p# "
local FREIGHT = { id = 1, name = "Freight", kind = "transport", source = "planet", from = { "fulgora" }, to = { "nauvis" },
  sink = "platforms", items = { { IRON, 200 } } }
local RENAMED = "Player renamed"
local HUB_FULL = 100
local MARKER_TAG, MARKER_SPAN = 2 ^ 29, 2 ^ 13
local MARKER_SIGNALS = {
  reserve = {hold = "signal-battery-full", req = "signal-battery-low"},
  transport = {hold = "signal-lock", req = "signal-unlock"},
  depot = {hold = "signal-hourglass", req = "signal-input"},
}
local LEGACY_SUMMARY = "deleted=hold,req_fulgora joined=1/0 copied=2 renamed=3/1 full=100/<> registry only=hold,req_fulgora"
local LOST_GROUPS = {
  { "Shared stock", { { IRON, 100, 4 }, { COPPER, 50, 1 }, { "steel-plate", 20, 7, "rare" } } },
  { "Window stock", { { "battery", 7, 2 } } },
  { "Edited stock", { { "stone-brick", 4, 1 } } },
  { "Renamed stock", { { "plastic-bar", 9, 3 } } },
  { "Migrated stock", { { "steel-plate", 30, 5 } } },
  { "Legacy stock", { { "wood", 8, 6 } } },
  { "Quiet legacy", { { "uranium-ore", 3, 2 } } },
}
local LOST_FOLLOW = "Renamed elsewhere"
local LOST_AT = 7600
local LOST_SHARED = "copper-plate|normal@1/50,iron-plate|normal@4/100,steel-plate|rare@7/20"
local PROBE_SHIFT_FILLED = "filled=1=iron-plate/10,2=copper-plate/10,3=steel-plate/10 count=3 array=3"
local PROBE_SHIFT_CLEARED = "cleared=2=copper-plate/10,3=steel-plate/10 count=3 array=3"
local PROBE_SHIFT_REPLACED = "replaced=1=iron-plate/7,2=copper-plate/10,3=steel-plate/10 count=3 array=3"
local PROBE_SHIFT_BEYOND = "beyond=1=iron-plate/7,2=copper-plate/10,3=steel-plate/10,5=stone-brick/3 count=5 array=5"
local PROBE_HUB_LIMIT = "100/ok"
local PROBE_SLOT_EVENTS = "sync=3 total=3 write,i=1,v=true,now=iron-plate/10,p=nil|write,i=2,v=true,now=copper-plate/0,p=nil"
  .. "|write,i=1,v=true,now=-,p=nil"
local cases, by_silo, by_force = {}, {}, {}
local checks = {}
local age, player, failed, frozen = 0, nil, false, false
local slot_events, slot_phase, slot_watch = {}, "idle", false
local reorder_watch

local function emit(event)
  event.protocol, event.run_id, event.tick = 1, options.run_id, game.tick
  log("SHM_UI_TEST " .. helpers.table_to_json(event))
end

local function check(name, expected, actual)
  checks[#checks + 1] = {name = name, expected = expected, actual = actual}
end

local function safely(callback)
  local ok, message = pcall(callback)
  if not ok then
    failed = true
    emit{type = "error", source = "assignment-world", message = tostring(message)}
  end
end

local function pass()
  remote.call(OWNER, "pass")
end

local function inventory(entity)
  return assert(entity.get_inventory(entity.type == "cargo-landing-pad"
    and defines.inventory.cargo_landing_pad_main or defines.inventory.hub_main))
end

local function count(entity, item, quality)
  return inventory(entity).get_item_count{name = item or IRON, quality = quality or "normal"}
end

local function incoming(entity)
  local point = entity.get_logistic_point(entity.type == "cargo-landing-pad"
    and defines.logistic_member_index.cargo_landing_pad_requester
    or defines.logistic_member_index.space_platform_hub_requester)
  local total = 0
  for _, entry in pairs(point and point.targeted_items_deliver or {}) do
    if entry.name == IRON and entry.quality == "normal" then total = total + entry.count end
  end
  return total
end

local function contents_count(contents, item, quality)
  local total = 0
  for _, entry in pairs(contents) do
    if entry.name == item and entry.quality == (quality or "normal") then total = total + entry.count end
  end
  return total
end

local function set(list)
  local result = {}
  for _, name in ipairs(list or {}) do result[name] = true end
  return result
end

local function new_case(name)
  local force = game.create_force("assignment-" .. (#cases + 1))
  force.research_all_technologies()
  local case = {
    name = name, force = force, entities = {}, roles = {}, filters = {}, at = {},
    pods = {}, routes = {}, launches = 0, launched = 0, introduced = 0,
    errors = {}, drained = 0,
  }
  cases[#cases + 1] = case
  by_force[force.index] = case
  return case
end

local function hub(case, role, flag, planet)
  local platform = assert(case.force.create_space_platform{
    name = case.name .. " " .. role, planet = planet or "nauvis", starter_pack = "space-platform-starter-pack"
  })
  platform.apply_starter_pack()
  local value = assert(platform.hub)
  value.destructible = false
  value.request_missing_construction_materials = false
  value.providing_to_other_platforms = flag or false
  value.get_inventory(defines.inventory.hub_main).clear()
  local sections = value.get_logistic_sections()
  for index = sections.sections_count, 1, -1 do
    if sections.get_section(index).is_manual then sections.remove_section(index) end
  end
  case.entities[role] = value
  case.roles[value.unit_number] = role
  return value
end

local function seed(case, entity, item, amount)
  if amount == 0 then return end
  assert(inventory(entity).insert{name = item, quality = "normal", count = amount} == amount,
    case.name .. ": fixture stock did not fit")
  if item == IRON then case.introduced = case.introduced + amount end
end

local function assign(case, entity, spec)
  local key = spec.key or case.roles[entity.unit_number]
  player.force = case.force
  local id = remote.call("shm-orbital-ui-tests", "debug_assignment_add", player.index, entity.surface.platform.index)
  local items = {}
  for index, entry in ipairs(spec.items) do items[index] = {name = entry[1], min = entry[2], quality = entry[3]} end
  remote.call("shm-orbital-ui-tests", "debug_assignment", player.index, entity.surface.platform.index, {
    id = id, name = spec.name or key, kind = spec.kind, from = set(spec.from), to = set(spec.to),
    source = spec.source, sink = spec.sink, supply = spec.supply, proxy = spec.proxy == true,
    blocks = { {active = true, items = items} },
  })
  case.filters[key] = id
  return id
end

local function patch(case, entity, key, changes)
  player.force = case.force
  local id = assert(case.filters[key or case.roles[entity.unit_number]], "No assignment " .. tostring(key))
  local payload = {id = id}
  for name, value in pairs(changes) do
    if name == "from" or name == "to" then
      payload[name] = set(value)
    elseif name ~= "items" then
      payload[name] = value
    end
  end
  if changes.items then
    local items = {}
    for index, entry in ipairs(changes.items) do items[index] = {name = entry[1], min = entry[2]} end
    payload.blocks = { {active = true, items = items} }
  end
  remote.call("shm-orbital-ui-tests", "debug_assignment", player.index, entity.surface.platform.index, payload)
end

local function cell(case, silos)
  local planet = assert(game.planets.nauvis)
  local surface = planet.surface or planet.create_surface()
  local origin = {x = 512 + #cases * 160, y = 512}
  surface.request_to_generate_chunks(origin, 2)
  surface.force_generate_chunk_requests()
  local tiles = {}
  for x = origin.x - 12, origin.x + 24 do
    for y = origin.y - 10, origin.y + 24 do tiles[#tiles + 1] = {name = "foundation", position = {x, y}} end
  end
  for _, entity in pairs(surface.find_entities_filtered{
    area = {{origin.x - 12, origin.y - 10}, {origin.x + 25, origin.y + 25}}
  }) do
    assert(entity.force.name == "neutral" or entity.force.name == "enemy", "Fixture overlaps a non-fixture entity")
    entity.destroy()
  end
  surface.set_tiles(tiles)
  local function create(name, x, y)
    local entity = assert(surface.create_entity{name = name, position = {origin.x + x, origin.y + y}, force = case.force})
    entity.destructible = false
    return entity
  end
  local pad = create("cargo-landing-pad", 16, 0)
  case.entities.planet, case.pad = pad, pad
  case.roles[pad.unit_number] = "planet"
  if not silos then return end
  local power = create("electric-energy-interface", 12, 20)
  power.electric_interface_mode = defines.electric_interface_mode.primary_output
  power.power_usage = 0
  create("substation", -8, 0)
  create("substation", 8, 0)
  create("substation", 8, 14)
  local roboport = create("roboport", 7, 4)
  roboport.get_inventory(defines.inventory.roboport_robot).insert{name = "logistic-robot", count = 50}
  local provider = create("infinity-chest", 5.5, 0.5)
  provider.override_logistic_mode = defines.logistic_mode.passive_provider
  provider.set_infinity_container_filter(1, {name = IRON, count = 5000, mode = "at-least"})
  local made = {}
  for index = 1, silos do
    local silo = create("rocket-silo", 0.5, 0.5 + (index - 1) * 14)
    silo.use_transitional_requests = true
    silo.rocket_parts = silo.prototype.rocket_parts_required
    by_silo[silo.unit_number] = case
    made[index] = silo
  end
  return made, provider, roboport
end

local function demand(case, amount, drain)
  local section = assert(case.pad.get_logistic_sections().add_section("planet request"))
  section.set_slot(1, {value = {type = "item", name = IRON, quality = "normal", comparator = "="}, min = amount})
  case.drain = drain == true
end

local function name_of(value)
  return type(value) == "string" and value or value and value.name or nil
end

local function read_mark(section)
  local slot = section.get_slot(1)
  local value = slot and slot.value
  if not value or value.type ~= "virtual" or slot.min < MARKER_TAG or slot.min >= 2 * MARKER_TAG then return nil end
  local rest = slot.min - MARKER_TAG
  local platform_index, id = math.floor(rest / MARKER_SPAN), rest % MARKER_SPAN
  for kind, roles in pairs(MARKER_SIGNALS) do
    for base, signal in pairs(roles) do
      if value.name == signal and platform_index >= 1 and id >= 1 then
        local item = section.get_slot(2)
        return {id = id, kind = kind, base = base, platform_index = platform_index,
          place = base ~= "req" and false or name_of(item and item.import_from)}
      end
    end
  end
  return nil
end

local function own_marks(entity)
  local marks, sections = {}, entity.get_logistic_sections()
  local index = entity.surface.platform.index
  for position = 1, sections.sections_count do
    local section = sections.get_section(position)
    local mark = section.is_manual and read_mark(section) or nil
    if mark and mark.platform_index == index then
      marks[#marks + 1] = {section = section, id = mark.id, kind = mark.kind,
        role = mark.base == "hold" and "hold" or "req_" .. tostring(mark.place)}
    end
  end
  table.sort(marks, function(a, b) return a.section.index < b.section.index end)
  return marks
end

local function section_state(entity)
  local parts = {}
  for _, own in ipairs(own_marks(entity)) do
    parts[#parts + 1] = own.role .. "=" .. tostring(own.section.active)
  end
  table.sort(parts)
  return table.concat(parts, ",")
end

local function item_slots(section, parts)
  for slot_index, slot in pairs(section.filters) do
    if slot_index > 1 and slot.value then
      parts[#parts + 1] = table.concat({slot.value.name, tostring(slot.min), slot.import_from and slot.import_from.name or "-"}, ":")
    end
  end
end

local function slots_of(marks)
  local parts = {}
  for _, own in ipairs(marks) do item_slots(own.section, parts) end
  table.sort(parts)
  return table.concat(parts, ",")
end

local function section_slots(entity)
  return slots_of(own_marks(entity))
end

local function assignment_slots(entity, id)
  local marks = {}
  for _, own in ipairs(own_marks(entity)) do
    if own.id == id then marks[#marks + 1] = own end
  end
  return slots_of(marks)
end

local function probe(label, fields)
  log("ASSIGNMENT_PROBE " .. label .. " " .. table.concat(fields, " "))
end

local function outcome(callback)
  local ok, value = pcall(callback)
  if ok then return true, value end
  return false, tostring(value)
end

local function outcome_text(ok, detail)
  return ok and "ok" or "error:" .. tostring(detail)
end

local function quoted(text)
  return '"' .. tostring(text) .. '"'
end

local function slot_text(slot)
  local value = slot and slot.value
  if not value then return "-" end
  local kind = (value.type == nil or value.type == "item") and "" or value.type .. ":"
  return kind .. value.name .. "/" .. tostring(slot.min)
end

local function item_value(name)
  return { type = "item", name = name, quality = "normal", comparator = "=" }
end

local function reference_text(reference)
  local ok, text = outcome(function()
    if not reference.valid then return "invalid" end
    return "valid,index=" .. reference.index .. "," .. slot_text(reference.get_slot(1))
  end)
  return ok and text or "error"
end

local function references_text(made)
  local parts = {}
  for index, reference in ipairs(made) do
    parts[#parts + 1] = string.char(64 + index) .. ":" .. reference_text(reference)
  end
  return table.concat(parts, ";")
end

local function remaining(sections)
  local parts = {}
  for index = 1, sections.sections_count do
    parts[#parts + 1] = slot_text(sections.get_section(index).get_slot(1))
  end
  return "[" .. table.concat(parts, ",") .. "]"
end

local function filters_text(section)
  local parts = {}
  for index = 1, section.filters_count do
    local slot = section.get_slot(index)
    if slot and slot.value then parts[#parts + 1] = index .. "=" .. slot_text(slot) end
  end
  return table.concat(parts, ",")
end

local function members_text(force, name, kind)
  local ok, group = outcome(function() return force.get_logistic_group(name, kind) end)
  if not ok then return "error" end
  return group and #group.members or "gone"
end

local function section_type(section)
  local value = section.type
  for name, number in pairs(defines.logistic_section_type) do
    if number == value then return name .. "(" .. value .. ")" end
  end
  return tostring(value)
end

local function section_text(section, force, name, kind)
  local ok, text = outcome(function()
    return table.concat({
      "group=" .. quoted(section.group), "manual=" .. tostring(section.is_manual),
      "type=" .. section_type(section), "filters=" .. section.filters_count, "slots=" .. filters_text(section),
      "active=" .. tostring(section.active), "members=" .. (force and tostring(members_text(force, name, kind)) or "-"),
    }, " ")
  end)
  return ok and text or "error"
end

local function group_filters_text(force, name)
  local ok, group = outcome(function() return force.get_logistic_group(name) end)
  if not ok then return "error" end
  return group and #group.filters or "gone"
end

local function targets(entity)
  local point = entity.get_logistic_point(defines.logistic_member_index.space_platform_hub_requester)
  local parts = {}
  for _, entry in pairs(point.targeted_items_deliver) do
    parts[#parts + 1] = entry.name .. "=" .. entry.count
  end
  table.sort(parts)
  return #parts, "[" .. table.concat(parts, ",") .. "]"
end

local function reference_probe(sections, names, label, force)
  local made, groups_before = {}, #force.get_logistic_groups()
  local function add(index)
    local section
    if names then
      section = assert(sections.add_section(names[index]), "Named section was not added")
    else
      section = assert(sections.add_section(), "Unnamed section was not added")
    end
    section.set_slot(1, { value = item_value(PROBE_ITEMS[index]), min = 10 })
    made[index] = section
  end
  for index = 1, 3 do add(index) end
  local steps = { "start=" .. references_text(made) .. ",left=" .. remaining(sections) }
  local states = {}
  for step, victim in ipairs({ options.negative and 3 or 1, 2 }) do
    local removed
    for index = sections.sections_count, 1, -1 do
      local slot = sections.get_section(index).get_slot(1)
      if slot and slot.value and slot.value.name == PROBE_ITEMS[victim] then removed = sections.remove_section(index) end
    end
    states[step] = references_text(made)
    steps[#steps + 1] = "removed=" .. string.char(64 + victim) .. "/" .. tostring(removed) .. "," .. states[step]
      .. ",left=" .. remaining(sections)
  end
  local groups_removed = #force.get_logistic_groups()
  for index = 4, #PROBE_ITEMS do add(index) end
  states[3] = references_text(made)
  steps[#steps + 1] = "added=DE," .. states[3] .. ",left=" .. remaining(sections)
  steps[#steps + 1] = "force_groups=" .. groups_before .. ">" .. groups_removed .. ">" .. #force.get_logistic_groups()
  probe(label, steps)
  return states[1], states[2], states[3], groups_removed - groups_before
end

local function observe_departure(event)
  if frozen then return end
  local pod = event.cargo_pod
  local case = by_force[pod.force.index]
  if not case then return end
  case.pods[pod.unit_number] = pod
  local origin, destination = pod.cargo_pod_origin, pod.cargo_pod_destination.station
  local cargo = pod.get_inventory(defines.inventory.cargo_unit).get_contents()
  case.routes[#case.routes + 1] = {
    source = origin and origin.valid and case.roles[origin.unit_number] or "rocket",
    destination = destination and destination.valid and case.roles[destination.unit_number] or "other",
    tick = age, iron = contents_count(cargo, IRON), copper = contents_count(cargo, COPPER),
    rare_iron = case.track_rare and contents_count(cargo, IRON, "rare") or nil,
    rare_copper = case.track_rare_copper and contents_count(cargo, COPPER, "rare") or nil,
  }
end

local function observe_rocket(event)
  if frozen then return end
  local case = by_silo[event.rocket_silo.unit_number]
  if not case then return end
  case.launches = case.launches + 1
  local pod = assert(event.rocket.attached_cargo_pod, "Automatic rocket has no physical cargo pod")
  case.pods[pod.unit_number] = pod
  case.launched = case.launched + contents_count(pod.get_inventory(defines.inventory.cargo_unit).get_contents(), IRON)
  if case.on_launch then case.on_launch() end
end

local function pods_to(case, role)
  local number, amount = 0, 0
  for _, route in ipairs(case.routes) do
    if route.destination == role then
      number = number + 1
      amount = amount + route.iron
    end
  end
  return number, amount
end

local function route_amount(case, from, to)
  local total = 0
  for _, route in ipairs(case.routes) do
    if route.source == from and route.destination == to then total = total + route.iron end
  end
  return total
end

local function discover_pods(case)
  for _, entity in pairs(case.entities) do
    if entity.valid and entity.type == "space-platform-hub" then
      for _, pod in pairs(entity.surface.find_entities_filtered{type = "cargo-pod"}) do
        if pod.valid and not case.pods[pod.unit_number] then case.pods[pod.unit_number] = pod end
      end
    end
  end
end

local function sample(case)
  discover_pods(case)
  local physical = case.drained
  local rare = 0
  for _, entity in pairs(case.entities) do
    physical = physical + count(entity)
    if case.track_rare then rare = rare + count(entity, IRON, "rare") end
  end
  for _, pod in pairs(case.pods) do
    if pod.valid then
      local cargo = pod.get_inventory(defines.inventory.cargo_unit)
      physical = physical + cargo.get_item_count{name = IRON, quality = "normal"}
      if case.track_rare then rare = rare + cargo.get_item_count{name = IRON, quality = "rare"} end
    end
  end
  if physical ~= case.introduced + case.launched and not case.errors.ledger then
    case.errors.ledger = "tick " .. age .. ": physical=" .. physical .. ", introduced+launched=" .. (case.introduced + case.launched)
  end
  if case.track_rare and rare ~= case.track_rare and not case.errors.rare then
    case.errors.rare = "tick " .. age .. ": physical rare iron=" .. rare .. ", introduced=" .. case.track_rare
  end
end

local function drain(case)
  if not case.drain then return end
  local pad = inventory(case.pad)
  local on_pad = pad.get_item_count(IRON)
  if on_pad > 0 then
    case.drained = case.drained + pad.remove{name = IRON, count = on_pad}
  end
end

local function marker_filter(name, minimum, quality, comparator)
  local value = { type = "virtual", name = name }
  if quality then value.quality = "normal" end
  if comparator then value.comparator = "=" end
  return { value = value, min = minimum }
end

local function result_text(ok, value)
  if not ok then return "error:" .. tostring(value) end
  return value == nil and "ok" or "existing=" .. tostring(value)
end

local function slot_detail(slot)
  local value = slot and slot.value
  if not value then return "-" end
  local import = slot.import_from
  return table.concat({
    slot_text(slot), "q=" .. tostring(value.quality), "cmp=" .. tostring(value.comparator), "max=" .. tostring(slot.max),
    "from=" .. tostring(slot.request_from), "import=" .. (import and import.name or "nil"),
  }, ",")
end

local function request_text(slot)
  local value = slot and slot.value
  if not value then return "-" end
  return slot_text(slot) .. ":" .. (slot.request_from or "planet") .. ":" .. (slot.import_from and slot.import_from.name or "-")
end

local function trash_count(entity)
  local ok, value = outcome(function()
    local trash = entity.get_inventory(defines.inventory.hub_trash)
    return trash and trash.get_item_count() or -1
  end)
  return ok and value or -2
end

local function points_text(entity)
  local parts = {}
  for _, point in ipairs(entity.get_logistic_point() or {}) do
    local total, virtual, mode = 0, 0, tostring(point.mode)
    for name, number in pairs(defines.logistic_mode) do
      if number == point.mode then mode = name end
    end
    for _, filter in pairs(point.filters or {}) do
      total = total + 1
      if filter.type == "virtual" then virtual = virtual + 1 end
    end
    parts[#parts + 1] = table.concat({
      "member=" .. tostring(point.logistic_member_index), "mode=" .. mode, "sections=" .. point.sections_count,
      "trash=" .. tostring(point.trash_not_requested), "compiled=" .. total .. "/" .. virtual,
    }, " ")
  end
  return table.concat(parts, "; ")
end

local function compiled_text(point)
  local parts = {}
  for _, filter in pairs(point.filters or {}) do
    parts[#parts + 1] = tostring(filter.type) .. ":" .. tostring(filter.name) .. "=" .. tostring(filter.count)
  end
  table.sort(parts)
  return "[" .. table.concat(parts, "|") .. "]"
end

local function count_state(entry)
  local parts = {}
  for _, reference in ipairs(entry.pair) do
    parts[#parts + 1] = slot_text(reference.get_slot(1)) .. "/" .. tostring(reference.active)
  end
  local due, seen = targets(entry.entity)
  local items = inventory(entry.entity).get_item_count()
  local trash = trash_count(entry.entity)
  entry.due = math.max(entry.due or 0, due)
  entry.items = math.max(entry.items or 0, items)
  entry.trash = math.max(entry.trash or 0, trash)
  parts[#parts + 1] = "t=" .. due .. seen
  parts[#parts + 1] = "i=" .. items
  parts[#parts + 1] = "x=" .. trash
  return table.concat(parts, " ")
end

local function watch_entry(entry, state, offset)
  local states = entry.states
  local last = states[#states]
  if last and last.state == state then
    last.offsets[#last.offsets + 1] = offset
  else
    states[#states + 1] = { state = state, offsets = { offset } }
  end
end

local function states_text(entry)
  local parts = {}
  for index, each in ipairs(entry.states) do
    local offsets = {}
    for number, offset in ipairs(each.offsets) do offsets[number] = "+" .. offset end
    local span = #each.offsets == PROBE_SAMPLES and "all" .. PROBE_SAMPLES or table.concat(offsets, ",")
    parts[index] = each.state .. "@" .. span
  end
  return table.concat(parts, " > ")
end

local function count_probe(title, label, signal, counts, with_trash)
  local case = new_case(title)
  case.entries = {}
  for _, minimum in ipairs(counts) do
    local entry = { minimum = minimum, pair = {}, states = {}, written = {} }
    entry.entity = hub(case, "count " .. minimum)
    case.entries[#case.entries + 1] = entry
  end
  if with_trash then
    case.dump = { minimum = PROBE_NUMBER, pair = {}, states = {}, written = {}, entity = hub(case, "trash") }
  end
  case.at[PROBE_AT] = function(c)
    local fields = {}
    for index, entry in ipairs(c.entries) do
      local sections = entry.entity.get_logistic_sections()
      for form = 1, #PROBE_FORMS do
        local reference = assert(sections.add_section())
        entry.pair[form] = reference
        local ok, value = outcome(function() return reference.set_slot(1, marker_filter(signal, entry.minimum, form > 1, form == 3)) end)
        entry.written[form] = result_text(ok, value)
      end
      fields[index] = entry.minimum
      for form, form_name in ipairs(PROBE_FORMS) do
        fields[index] = fields[index] .. " " .. form_name .. ":" .. entry.written[form] .. "," .. slot_detail(entry.pair[form].get_slot(1))
      end
    end
    if c.dump then
      local dump = c.dump
      local point = dump.entity.get_logistic_point(defines.logistic_member_index.space_platform_hub_requester)
      local sections = dump.entity.get_logistic_sections()
      dump.pair[1], dump.pair[2] = assert(sections.add_section()), assert(sections.add_section())
      local numbered, number = outcome(function() return dump.pair[1].set_slot(1, marker_filter(signal, dump.minimum, true)) end)
      dump.written[1] = result_text(numbered, number)
      local capped, cap = outcome(function()
        return dump.pair[2].set_slot(1, { value = { type = "virtual", name = signal, quality = "normal" }, min = 0, max = PROBE_DUMP_MAX })
      end)
      dump.written[2] = result_text(capped, cap)
      local flagged, flag = outcome(function()
        point.trash_not_requested = true
        return point.trash_not_requested
      end)
      c.trash_flag = (flagged and tostring(flag) or "error:" .. tostring(flag)) .. ">" .. tostring(point.trash_not_requested)
      dump.bricks = inventory(dump.entity).insert{ name = "stone-brick", quality = "normal", count = PROBE_BRICKS }
      fields[#fields + 1] = table.concat({
        "trash:" .. dump.written[1] .. "," .. slot_detail(dump.pair[1].get_slot(1)),
        "capped:" .. dump.written[2] .. "," .. slot_detail(dump.pair[2].get_slot(1)),
        "flag=" .. c.trash_flag, "bricks=" .. dump.bricks, "points=" .. points_text(dump.entity),
        "hub_members=" .. tostring(defines.logistic_member_index.space_platform_hub_requester)
          .. "/" .. tostring(defines.logistic_member_index.space_platform_hub_provider),
        "compiled=" .. compiled_text(point),
      }, " ")
      if options.negative then
        dump.pair[1].clear_slot(1)
        dump.pair[2].clear_slot(1)
        inventory(dump.entity).remove{ name = "stone-brick", count = dump.bricks }
      end
    end
    if options.negative then
      for _, entry in ipairs(c.entries) do
        for _, reference in ipairs(entry.pair) do reference.clear_slot(1) end
      end
    end
    probe(label .. " written", fields)
  end
  local function watch(c, offset)
    for _, entry in ipairs(c.entries) do watch_entry(entry, count_state(entry), offset) end
    if c.dump then watch_entry(c.dump, count_state(c.dump), offset) end
  end
  for offset = 100, 1500, 100 do
    case.at[PROBE_AT + offset] = function(c) watch(c, offset) end
  end
  for _, offset in ipairs(PROBE_LATE_OFFSETS) do
    case.at[PROBE_AT + offset] = function(c) watch(c, offset) end
  end
  case.verify = function(c)
    local fields, due, items, trash = {}, 0, 0, 0
    for index, entry in ipairs(c.entries) do
      fields[index] = entry.minimum .. "=" .. states_text(entry)
      due, items, trash = math.max(due, entry.due or 0), math.max(items, entry.items or 0), math.max(trash, entry.trash or 0)
      local what = c.name .. ": count " .. entry.minimum
      local numbered = entry.minimum ~= 0
      check(what .. (numbered and " is refused by the bare marker slot" or " is accepted by the bare marker slot"),
        numbered and PROBE_REFUSAL or "ok", entry.written[1])
      check(what .. (numbered and " stays out of the bare marker slot that refused it" or " is kept by the bare marker slot to the end of the run"),
        numbered and "-" or "virtual:" .. signal .. "/" .. entry.minimum, slot_text(entry.pair[1].get_slot(1)))
      for form = 2, #PROBE_FORMS do
        check(what .. " is accepted by the marker slot " .. PROBE_FORMS[form], "ok", entry.written[form])
        check(what .. " is kept by the marker slot " .. PROBE_FORMS[form] .. " to the end of the run",
          "virtual:" .. signal .. "/" .. entry.minimum, slot_text(entry.pair[form].get_slot(1)))
      end
      check(what .. " leaves all sections active", "true/true/true",
        table.concat({ tostring(entry.pair[1].active), tostring(entry.pair[2].active), tostring(entry.pair[3].active) }, "/"))
    end
    if c.dump then
      local dump = c.dump
      fields[#fields + 1] = "trash=" .. states_text(dump)
      check(c.name .. ": the hub ignores a written request to trash unrequested items", PROBE_TRASH_FLAG, c.trash_flag)
      check(c.name .. ": unrequested items stay in the hub beside the marker", dump.bricks, inventory(dump.entity).get_item_count("stone-brick"))
      check(c.name .. ": the marker of the hub holding unrequested items is kept", "virtual:" .. signal .. "/" .. dump.minimum,
        slot_text(dump.pair[1].get_slot(1)))
      check(c.name .. ": the hub trash inventory receives nothing beside the marker", 0, dump.trash or 0)
      check(c.name .. ": a maximum on the marker slot reads back", true, dump.pair[2].get_slot(1).max == PROBE_DUMP_MAX)
      check(c.name .. ": the requester point compiles no logistic filter from the marker slots", "[]",
        compiled_text(dump.entity.get_logistic_point(defines.logistic_member_index.space_platform_hub_requester)))
    end
    probe(label .. " samples", fields)
    check(c.name .. ": the hubs with numbered markers are targeted with nothing", 0, due)
    check(c.name .. ": the hubs with numbered markers keep empty hub inventories", 0, items)
    check(c.name .. ": the hub trash inventory receives nothing from the marker", 0, trash)
  end
end

local function request_probe()
  local case = new_case("probe P10 planet request beside marker")
  local subject = hub(case, "subject")
  cell(case, 1)
  case.samples = {}
  case.at[PROBE_AT] = function(c)
    local section = assert(subject.get_logistic_sections().add_section())
    c.section = section
    local numbered, number = outcome(function() return section.set_slot(1, marker_filter("signal-0", PROBE_NUMBER, true)) end)
    c.marker = result_text(numbered, number) .. "," .. slot_detail(section.get_slot(1))
    local ordered, refusal = outcome(function()
      return section.set_slot(2, { value = item_value(IRON), min = 200, request_from = "planet", import_from = "nauvis" })
    end)
    c.order = result_text(ordered, refusal) .. "," .. slot_detail(section.get_slot(2))
    if options.negative then section.clear_slot(1) end
    probe("P10 written", { "marker=" .. c.marker, "request=" .. c.order })
  end
  local function watch(c, offset)
    local due, seen = targets(subject)
    c.samples[#c.samples + 1] = "+" .. offset .. ":" .. c.launches .. "/" .. count(subject) .. "/" .. due .. seen
  end
  for offset = 100, 1500, 100 do
    case.at[PROBE_AT + offset] = function(c) watch(c, offset) end
  end
  for _, offset in ipairs(PROBE_LATE_OFFSETS) do
    case.at[PROBE_AT + offset] = function(c) watch(c, offset) end
  end
  case.at[FINISH_AT - 30] = function(c)
    if options.negative then c.launched = c.launched - inventory(subject).remove{ name = IRON, count = count(subject) } end
  end
  case.verify = function(c)
    probe("P10 samples", { table.concat(c.samples, " "), "kept=" .. slot_detail(c.section.get_slot(1)) .. "," .. request_text(c.section.get_slot(2)),
      "launches=" .. c.launches, "active=" .. tostring(c.section.active) })
    check(c.name .. ": the rocket brought the requested item to the section that starts with the marker", true,
      c.launches >= 1 and count(subject) >= 200)
    check(c.name .. ": the marker stays in slot 1 with its number", PROBE_NUMBERED_SLOT, slot_text(c.section.get_slot(1)))
    check(c.name .. ": the request stays in slot 2 with its source and planet", PROBE_NUMBERED_REQUEST, request_text(c.section.get_slot(2)))
    check(c.name .. ": the section stays active", true, c.section.active)
    check(c.name .. ": the pad never received", 0, count(c.pad))
  end
end

local function member_text(section, force, name)
  local ok, text = outcome(function()
    return table.concat({
      "group=" .. quoted(section.group), "manual=" .. tostring(section.is_manual), "filters=" .. section.filters_count,
      "slots=" .. filters_text(section), "active=" .. tostring(section.active), "multiplier=" .. string.format("%.14g", section.multiplier),
      "members=" .. tostring(members_text(force, name)),
    }, " ")
  end)
  return ok and text or "error"
end

local function share_probe()
  local case = new_case("probe P11 detached member")
  local first, second = hub(case, "first"), hub(case, "second")
  cell(case, nil)
  case.at[PROBE_AT] = function(c)
    local name = PROBE_MARK .. "P11"
    local own = assert(first.get_logistic_sections().add_section(name))
    own.set_slot(1, { value = item_value(IRON), min = 10 })
    own.set_slot(2, { value = item_value(COPPER), min = 0 })
    local other = assert(second.get_logistic_sections().add_section(name))
    local pad = assert(c.pad.get_logistic_sections().add_section(name))
    own.multiplier, other.multiplier, pad.multiplier = 3, 2, 1
    own.active, other.active, pad.active = false, true, false
    local function state()
      return member_text(own, c.force, name) .. "|" .. member_text(other, c.force, name) .. "|" .. member_text(pad, c.force, name)
        .. "|group_filters=" .. group_filters_text(c.force, name)
    end
    c.joined = state()
    local ok, message = outcome(function() own.group = "" end)
    if options.negative then own.clear_slot(1) end
    c.detached = state()
    own.set_slot(3, { value = item_value("stone-brick"), min = 5 })
    other.set_slot(3, { value = item_value("steel-plate"), min = 5 })
    c.edited = state()
    if options.negative then other.clear_slot(2) end
    c.force.delete_logistic_group(name)
    c.deleted = state()
    probe("P11", { "written=" .. outcome_text(ok, message), "joined=" .. c.joined, "detached=" .. c.detached, "edited=" .. c.edited,
      "deleted=" .. c.deleted })
  end
  case.verify = function(c)
    check(c.name .. ": three sections of two hubs and a landing pad share the group with their own multiplier and active state",
      PROBE_SHARE_JOINED, c.joined)
    check(c.name .. ": the detached hub section is unnamed and keeps the group filters, its active state and its multiplier",
      PROBE_SHARE_DETACHED, c.detached)
    check(c.name .. ": after the detachment the filters of the detached section and of the group go separate ways",
      PROBE_SHARE_EDITED, c.edited)
    check(c.name .. ": deleting the group leaves the two remaining sections unnamed with their filters, active state and multiplier",
      PROBE_SHARE_DELETED, c.deleted)
  end
end

local function cost_probe()
  local case = new_case("probe P12 section cost")
  local subject = hub(case, "subject")
  local name = PROBE_MARK .. "P12"
  case.rounds = 0
  case.at[PROBE_AT + 40] = function(c)
    local sections = subject.get_logistic_sections()
    local before, groups = sections.sections_count, #c.force.get_logistic_groups()
    local kept = assert(sections.add_section())
    local placed, place = outcome(function() return kept.set_slot(1, marker_filter("signal-0", PROBE_NUMBER, true)) end)
    local marker = result_text(placed, place)
    local sink, failed = 0, {}
    local function round()
      c.rounds = c.rounds + 1
      local reads = { "", "ASSIGNMENT_PROBE P12 micro round=" .. c.rounds .. " reads:" }
      local more = { "", "ASSIGNMENT_PROBE P12 micro round=" .. c.rounds .. " more reads:" }
      local structural = { "", "ASSIGNMENT_PROBE P12 micro round=" .. c.rounds .. " sections:" }
      local function run(line, kind, repeats, body)
        collectgarbage("collect")
        local profiler = helpers.create_profiler(true)
        profiler.restart()
        local ok, message = pcall(function()
          for index = 1, repeats do sink = sink + (body(index) or 0) end
        end)
        profiler.stop()
        if not ok then failed[#failed + 1] = kind .. ": " .. tostring(message) end
        line[#line + 1] = " " .. kind .. " x" .. repeats .. "="
        line[#line + 1] = profiler
      end
      local function clear_added()
        while sections.sections_count > kept.index do assert(sections.remove_section(sections.sections_count)) end
      end
      local function grouped()
        local made = {}
        for index = 1, PROBE_COST_STRUCTURAL do made[index] = assert(sections.add_section(name)) end
        return made
      end
      run(reads, "empty", PROBE_COST_REPEATS, function() return 0 end)
      run(reads, "get_slot(1)", PROBE_COST_REPEATS, function()
        local slot = kept.get_slot(1)
        return slot.min or 0
      end)
      run(reads, "valid", PROBE_COST_REPEATS, function() return kept.valid and 1 or 0 end)
      run(reads, "group", PROBE_COST_REPEATS, function() return kept.group == "" and 1 or 0 end)
      run(reads, "get_section(1)", PROBE_COST_REPEATS, function() return subject.get_logistic_sections().get_section(1).valid and 1 or 0 end)
      run(reads, "active", PROBE_COST_REPEATS, function() return kept.active and 1 or 0 end)
      run(reads, "is_manual", PROBE_COST_REPEATS, function() return kept.is_manual and 1 or 0 end)
      run(reads, "filters_count", PROBE_COST_REPEATS, function() return kept.filters_count end)
      run(more, "multiplier", PROBE_COST_REPEATS, function() return kept.multiplier end)
      run(more, "filters array", PROBE_COST_REPEATS, function() return #kept.filters end)
      run(more, "set_slot(1)", PROBE_COST_REPEATS, function(index)
        kept.set_slot(1, marker_filter("signal-0", PROBE_NUMBER + index % 2, true))
        return 1
      end)
      run(structural, "add", PROBE_COST_STRUCTURAL, function()
        assert(sections.add_section())
        return 1
      end)
      clear_added()
      for _ = 1, PROBE_COST_STRUCTURAL do assert(sections.add_section()) end
      run(structural, "remove", PROBE_COST_STRUCTURAL, function(index)
        return sections.remove_section(kept.index + PROBE_COST_STRUCTURAL - index + 1) and 1 or 0
      end)
      run(structural, "add named", PROBE_COST_STRUCTURAL, function()
        assert(sections.add_section(name))
        return 1
      end)
      clear_added()
      local made = grouped()
      run(structural, "group empty", PROBE_COST_STRUCTURAL, function(index)
        made[index].group = ""
        return 1
      end)
      clear_added()
      run(structural, "add+remove", PROBE_COST_STRUCTURAL, function()
        local added = assert(sections.add_section())
        return sections.remove_section(added.index) and 1 or 0
      end)
      run(structural, "add+remove named", PROBE_COST_STRUCTURAL, function()
        local added = assert(sections.add_section(name))
        return sections.remove_section(added.index) and 1 or 0
      end)
      run(structural, "add+detach+remove named", PROBE_COST_STRUCTURAL, function()
        local added = assert(sections.add_section(name))
        added.group = ""
        return sections.remove_section(added.index) and 1 or 0
      end)
      log(reads)
      log(more)
      log(structural)
    end
    for _ = 1, PROBE_COST_ROUNDS do round() end
    outcome(function() return kept.set_slot(1, marker_filter("signal-0", PROBE_NUMBER, true)) end)
    local kept_text = slot_detail(kept.get_slot(1))
    sections.remove_section(kept.index)
    if options.negative then assert(sections.add_section()) end
    if not options.negative then c.force.delete_logistic_group(name) end
    c.left = (sections.sections_count - before) .. "/" .. (#c.force.get_logistic_groups() - groups)
    c.failed = table.concat(failed, "; ")
    probe("P12 left", { "marker=" .. marker, "sections/groups=" .. c.left, "failed=" .. (c.failed == "" and "none" or c.failed),
      "kept=" .. kept_text })
  end
  case.verify = function(c)
    check(c.name .. ": every measurement finished", "", c.failed)
    check(c.name .. ": the measurements leave no section and no force group behind", "0/0", c.left)
  end
end

local function is_service(name)
  return string.sub(name, 1, #SERVICE) == SERVICE
end

local function marker_code(platform_index, id)
  return MARKER_TAG + platform_index * MARKER_SPAN + id
end

local function marker_slot(kind, base, platform_index, id)
  return {value = {type = "virtual", name = MARKER_SIGNALS[kind][base], quality = "normal"}, min = marker_code(platform_index, id)}
end

local function service_section(entity, id, role)
  for _, own in ipairs(own_marks(entity)) do
    if own.id == id and own.role == role then return own.section end
  end
end

local function service_roles(entity)
  local parts = {}
  for _, own in ipairs(own_marks(entity)) do parts[#parts + 1] = own.role end
  table.sort(parts)
  return table.concat(parts, ",")
end

local function role_count(entity, id, role)
  local count = 0
  for _, own in ipairs(own_marks(entity)) do
    if own.id == id and own.role == role then count = count + 1 end
  end
  return count
end

local function named_count(entity, name)
  local found, sections = 0, entity.get_logistic_sections()
  for index = 1, sections.sections_count do
    if sections.get_section(index).group == name then found = found + 1 end
  end
  return found
end

local function slot_line(slot, anonymous)
  local value = slot and slot.value
  local minimum = slot and slot.min or 0
  if value and value.type == "virtual" and minimum >= MARKER_TAG and minimum < 2 * MARKER_TAG then
    local rest = minimum - MARKER_TAG
    return "virtual:" .. value.name .. "/" .. (anonymous and "#" or math.floor(rest / MARKER_SPAN)) .. "/" .. rest % MARKER_SPAN
  end
  return request_text(slot)
end

local function section_line(section, label, anonymous)
  local slots = {}
  for position = 1, section.filters_count do
    local line = slot_line(section.get_slot(position), anonymous)
    if line ~= "-" then slots[#slots + 1] = line end
  end
  return label .. "|" .. tostring(section.is_manual) .. "|" .. tostring(section.active) .. "|" .. table.concat(slots, ",")
end

local function layout(entity, anonymous)
  local parts = {}
  for _, own in ipairs(own_marks(entity)) do
    parts[#parts + 1] = section_line(own.section, own.id .. " " .. own.role, anonymous)
  end
  table.sort(parts)
  return table.concat(parts, ";")
end

local function named_layout(entity)
  local parts, sections = {}, entity.get_logistic_sections()
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    if is_service(section.group) or section.group == RENAMED then
      parts[#parts + 1] = section_line(section, quoted(string.gsub(section.group, "^" .. SERVICE .. "p%d+ ", SERVICE_ALIAS)))
    end
  end
  table.sort(parts)
  return table.concat(parts, ";")
end

local function named_marks(entity)
  local named = 0
  for _, own in ipairs(own_marks(entity)) do
    if own.section.group ~= "" then named = named + 1 end
  end
  return named
end

local function registry(entity)
  return remote.call(ADAPTER, "debug_registry", entity.surface.platform.index)
end

local function force_groups(force)
  local parts, counts, service = {}, {}, 0
  for _, name in ipairs(force.get_logistic_groups()) do
    local group = force.get_logistic_group(name)
    local count = group and #group.members or "gone"
    parts[#parts + 1] = (is_service(name) and SERVICE_ALIAS or name) .. ":" .. tostring(count)
    counts[#counts + 1] = tostring(count)
    if is_service(name) then service = service + 1 end
  end
  table.sort(parts)
  table.sort(counts)
  return {text = table.concat(parts, ","), counts = table.concat(counts, ","), total = #counts, service = service}
end

local function edit_seeded(case, entity, changes)
  local payload = { id = FREIGHT.id }
  for name, value in pairs(changes) do
    payload[name] = (name == "from" or name == "to") and set(value) or value
  end
  player.force = case.force
  remote.call(ADAPTER, "debug_assignment", player.index, entity.surface.platform.index, payload)
end

local function legacy_reference()
  local case = new_case("1.0.3 state seeded")
  local twin, seeded = hub(case, "twin"), hub(case, "seeded")
  cell(case, nil)
  local specs = {
    { id = 1, name = "Iron reserve", kind = "reserve", source = "planet", from = { "nauvis" }, items = { { IRON, 200 } } },
    { id = 2, name = "Freight", kind = "transport", source = "planet", from = { "fulgora" }, to = { "nauvis" }, sink = "platforms",
      items = { { COPPER, 50, "rare" }, { "steel-plate", 100 } } },
    { id = 3, name = "Depot", kind = "depot", supply = "planet", from = { "nauvis" }, proxy = true, items = { { "stone-brick", 200 } } },
  }
  for _, spec in ipairs(specs) do
    assign(case, twin, { key = spec.name, name = spec.name, kind = spec.kind, from = spec.from, to = spec.to, source = spec.source,
      sink = spec.sink, supply = spec.supply, proxy = spec.proxy, items = spec.items })
  end
  remote.call(ADAPTER, "debug_v2_legacy", seeded, specs)
  if options.negative then patch(case, twin, "Depot", { name = "Depot disturbed" }) end
  local function snapshot(entity)
    return { registry = registry(entity), layout = layout(entity, true), state = section_state(entity),
      count = entity.get_logistic_sections().sections_count, named = named_marks(entity) }
  end
  local function read(c, step)
    c[step] = { own = snapshot(twin), seed = snapshot(seeded), groups = force_groups(c.force) }
    local own, seed = c[step].own, c[step].seed
    probe(step, { "own=" .. table.concat({ own.registry, own.layout, own.state, own.count, own.named }, " "),
      "seed=" .. table.concat({ seed.registry, seed.layout, seed.state, seed.count, seed.named }, " "),
      "groups=" .. c[step].groups.text })
  end
  case.at[PROBE_AT] = function(c) read(c, "seeded") end
  case.at[6000] = function(c)
    for _, entity in ipairs({ twin, seeded }) do patch(c, entity, "Iron reserve", { from = { "vulcanus" } }) end
  end
  case.at[6100] = function(c) read(c, "moved") end
  case.at[7000] = function(c)
    for _, entity in ipairs({ twin, seeded }) do patch(c, entity, "Freight", { name = "Freight renamed" }) end
  end
  case.at[7100] = function(c) read(c, "renamed") end
  case.verify = function(c)
    local what = c.name .. ": "
    local function same(label, step)
      local own, seed = c[step].own, c[step].seed
      check(what .. label, table.concat({ own.registry, own.layout, own.state }, "|"),
        table.concat({ seed.registry, seed.layout, seed.state }, "|"))
    end
    same("the seeded state works like what the mod writes itself", "seeded")
    same("a changed source planet drives the seeded sections like its own", "moved")
    same("a renamed assignment leaves the seeded sections like its own", "renamed")
    check(what .. "the request is on over the source planet and the locks follow the kinds",
      "hold=false,hold=false,hold=true,req_fulgora=false,req_nauvis=true", c.seeded.own.state)
    check(what .. "away from the source planet the lock is on and the request off",
      "hold=false,hold=true,hold=true,req_fulgora=false,req_vulcanus=false", c.moved.seed.state)
    local counts = {}
    for _, step in ipairs({ "seeded", "moved", "renamed" }) do
      counts[#counts + 1] = c[step].own.count .. "/" .. c[step].seed.count
    end
    check(what .. "one section per written role throughout", "5/5 5/5 5/5", table.concat(counts, " "))
    check(what .. "nothing the mod writes itself carries a name", "0/0/0",
      c.seeded.own.named .. "/" .. c.moved.own.named .. "/" .. c.renamed.own.named)
    local function groups(step)
      return c[step].groups.total .. "/" .. c[step].groups.service .. "/" .. c[step].groups.counts
    end
    check(what .. "the first tick takes the service groups of the seeded sections away", "0/0/ 0/0/ 0/0/",
      groups("seeded") .. " " .. groups("moved") .. " " .. groups("renamed"))
    check(what .. "the seeded sections are unnamed from the first tick", "0 0 0",
      c.seeded.seed.named .. " " .. c.moved.seed.named .. " " .. c.renamed.seed.named)
  end
end

local function legacy_damaged()
  local names = { "orphan", "joined", "joined other", "copied", "copy target", "renamed", "full", "off" }
  local case = new_case("1.0.3 damaged states")
  local hubs = {}
  for _, role in ipairs(names) do hubs[role] = hub(case, role) end
  cell(case, nil)
  remote.call(ADAPTER, "debug_v2_legacy", hubs.orphan, { FREIGHT }, { steps = { { op = "remove", id = 1 } } })
  remote.call(ADAPTER, "debug_v2_legacy", hubs.joined, { FREIGHT }, { steps = {
    { op = "join", id = 1, role = "hold", hub = hubs["joined other"] },
    { op = "join", id = 1, role = "req_fulgora", pad = case.pad },
  } })
  remote.call(ADAPTER, "debug_v2_legacy", hubs.copied, { FREIGHT }, { steps = { { op = "copy", id = 1, hub = hubs["copy target"] } } })
  remote.call(ADAPTER, "debug_v2_legacy", hubs.renamed, { FREIGHT }, { steps = { { op = "rename", id = 1, role = "hold", name = RENAMED } } })
  remote.call(ADAPTER, "debug_v2_legacy", hubs.full, { FREIGHT }, { steps = { { op = "full" } } })
  remote.call(ADAPTER, "debug_v2_legacy", hubs.off, { FREIGHT }, { off = true })
  local function total(entity)
    return entity.get_logistic_sections().sections_count
  end
  local function read(c)
    local parts = {}
    for _, role in ipairs(names) do
      local entity = hubs[role]
      parts[#parts + 1] = role .. "={" .. layout(entity, true) .. " named={" .. named_layout(entity) .. "} total=" .. total(entity) .. "}"
    end
    return table.concat(parts, " ") .. " pad={" .. named_layout(case.pad) .. "} groups={" .. force_groups(c.force).text .. "}"
  end
  local function summary(c)
    local on_pad = SERVICE .. "p" .. hubs.joined.surface.platform.index .. " f1 transport req_fulgora · Freight"
    return table.concat({
      "deleted=" .. service_roles(hubs.orphan),
      "joined=" .. total(hubs["joined other"]) .. "/" .. named_count(case.pad, on_pad),
      "copied=" .. total(hubs["copy target"]),
      "renamed=" .. total(hubs.renamed) .. "/" .. named_count(hubs.renamed, RENAMED),
      "full=" .. total(hubs.full) .. "/<" .. service_roles(hubs.full) .. ">",
      "registry only=" .. service_roles(hubs.off),
    }, " ")
  end
  case.at[PROBE_AT] = function(c)
    c.passed = read(c)
    c.summary = summary(c)
    c.service = force_groups(c.force).service .. "/" .. force_groups(c.force).text
    probe("D1", { c.passed, c.summary })
  end
  case.at[7000] = function(c)
    if options.negative then
      for index = hubs["joined other"].get_logistic_sections().sections_count, 1, -1 do
        hubs["joined other"].get_logistic_sections().remove_section(index)
      end
    end
  end
  case.at[8000] = function(c)
    for _, role in ipairs({ "orphan", "renamed", "off" }) do edit_seeded(c, hubs[role], { name = "Freight edited" }) end
  end
  case.at[8100] = function(c)
    c.edited = read(c)
    c.edited_summary = summary(c)
    probe("D2", { c.edited, c.edited_summary })
  end
  case.verify = function(c)
    local what = c.name .. ": "
    local registry = remote.call(ADAPTER, "debug_registry", hubs.full.surface.platform.index)
    check(what .. "the sections the player deleted are back after the first pass", LEGACY_SUMMARY, c.summary)
    check(what .. "the first tick leaves no service group, only the group the player renamed", "0/Player renamed:1", c.service)
    check(what .. "a hub full of sections leaves both roles broken", "true",
      tostring(registry:find("broken={hold=true,req_fulgora=true}", 1, true) ~= nil))
    check(what .. "an edit leaves the other damaged states as they were", LEGACY_SUMMARY, c.edited_summary)
  end
end

local function still_case()
  local case = new_case("marker keeps the slots still")
  local depot = hub(case, "depot")
  assign(case, depot, {kind = "depot", supply = "planet", from = {"nauvis"}, proxy = true, items = {{IRON, 200}}})
  local collector = hub(case, "collector")
  assign(case, collector, {kind = "reserve", source = "platforms", from = {"nauvis"}, items = {{IRON, 5000}}})
  case.at[2000] = function(c)
    c.while_short = section_state(depot)
    remote.call(ADAPTER, "debug_slot_writes", depot.unit_number)
  end
  case.at[3000] = function(c)
    player.force = c.force
    remote.call(ADAPTER, "debug_assignment_remove", player.index, collector.surface.platform.index, c.filters.collector)
  end
  case.at[3500] = function(c)
    if options.negative then service_section(depot, c.filters.depot, "hold").clear_slot(1) end
  end
  case.at[4000] = function(c)
    c.writes = remote.call(ADAPTER, "debug_slot_writes")
    c.after = section_state(depot)
  end
  case.verify = function(c)
    check(c.name .. ": the lock is on while a collector is short", "hold=true", c.while_short)
    check(c.name .. ": the lock goes off once no collector is short", "hold=false", c.after)
    check(c.name .. ": switching the lock writes no slot of the hub", "0/0", c.writes.set .. "/" .. c.writes.clear)
  end
end

local function repair_case()
  local case = new_case("marker repair")
  case.service_left = 1
  local subject = hub(case, "subject")
  local index = subject.surface.platform.index
  local reserve = assign(case, subject, {kind = "reserve", source = "planet", from = {"nauvis"}, items = {{IRON, 200}}})
  local freight = assign(case, subject, {key = "freight", name = "Freight", kind = "transport", source = "planet",
    from = {"fulgora"}, to = {"nauvis"}, items = {{COPPER, 50}}})
  local own = "virtual:signal-battery-full/" .. marker_code(index, reserve)
  case.at[PROBE_AT] = function(c)
    local section = service_section(subject, reserve, "hold")
    local function state()
      local parts = {}
      for position = 1, 3 do parts[position] = slot_text(section.get_slot(position)) end
      return table.concat(parts, ",")
    end
    c.before = state()
    section.clear_slot(1)
    c.erased = state()
    section.set_slot(1, {value = {type = "virtual", name = "signal-0", quality = "normal"}, min = 5})
    c.changed = state()
    section.set_slot(1, {value = item_value("coal"), min = 1})
    c.replaced = state()
    probe("R1", { "before=" .. c.before, "erased=" .. c.erased, "changed=" .. c.changed, "replaced=" .. c.replaced })
  end
  case.at[PROBE_AT + 10] = function(c)
    local section = service_section(subject, reserve, "hold")
    section.filters = { {value = item_value(IRON), min = 0, request_from = "all"} }
    c.bulk_now = slot_text(section.get_slot(1)) .. "," .. slot_text(section.get_slot(2))
  end
  case.at[PROBE_AT + 100] = function(c)
    local section = service_section(subject, reserve, "hold")
    c.bulk_later = slot_text(section.get_slot(1)) .. "," .. slot_text(section.get_slot(2))
    local copy = assert(subject.get_logistic_sections().add_section())
    copy.set_slot(1, section.get_slot(1))
    c.duplicate_now = role_count(subject, reserve, "hold")
  end
  case.at[PROBE_AT + 200] = function(c)
    c.duplicate_later = role_count(subject, reserve, "hold")
    local sections = subject.get_logistic_sections()
    local orphan = assert(sections.add_section())
    orphan.set_slot(1, marker_slot("reserve", "hold", index, 77))
    c.plain = assert(sections.add_section())
    c.plain.set_slot(1, marker_slot("transport", "hold", index + 1000, 1))
    c.plain.set_slot(2, {value = item_value("coal"), min = 0})
    c.foreign = assert(sections.add_section(SERVICE .. "p" .. (index + 1000) .. " f1 transport hold · Far"))
    c.foreign.set_slot(1, marker_slot("transport", "hold", index + 1000, 1))
    if options.negative then
      assert(sections.add_section(SERVICE .. "p" .. (index + 1000) .. " f1 transport req_nauvis · Far"))
    end
  end
  case.at[PROBE_AT + 300] = function(c)
    c.plain_after = tostring(c.plain.valid) .. "," .. slot_text(c.plain.get_slot(1)) .. "," .. slot_text(c.plain.get_slot(2))
    c.foreign_after = tostring(c.foreign.valid) .. "," .. slot_text(c.foreign.get_slot(1))
    c.total = subject.get_logistic_sections().sections_count
  end
  case.at[915] = function(c)
    subject.get_logistic_sections().remove_section(service_section(subject, reserve, "hold").index)
    subject.get_logistic_sections().remove_section(service_section(subject, freight, "req_fulgora").index)
    c.removed = role_count(subject, reserve, "hold") .. "/" .. role_count(subject, freight, "req_fulgora")
  end
  case.at[980] = function(c)
    local back, back_request = service_section(subject, reserve, "hold"), service_section(subject, freight, "req_fulgora")
    c.restored = role_count(subject, reserve, "hold") .. "/" .. role_count(subject, freight, "req_fulgora") .. "/"
      .. tostring(back.active) .. "/" .. tostring(back_request.active)
    c.restored_slots = slot_text(back.get_slot(1)) .. "," .. slot_text(back.get_slot(2)) .. ";"
      .. slot_text(back_request.get_slot(1)) .. "," .. slot_text(back_request.get_slot(2))
    probe("R2", { "restored=" .. c.restored, "slots=" .. c.restored_slots })
  end
  case.verify = function(c)
    local what = c.name .. ": "
    local marked = own .. ",iron-plate/0,-"
    check(what .. "an erased marker slot is written back at once, the items keep their places", marked, c.erased)
    check(what .. "a changed marker slot is written back at once", marked, c.changed)
    check(what .. "an item put over the marker is replaced by the marker and the items of the assignment", marked, c.replaced)
    check(what .. "a bulk write without a slot event leaves the old layout until the next pass", "iron-plate/0,-", c.bulk_now)
    check(what .. "the next pass puts the marker in front of the items", own .. ",iron-plate/0", c.bulk_later)
    check(what .. "a second section of the same role appears beside the first", 2, c.duplicate_now)
    check(what .. "the pass leaves one managed section per role", 1, c.duplicate_later)
    check(what .. "a foreign marker is stripped from an unnamed section that stays with the player", "true,-,coal/0", c.plain_after)
    check(what .. "a foreign marker in a named section is left alone", "true,virtual:signal-lock/" .. marker_code(index + 1000, 1), c.foreign_after)
    check(what .. "the own marker without a registry record is gone, the player's sections stay", 6, c.total)
    check(what .. "a section removed with the bin is gone at once", "0/0", c.removed)
    check(what .. "within one circle of the controller both sections are back, switched as their role needs",
      "1/1/false/false", c.restored)
    check(what .. "the restored sections start with their markers and carry the items of the assignment",
      own .. ",iron-plate/0;virtual:signal-unlock/" .. marker_code(index, freight) .. ",copper-plate/50", c.restored_slots)
    local left = {}
    for _, name in ipairs(c.force.get_logistic_groups()) do
      if is_service(name) then
        local group = c.force.get_logistic_group(name)
        left[#left + 1] = string.gsub(name, "^" .. SERVICE .. "p%d+ ", SERVICE_ALIAS) .. ":" .. tostring(group and #group.members or "gone")
      end
    end
    table.sort(left)
    check(what .. "exactly one service group is left in the force, the one of the named foreign section left to the player",
      SERVICE_ALIAS .. "f1 transport hold · Far:1", table.concat(left, ","))
  end
end

local function compact(entity)
  local parts = {}
  for _, own in ipairs(own_marks(entity)) do
    local slot = own.section.get_slot(2)
    parts[#parts + 1] = own.id .. " " .. own.role .. ":" .. slot.value.name .. "/" .. tostring(slot.min) .. "/"
      .. (slot.import_from and slot.import_from.name or "-")
  end
  table.sort(parts)
  return table.concat(parts, ";")
end

local function unnamed_case()
  local case = new_case("sections without a name")
  local subject = hub(case, "subject")
  assert(subject.get_logistic_sections().add_section("Player group"))
  local function groups()
    local names = case.force.get_logistic_groups()
    return (#names > 0 and table.concat(names, ",") or "<none>") .. "," .. force_groups(case.force).service
  end
  local function imported(section)
    local slot = section.get_slot(2)
    return slot.value.name .. "/" .. tostring(slot.min)
  end
  case.at[PROBE_AT + 40] = function(c)
    local before = groups()
    local id = assign(case, subject, {kind = "reserve", source = "planet", from = {"nauvis"}, items = {{IRON, 200}}})
    c.id = id
    c.created = section_state(subject) .. "/" .. named_marks(subject) .. "/" .. groups() .. "/" .. before
    remote.call(ADAPTER, "debug_slot_writes", subject.unit_number)
    c.hub = compact(subject)
    if options.negative then
      patch(c, subject, nil, {items = {{IRON, 100}}})
    else
      patch(c, subject, nil, {name = "Renamed"})
    end
    c.renamed_writes = remote.call(ADAPTER, "debug_slot_writes")
    c.renamed = compact(subject)
  end
  case.at[PROBE_AT + 60] = function(c)
    local mine = assert(subject.get_logistic_sections().add_section("Mine"))
    mine.set_slot(1, {value = item_value(COPPER), min = 5})
    c.hold = service_section(subject, c.id, "hold")
    c.hold.group = "Mine"
    c.joined = c.hold.group .. "/" .. slot_text(c.hold.get_slot(1)) .. "/" .. slot_text(c.hold.get_slot(2))
  end
  case.at[PROBE_AT + 180] = function(c)
    local hold = service_section(subject, c.id, "hold")
    local group = case.force.get_logistic_group("Mine")
    c.left = tostring(hold ~= nil and hold == c.hold) .. "/" .. (hold and hold.group or "<missing>") .. "/"
      .. (hold and imported(hold) or "-") .. "/" .. #group.members .. "/" .. group.filters[1].value.name .. "/" .. named_marks(subject)
  end
  case.at[FINISH_AT] = function(c)
    if options.negative then
      service_section(subject, c.id, "hold").group = "Mine"
    end
  end
  case.verify = function(c)
    local what = c.name .. ": "
    check(what .. "a new assignment writes unnamed sections and no group of the force",
      "hold=false,req_nauvis=true/0/Player group,0/Player group,0", c.created)
    check(what .. "a rename writes no slot of the hub", "0/0", c.renamed_writes.set .. "/" .. c.renamed_writes.clear)
    check(what .. "a rename leaves the hub as it was", c.hub, c.renamed)
    check(what .. "a section moved into a group of the player takes the filters of that group",
      "Mine/copper-plate/5/-", c.joined)
    check(what .. "the mod takes the same section out of the group of the player again and writes its slots anew",
      "true//iron-plate/0/1/copper-plate/0", c.left)
    check(what .. "the hub of the assignment reads the same before and after",
      "1 hold:iron-plate/0/-;1 req_nauvis:iron-plate/200/nauvis", compact(subject))
  end
end

local function unlink_case()
  local case = new_case("named section unlinked by a rewrite")
  local subject = hub(case, "subject")
  local specs = {
    { id = 1, name = "Iron reserve", kind = "reserve", source = "planet", from = {"nauvis"}, items = {{IRON, 200}} },
    { id = 2, name = "Depot", kind = "depot", supply = "planet", from = {"nauvis"}, items = {{COPPER, 100}} },
  }
  remote.call(ADAPTER, "debug_v2_legacy", subject, specs)
  local function state()
    local groups = force_groups(case.force)
    return named_marks(subject) .. "/" .. groups.total .. "/" .. groups.counts
  end
  case.at[PROBE_AT] = function(c)
    c.unlinked = state() .. "/" .. tostring(remote.call(ADAPTER, "debug_cleanup_pending"))
    remote.call(ADAPTER, "debug_slot_writes", subject.unit_number)
    edit_seeded(c, subject, { name = "Renamed" })
    c.writes = remote.call(ADAPTER, "debug_slot_writes")
    c.rewritten = state()
    c.hub = compact(subject)
  end
  case.at[FINISH_AT] = function(c)
    if options.negative then
      service_section(subject, 1, "hold").group = SERVICE .. "p" .. subject.surface.platform.index .. " f1 reserve hold · Iron reserve"
    end
  end
  case.verify = function(c)
    local what = c.name .. ": "
    check(what .. "the first pass unlinks the seeded sections and takes their service groups away", "0/0//false", c.unlinked)
    check(what .. "the rewrite of one assignment writes no slot", "0/0", c.writes.set .. "/" .. c.writes.clear)
    check(what .. "the rewrite leaves the hub without service names and groups", "0/0/", c.rewritten)
    check(what .. "the sections keep their markers and filters",
      "1 hold:iron-plate/0/-;1 req_nauvis:iron-plate/200/nauvis;2 hold:copper-plate/0/-", c.hub)
    check(what .. "at the end the hub carries no service name and the force lists no service group", "0/0",
      named_marks(subject) .. "/" .. force_groups(case.force).service)
  end
end

local function recovery_case()
  local case = new_case("registry lost")
  local subject = hub(case, "subject")
  local index = subject.surface.platform.index
  remote.call(ADAPTER, "debug_v2_legacy", subject, {
    { id = 1, name = "Freight", kind = "transport", source = "planet", from = {"fulgora"}, to = {"nauvis"}, items = {{IRON, 200}} },
    { id = 2, name = "Stock", kind = "depot", supply = "platform", from = {"nauvis"}, items = {{COPPER, 100}} },
  })
  local function recovered()
    local state = helpers.json_to_table(remote.call(ADAPTER, "debug_v2"))
    local parts = {}
    for _, filter in ipairs(state.v2[tostring(index)].filters) do
      local item = filter.items[1]
      parts[#parts + 1] = filter.id .. " " .. filter.name .. "|" .. filter.kind .. "|" .. filter.source .. "|" .. filter.supply
        .. "|" .. filter.from .. "|" .. item.name .. "/" .. item.min .. "|" .. tostring(filter.broken)
    end
    table.sort(parts)
    return table.concat(parts, ";")
  end
  case.at[PROBE_AT + 40] = function(c)
    remote.call(ADAPTER, "debug_slot_writes", subject.unit_number)
    remote.call(ADAPTER, "debug_registry_lost", index)
    if options.negative then
      subject.get_logistic_sections().remove_section(service_section(subject, 1, "req_fulgora").index)
    end
    pass()
    c.writes = remote.call(ADAPTER, "debug_slot_writes")
    c.recovered = recovered()
    c.adopted = named_marks(subject) .. "/" .. force_groups(case.force).total
    pass()
    c.again = recovered()
    player.force = c.force
    remote.call(ADAPTER, "debug_assignment", player.index, index, { id = 1, name = "Freight again" })
    c.edited = recovered() .. "/" .. named_marks(subject) .. "/" .. force_groups(case.force).total
  end
  case.verify = function(c)
    local what = c.name .. ": "
    local depot = "2 |depot|planet|platform|nauvis|copper-plate/100|nil"
    local freight = "1 |transport|planet|platform|fulgora|iron-plate/200|nil"
    check(what .. "the lost assignments return from the markers with their kind, places, items and minimums, without their names",
      freight .. ";" .. depot, c.recovered)
    check(what .. "the recovery adopts the marked sections and writes no slot", "0/0", c.writes.set .. "/" .. c.writes.clear)
    check(what .. "the request of the transport and both sections of the depot stay; the lock of the transport leaves with its unrecorded destinations",
      "1 req_fulgora:iron-plate/200/fulgora;2 hold:copper-plate/0/-;2 req_nauvis:copper-plate/100/nauvis", compact(subject))
    check(what .. "the recovery finds the seeded sections already unnamed and their service groups gone", "0/0", c.adopted)
    check(what .. "a second pass changes nothing", c.recovered, c.again)
    check(what .. "a recovered assignment takes an edit without a name or a service group coming back",
      "1 Freight again|transport|planet|platform|fulgora|iron-plate/200|nil;" .. depot .. "/0/0", c.edited)
  end
end

local function planet_edit_case()
  local case = new_case("request planet edited in the hub")
  local subject = hub(case, "subject")
  local id = assign(case, subject, {kind = "reserve", source = "planet", from = {"nauvis"}, items = {{IRON, 200}}})
  local function elsewhere(request)
    local item = request.get_slot(2)
    return { value = item.value, min = item.min, request_from = "planet", import_from = "vulcanus" }
  end
  local function planet(request)
    local item = request.get_slot(2)
    return item.import_from and item.import_from.name or "-"
  end
  local function moved(request, original)
    return tostring(request ~= original) .. "/" .. planet(request)
  end
  case.at[PROBE_AT + 40] = function(c)
    local request = service_section(subject, id, "req_nauvis")
    request.set_slot(2, elsewhere(request))
    c.edited = planet(request)
    c.original = request
  end
  case.at[PROBE_AT + 170] = function(c)
    local request = service_section(subject, id, "req_nauvis")
    c.replaced = moved(request, c.original)
    request.filters = { request.get_slot(1), elsewhere(request) }
    c.bulk_original = request
  end
  case.at[PROBE_AT + 300] = function(c)
    local request = service_section(subject, id, "req_nauvis")
    c.bulk = moved(request, c.bulk_original) .. "/" .. tostring(request.get_slot(2).min)
  end
  case.at[FINISH_AT] = function(c)
    if options.negative then
      local request = service_section(subject, id, "req_nauvis")
      request.filters = { request.get_slot(1), elsewhere(request) }
    end
  end
  case.verify = function(c)
    local what = c.name .. ": "
    check(what .. "the edited request carried another planet", "vulcanus", c.edited)
    check(what .. "the next circle replaced the request by one with the planet of the assignment",
      "true/nauvis", c.replaced)
    check(what .. "a bulk write without a slot event is undone by the next circle too",
      "true/nauvis/200", c.bulk)
    check(what .. "at the end the hub holds one request of the assignment with its planet",
      "1 hold:iron-plate/0/-;1 req_nauvis:iron-plate/200/nauvis", compact(subject))
  end
end

local function planet_swap_case()
  local case = new_case("request planet changed to another planet of the assignment")
  local subject = hub(case, "subject")
  local id = assign(case, subject, {kind = "reserve", source = "planet", from = {"nauvis", "fulgora"}, items = {{IRON, 200}}})
  local index = subject.surface.platform.index
  local function held()
    local text, broken = remote.call(ADAPTER, "debug_held", index, id)
    return text .. "|" .. (broken == "" and "-" or broken)
  end
  local function elsewhere(request)
    local item = request.get_slot(2)
    return { value = item.value, min = item.min, request_from = "planet", import_from = "nauvis" }
  end
  local function planet(request)
    local item = request and request.get_slot(2)
    return item and item.import_from and item.import_from.name or "-"
  end
  local function state(c)
    local target = service_section(subject, id, "req_nauvis")
    local request = service_section(subject, id, "req_fulgora")
    return held() .. "/" .. tostring(target == c.target) .. "/" .. tostring(target and target.valid or false) .. "/"
      .. (request and slot_text(request.get_slot(2)) or "<missing>") .. "/" .. planet(request)
  end
  local function before(c)
    return "hold=" .. c.hold_index .. ",req_fulgora=" .. (c.hold_index + 1) .. ",req_nauvis=" .. (c.hold_index + 2) .. "|-"
  end
  local function repaired(c)
    return "hold=" .. c.hold_index .. ",req_fulgora=" .. (c.hold_index + 2) .. ",req_nauvis=" .. (c.hold_index + 1) .. "|-"
  end
  local function settled(c)
    return repaired(c) .. "/true/true/iron-plate/200/fulgora"
  end
  case.at[PROBE_AT + 40] = function(c)
    c.hold_index = assert(service_section(subject, id, "hold")).index
    c.held = held()
    c.target = assert(service_section(subject, id, "req_nauvis"))
    local request = assert(service_section(subject, id, "req_fulgora"))
    c.order = c.target.index - request.index
    request.set_slot(2, elsewhere(request))
    c.edited = planet(request)
  end
  for offset = 44, 104, 4 do
    case.at[PROBE_AT + offset] = function(c)
      c.samples = c.samples or {}
      c.samples[#c.samples + 1] = held()
    end
  end
  case.at[PROBE_AT + 170] = function(c)
    c.first = state(c)
    local request = assert(service_section(subject, id, "req_fulgora"))
    c.later_order = c.target.index - request.index
    request.set_slot(2, elsewhere(request))
  end
  case.at[PROBE_AT + 300] = function(c)
    c.second = state(c)
    local request = assert(service_section(subject, id, "req_fulgora"))
    request.filters = { request.get_slot(1), elsewhere(request) }
    c.bulk = request
  end
  case.at[PROBE_AT + 420] = function(c)
    c.third = state(c) .. "/" .. tostring(c.bulk.valid)
  end
  case.at[FINISH_AT] = function(c)
    if options.negative then
      subject.get_logistic_sections().remove_section(assert(service_section(subject, id, "req_nauvis")).index)
    end
  end
  case.verify = function(c)
    local what = c.name .. ": "
    local healthy = settled(c)
    local stray = {}
    for _, sample in ipairs(c.samples) do
      if sample ~= before(c) and sample ~= repaired(c) then stray[#stray + 1] = sample end
    end
    check(what .. "before the edits every role holds a section of its own", before(c), c.held)
    check(what .. "the edited request carried the other planet of the assignment", "nauvis", c.edited)
    check(what .. "the first edit hit the request that stands before the request of the target planet", "1", tostring(c.order))
    check(what .. "sampled every 4 ticks up to the repair: no role is broken and no section belongs to two roles", "",
      table.concat(stray, ";"))
    check(what .. "the last sample before the second edit shows the repaired hub", repaired(c), c.samples[#c.samples])
    check(what .. "the next circle wrote the edited request anew with its planet and left the target section alone", healthy, c.first)
    check(what .. "the second edit hit the request that stands after the request of the target planet", "-1",
      tostring(c.later_order))
    check(what .. "the next circle wrote it anew again and left the target section alone", healthy, c.second)
    check(what .. "a bulk write without a slot event is undone within two circles, the target section alone again",
      healthy .. "/false", c.third)
    check(what .. "at the end the hub holds one request per planet of the assignment and the hold",
      "1 hold:iron-plate/0/-;1 req_fulgora:iron-plate/200/fulgora;1 req_nauvis:iron-plate/200/nauvis", compact(subject))
    check(what .. "at the end every role holds its own section and none is broken", healthy, state(c))
  end
end

local function shift_probe()
  local case = new_case("probe P13 slot shift")
  local subject = hub(case, "subject")
  case.at[PROBE_AT] = function(c)
    local sections = subject.get_logistic_sections()
    local section = assert(sections.add_section())
    local function state()
      return filters_text(section) .. " count=" .. section.filters_count .. " array=" .. #section.filters
    end
    for index = 1, 3 do section.set_slot(index, { value = item_value(PROBE_ITEMS[index]), min = 10 }) end
    local steps = {}
    local function step(label) steps[#steps + 1] = label .. "=" .. state() end
    step("filled")
    section.clear_slot(1)
    if options.negative then section.clear_slot(2) end
    step("cleared")
    section.set_slot(1, { value = item_value(PROBE_ITEMS[1]), min = 7 })
    step("replaced")
    section.set_slot(5, { value = item_value(PROBE_ITEMS[4]), min = 3 })
    step("beyond")
    c.steps = steps
    while sections.sections_count < HUB_FULL do assert(sections.add_section()) end
    local ok, extra = outcome(function() return sections.add_section() end)
    c.limit = sections.sections_count .. "/" .. outcome_text(ok, extra)
    probe("P13", { table.concat(steps, " "), "limit=" .. c.limit })
  end
  case.verify = function(c)
    local what = c.name .. ": "
    check(what .. "three item slots in a row read back as written", PROBE_SHIFT_FILLED, c.steps[1])
    check(what .. "a cleared slot stays empty in place and its neighbours keep their indexes", PROBE_SHIFT_CLEARED, c.steps[2])
    check(what .. "a written slot replaces the empty one in place", PROBE_SHIFT_REPLACED, c.steps[3])
    check(what .. "a slot written beyond the end leaves the gap empty", PROBE_SHIFT_BEYOND, c.steps[4])
    check(what .. "a hub full of sections refuses one more without an error", PROBE_HUB_LIMIT, c.limit)
  end
end

local function event_probe()
  local case = new_case("probe P14 slot events")
  local subject = hub(case, "subject")
  case.at[PROBE_AT] = function(c)
    local section = assert(subject.get_logistic_sections().add_section())
    slot_events, slot_phase, slot_watch = {}, "write", true
    section.set_slot(1, { value = item_value(IRON), min = 10 })
    section.set_slot(2, { value = item_value(COPPER), min = 0 })
    if options.negative then section.set_slot(3, { value = item_value("steel-plate"), min = 1 }) end
    section.clear_slot(1)
    section.filters = { { value = item_value("steel-plate"), min = 5 } }
    section.active = false
    subject.get_logistic_sections().remove_section(section.index)
    slot_phase = "after"
    c.sync = #slot_events
  end
  case.at[PROBE_AT + 10] = function(c)
    slot_watch = false
    c.text = "sync=" .. c.sync .. " total=" .. #slot_events .. " " .. table.concat(slot_events, "|")
    probe("P14", { c.text })
  end
  case.verify = function(c)
    check(c.name .. ": a script slot write raises the slot event at once; a bulk write, the active flag and a removal raise none",
      PROBE_SLOT_EVENTS, c.text)
  end
end

local function group_label(group)
  if group == "" then
    return "-"
  end
  return quoted(string.gsub(group, "^" .. SERVICE .. "p%d+ ", SERVICE_ALIAS))
end

local function state_line(entity, platform_index)
  local parts, own, sections = {}, {}, entity.get_logistic_sections()
  for position = 1, sections.sections_count do
    local section = sections.get_section(position)
    local mark = section.is_manual and read_mark(section) or nil
    if mark and mark.platform_index == platform_index then
      own[section] = mark.id .. " " .. (mark.base == "hold" and "hold" or "req_" .. tostring(mark.place))
    end
    parts[#parts + 1] = section_line(section, own[section] or group_label(section.group), true)
  end
  table.sort(parts)
  return table.concat(parts, ";")
end

local function foreign_line(section)
  local group = section.group == "" and "-" or "named"
  local first = section.is_manual and read_mark(section) and "marked" or slot_text(section.get_slot(1))
  return tostring(section.valid) .. "/" .. group .. "/" .. first .. "/" .. slot_text(section.get_slot(2))
end

local HELD_MARKED = "virtual:signal-lock/#/1,iron-plate/0:all:-"
local FREIGHT_REQUEST = "virtual:signal-unlock/#/1,iron-plate/200:planet:fulgora"
local NAMED_HELD = "\"⚙ Orbital Logistics — v2 p# f1 transport hold · Freight\"|true|true|iron-plate/0:all:-"
local NAMED_REQUEST = "\"⚙ Orbital Logistics — v2 p# f1 transport req_fulgora · Freight\"|true|true|iron-plate/200:planet:fulgora"
local ODD_NAME = SERVICE .. "leftover"
local UNKNOWN_KIND = SERVICE .. "p3 f9 unknown req · x"
local CLEANUP_ROLES = { "plain", "marked", "orphan", "joined", "copy hub", "stale", "forgotten", "renamed", "player" }

local function vanilla_group(case, entity, spec)
  local section = assert(entity.get_logistic_sections().add_section(spec[1]), "Could not seed the group " .. spec[1])
  for _, entry in ipairs(spec[2]) do
    local value = item_value(entry[1])
    value.quality = entry[4] or "normal"
    section.set_slot(entry[3], {value = value, min = entry[2]})
  end
  assert(entity.get_logistic_sections().remove_section(section.index))
  return assert(case.force.get_logistic_group(spec[1]), "The group did not outlive its section: " .. spec[1])
end

local function block_state(entity, id)
  local head = id .. ":"
  for entry in string.gmatch(remote.call(ADAPTER, "debug_blocks", entity.surface.platform.index), "[^\n]+") do
    if string.sub(entry, 1, #head) == head then return string.sub(entry, #head + 1) end
  end
  return "<missing>"
end

local function slot_writes()
  local writes = remote.call(ADAPTER, "debug_slot_writes")
  return writes.set .. "/" .. writes.clear
end

local function lost_case()
  local case = new_case("linked group lost outside the mod")
  local subject, other = hub(case, "subject"), hub(case, "other")
  cell(case, nil)
  for _, spec in ipairs(LOST_GROUPS) do vanilla_group(case, subject, spec) end
  local member = assert(case.pad.get_logistic_sections().add_section("Shared stock"))
  local function linked(entity, key, name, blocks)
    player.force = case.force
    local index = entity.surface.platform.index
    local id = remote.call(ADAPTER, "debug_assignment_add", player.index, index)
    remote.call(ADAPTER, "debug_assignment", player.index, index,
      {id = id, name = name, kind = "reserve", source = "platforms", from = {}, to = {}, blocks = blocks})
    case.filters[key] = id
    return id
  end
  local function stock(name, active)
    return {active = active ~= false, group = name}
  end
  local function own(item, minimum)
    return {active = true, items = {{name = item, min = minimum}}}
  end
  linked(subject, "a", "Shared", {stock("Shared stock"), own("coal", 10)})
  linked(subject, "e", "Window", {stock("Window stock")})
  linked(subject, "f", "Edited", {stock("Edited stock")})
  assign(case, subject, {key = "g", name = "G", kind = "reserve", source = "platforms", from = {}, items = {{"sulfur", 2}}})
  linked(subject, "r", "Renamed", {stock("Renamed stock")})
  linked(subject, "m", "Migrated", {stock("Migrated stock")})
  linked(subject, "x", "Legacy", {stock("Legacy stock")})
  linked(subject, "q", "Quiet legacy", {stock("Quiet legacy", false), own("copper-cable", 6)})
  linked(other, "o", "Shared far", {stock("Shared stock", false), own("stone-brick", 4)})
  local probe_section = assert(other.get_logistic_sections().add_section())
  local written, detail = outcome(function()
    probe_section.filters = { [2] = {value = item_value(COPPER), min = 3}, [4] = {value = item_value("coal"), min = 6} }
    return "ok"
  end)
  case.lost_sparse = "write=" .. outcome_text(written, detail) .. " count=" .. tostring(probe_section.filters_count)
    .. " slots=" .. filters_text(probe_section)
  probe("P16 sparse filters write", { case.lost_sparse })
  other.get_logistic_sections().remove_section(probe_section.index)
  local function sections()
    return section_slots(subject) .. "|" .. section_slots(other)
  end
  local function between_circles(first, action, verify)
    for at = first, first + 62 do
      case.at[at] = function(c)
        if game.tick % 60 == 12 then
          c.lost_acted = age
          action(c)
        elseif c.lost_acted and age == c.lost_acted + 3 then
          verify(c)
        end
      end
    end
  end
  case.late = true
  case.at[LOST_AT] = function(c)
    player.force = c.force
    if options.negative then remote.call(ADAPTER, "debug_restore", false) end
    c.lost_before = block_state(subject, c.filters.a) .. "|" .. block_state(other, c.filters.o)
    c.lost_sections = sections()
    remote.call(ADAPTER, "debug_slot_writes", subject.unit_number)
    c.force.delete_logistic_group("Shared stock")
    c.lost_gone = block_state(subject, c.filters.a)
  end
  case.at[LOST_AT + 70] = function(c)
    c.lost_circle = block_state(subject, c.filters.a) .. "|" .. block_state(other, c.filters.o)
    c.lost_writes = slot_writes()
    c.lost_member = group_label(member.group) .. "/" .. filters_text(member)
  end
  between_circles(LOST_AT + 100, function(c)
    remote.call(ADAPTER, "debug_slot_writes", subject.unit_number)
    c.force.delete_logistic_group("Window stock")
    c.lost_window_open = remote.call(ADAPTER, "debug_entity_open", player.index, subject.surface.platform.index)
    remote.call(ADAPTER, "debug_entity_close", player.index)
  end, function(c)
    c.lost_window = block_state(subject, c.filters.e) .. "/" .. game.tick % 60 .. "/" .. slot_writes()
  end)
  case.at[LOST_AT + 200] = function(c)
    remote.call(ADAPTER, "debug_slot_writes", subject.unit_number)
    c.force.delete_logistic_group("Edited stock")
    remote.call(ADAPTER, "debug_assignment", player.index, subject.surface.platform.index, {id = c.filters.g, name = "G renamed"})
    c.lost_edit = block_state(subject, c.filters.f) .. "/" .. slot_writes()
  end
  case.at[LOST_AT + 260] = function(c)
    vanilla_group(c, subject, {LOST_FOLLOW, {{"plastic-bar", 9, 3}}})
    c.force.delete_logistic_group("Renamed stock")
  end
  case.at[LOST_AT + 330] = function(c)
    local follow = c.force.get_logistic_group(LOST_FOLLOW)
    c.lost_renamed = block_state(subject, c.filters.r) .. "/" .. tostring(follow ~= nil) .. "/" .. follow.filters[3].min
  end
  case.at[LOST_AT + 400] = function(c)
    remote.call(ADAPTER, "debug_snapshot_drop", subject.surface.platform.index, c.filters.x, 1)
    remote.call(ADAPTER, "debug_snapshot_drop", subject.surface.platform.index, c.filters.q, 1)
    c.force.delete_logistic_group("Legacy stock")
    c.force.delete_logistic_group("Quiet legacy")
  end
  case.at[LOST_AT + 470] = function(c)
    c.lost_legacy = block_state(subject, c.filters.x)
    c.lost_quiet = block_state(subject, c.filters.q)
  end
  case.at[FINISH_AT + 5] = function(c)
    remote.call(ADAPTER, "debug_slot_writes", subject.unit_number)
    c.force.delete_logistic_group("Migrated stock")
    remote.call(ADAPTER, "debug_migrate")
    c.lost_migrated = block_state(subject, c.filters.m) .. "/" .. slot_writes()
    c.lost_sections_after = sections()
  end
  case.verify = function(c)
    local what = c.name .. ": "
    local shared = LOST_SHARED
    local a_kept, o_kept = "-|true|false|" .. shared .. ";-|true|false|coal|normal@1/10",
      "-|false|false|" .. shared .. ";-|true|false|stone-brick|normal@1/4"
    check(what .. "before the deletion the window shows both blocks as linked to the group with its items and their positions",
      "Shared stock|true|false|" .. shared .. ";-|true|false|coal|normal@1/10|Shared stock|false|false|" .. shared
        .. ";-|true|false|stone-brick|normal@1/4", c.lost_before)
    check(what .. "right after the script deleted the group the block reads as lost: its items are not read",
      "Shared stock|true|true|;-|true|false|coal|normal@1/10", c.lost_gone)
    check(what .. "by the next circle the blocks of both platforms are built-in with the same items, minimums and positions and their flags",
      a_kept .. "|" .. o_kept, c.lost_circle)
    check(what .. "the circle wrote no slot of the hub", "0/0", c.lost_writes)
    check(what .. "the foreign member of the deleted group on the landing pad stays nameless with its filters",
      "-/1=copper-plate/50,4=iron-plate/100,7=steel-plate/20", c.lost_member)
    check(what .. "the hub window opens and closes by script", "true from=character with_character=true", c.lost_window_open)
    check(what .. "closing the hub window makes the block built-in at once, before the next circle, without a written slot",
      "-|true|false|battery|normal@2/7/15/0/0", c.lost_window)
    check(what .. "an edit of another assignment recovers the lost block before the assignment is resolved: the item stays, no slot is written",
      "-|true|false|stone-brick|normal@1/4/0/0", c.lost_edit)
    check(what .. "a group renamed in a vanilla window is not followed: the block is built-in under the old items, the renamed group stays",
      "-|true|false|plastic-bar|normal@3/9/true/9", c.lost_renamed)
    check(what .. "a block without a copy, as in an old save, takes the merge of its assignment",
      "-|true|false|wood|normal@1/8", c.lost_legacy)
    check(what .. "a switched-off block without a copy stays empty and switched off next to the switched-on block of its assignment",
      "-|false|false|;-|true|false|copper-cable|normal@1/6", c.lost_quiet)
    check(what .. "the migration recovers the lost group before it rewrites the registry: no slot is written",
      "-|true|false|steel-plate|normal@5/30/0/0", c.lost_migrated)
    check(what .. "the service sections of both hubs are the same from the first deletion to the migration", c.lost_sections, c.lost_sections_after)
    check(what .. "the engine compacts a bulk write of filters with gaps onto the first slots, so a new group cannot copy the positions of a board with a gap",
      "write=ok count=2 slots=1=copper-plate/3,2=coal/6", c.lost_sparse)
  end
end

local function group_usage_case()
  local case = new_case("one use for each linked assignment block")
  local subject = hub(case, "subject")
  cell(case, nil)
  local name = "Shared block count"
  local native = assert(case.pad.get_logistic_sections().add_section(name))
  native.set_slot(1, { value = item_value(COPPER), min = 17 })
  native.active = false
  local id = assign(case, subject, { kind = "reserve", items = {} })
  local other = { force = game.create_force("orbital-holder-source"), name = "Incoming", filters = {}, roles = {}, entities = {} }
  local moved = hub(other, "moved")
  local moved_id = assign(other, moved, { kind = "reserve", items = {} })
  other.force.create_logistic_group(name)
  local unique = "Source force only"
  vanilla_group(other, moved, { unique, { { "steel-plate", 5, 1 } } })
  local function state()
    local group = assert(case.force.get_logistic_group(name))
    local disabled, owners = 0, {}
    for _, member in pairs(group.members) do
      local owner = member.owner
      if owner.name == "shm-ol-group-holder" then
        owners[owner.unit_number] = true
        local point = owner.get_logistic_point(defines.logistic_member_index.logistic_container)
        if not member.active and owner.force == case.force and case.force.get_surface_hidden(owner.surface)
          and not owner.operable and #(point.filters or {}) == 0 then disabled = disabled + 1 end
      end
    end
    local chests = 0
    for _ in pairs(owners) do chests = chests + 1 end
    return table.concat({ #group.members, disabled, chests, group.filters[1].min }, "/")
  end
  case.at[PROBE_AT + 400] = function(c)
    local previous = player.force
    local blocks = {}
    for i = 1, (options.negative and 100 or 101) do blocks[i] = { active = false, group = name } end
    patch(c, subject, nil, { blocks = blocks })
    patch(other, moved, nil, { blocks = { { active = false, group = name }, { active = false, group = unique } } })
    c.full = state()
    c.source_uses = #other.force.get_logistic_group(name).members
    player.force = previous
    game.merge_forces(other.force, c.force)
  end
  case.at[PROBE_AT + 540] = function(c)
    local previous = player.force
    c.merged = state()
    local group = c.force.get_logistic_group(unique)
    c.unique = group and (#group.members .. "/" .. group.filters[1].min) or "gone"
    player.force = c.force
    remote.call(ADAPTER, "debug_assignment_remove", player.index, subject.surface.platform.index, id)
    c.remaining = state()
    remote.call(ADAPTER, "debug_assignment_remove", player.index, moved.surface.platform.index, moved_id)
    player.force = previous
    c.released = state()
    c.native = native.valid and not native.active and native.group == name
  end
  case.verify = function(c)
    local label = c.name .. ": "
    check(label .. "101 linked but disabled blocks use two hidden chests, without requesting items", "102/101/2/17", c.full)
    check(label .. "the other force has its own member of the identically named group", 1, c.source_uses)
    check(label .. "a merged force's platform is counted once in the destination group", "103/102/2/17", c.merged)
    check(label .. "the source-only group moves with its disabled block and its own filters", "1/5", c.unique)
    check(label .. "removing one assignment leaves the other platform and the native member", "2/1/1/17", c.remaining)
    check(label .. "removing the final block leaves the player's filters and native member", "1/0/0/17", c.released)
    check(label .. "the player's original section is the same object with the same settings", true, c.native)
  end
end

local function cleanup_brief(count)
  return table.concat({ count.unlinked, count.removed, count.groups, count.left, count.failed }, "/")
end

local function cleanup_case()
  local case = new_case("cleanup of named service sections")
  local hubs = {}
  for _, role in ipairs(CLEANUP_ROLES) do hubs[role] = hub(case, role) end
  hubs.full = hub(case, "full")
  cell(case, nil)
  local function line(role)
    return state_line(hubs[role], hubs[role].surface.platform.index)
  end
  local function lines()
    local parts = {}
    for _, role in ipairs(CLEANUP_ROLES) do parts[#parts + 1] = line(role) end
    parts[#parts + 1] = state_line(case.pad, -1)
    parts[#parts + 1] = hubs.full.get_logistic_sections().sections_count .. "/<" .. service_roles(hubs.full) .. ">"
    return table.concat(parts, "|")
  end
  case.late = true
  case.at[FINISH_AT + 320] = function(c)
    local open = { id = 1, name = "Open", kind = "transport", source = "planet", from = { "fulgora" }, to = {}, items = { { COPPER, 50 } } }
    local plain = { { op = "quiet", id = 1, role = "hold" } }
    if options.negative then plain[#plain + 1] = { op = "stray", id = 1, role = "lock" } end
    remote.call(ADAPTER, "debug_v2_legacy", hubs.plain, { FREIGHT }, { steps = plain })
    remote.call(ADAPTER, "debug_v2_legacy", hubs.marked, { FREIGHT }, { steps = { { op = "mark" } } })
    remote.call(ADAPTER, "debug_v2_legacy", hubs.orphan, { FREIGHT }, { steps = { { op = "remove", id = 1 } } })
    remote.call(ADAPTER, "debug_v2_legacy", hubs.joined, { FREIGHT }, { steps = {
      { op = "mark" },
      { op = "join", id = 1, role = "hold", hub = hubs["copy hub"] },
      { op = "join", id = 1, role = "req_fulgora", pad = case.pad },
    } })
    remote.call(ADAPTER, "debug_v2_legacy", hubs.stale, { open }, { steps = {
      { op = "stray", id = 1, role = "hold" }, { op = "stray", id = 1, role = "lock" },
      { op = "stray", id = 1, role = "pull" }, { op = "stray", id = 1, role = "req" },
    } })
    remote.call(ADAPTER, "debug_v2_legacy", hubs.forgotten, { FREIGHT }, { steps = { { op = "forget", id = 1 } } })
    remote.call(ADAPTER, "debug_v2_legacy", hubs.renamed, { FREIGHT }, { steps = { { op = "rename", id = 1, role = "hold", name = RENAMED } } })
    remote.call(ADAPTER, "debug_v2_legacy", hubs.full, { FREIGHT }, { steps = { { op = "full" } } })
    local lost = assert(hubs.orphan.get_logistic_sections().add_section())
    lost.set_slot(1, { value = item_value(COPPER), min = 7 })
    lost.active = false
    local group = assert(hubs.player.get_logistic_sections().add_section("Player group"))
    group.set_slot(1, { value = item_value(IRON), min = 5 })
    local own = assert(hubs.player.get_logistic_sections().add_section())
    own.set_slot(1, { value = item_value(COPPER), min = 9 })
    for _, role in ipairs({ "plain", "marked", "copy hub" }) do
      remote.call(ADAPTER, "debug_slot_writes", hubs[role].unit_number)
    end
    local count = remote.call(ADAPTER, "debug_cleanup_run")
    c.summary = cleanup_brief(count)
    local writes = {}
    for _, role in ipairs({ "plain", "marked", "copy hub" }) do
      local taken = remote.call(ADAPTER, "debug_slot_writes", hubs[role].unit_number)
      writes[#writes + 1] = taken.set .. ":" .. taken.clear
    end
    c.writes = table.concat(writes, "/")
    for _, role in ipairs(CLEANUP_ROLES) do c[role] = line(role) end
    c.pad_line = state_line(case.pad, -1)
    c.groups = force_groups(c.force).service .. "/" .. force_groups(c.force).text
    _, c.broken = remote.call(ADAPTER, "debug_held", hubs.full.surface.platform.index, 1)
    local before = lines()
    c.again = cleanup_brief(remote.call(ADAPTER, "debug_cleanup_run")) .. "/" .. tostring(lines() == before)
    local fields = { "summary=" .. c.summary, "writes=" .. c.writes, "again=" .. c.again, "groups=" .. c.groups }
    for _, role in ipairs(CLEANUP_ROLES) do fields[#fields + 1] = role .. "={" .. c[role] .. "}" end
    fields[#fields + 1] = "pad={" .. c.pad_line .. "}"
    probe("C1", fields)
  end
  case.at[FINISH_AT + 330] = function(c)
    remote.call(ADAPTER, "debug_slot_writes", hubs.plain.unit_number)
    remote.call(ADAPTER, "debug_migrate")
    local taken = remote.call(ADAPTER, "debug_slot_writes")
    local plain = line("plain")
    c.migrated = taken.set .. ":" .. taken.clear .. "/" .. plain
    remote.call(ADAPTER, "debug_migrate")
    c.twice = tostring(line("plain") == plain)
    probe("C2", { "migrated=" .. c.migrated, "twice=" .. c.twice })
  end
  case.verify = function(c)
    local what = c.name .. ": "
    check(what .. "the summary names the sections unlinked, removed and deleted groups, with no name left and no failure",
      "8/6/19/0/0", c.summary)
    check(what .. "a named section without a marker is rewritten once, one with a marker is not written, a foreign copy loses only its marker",
      "4:2/0:0/0:1", c.writes)
    check(what .. "the named sections of the registry are nameless with a marker, the items behind it and their active flags",
      "1 hold|true|false|" .. HELD_MARKED .. ";1 req_fulgora|true|true|" .. FREIGHT_REQUEST, c.plain)
    check(what .. "a named section that already carries its marker only loses its name", "1 hold|true|true|" .. HELD_MARKED
      .. ";1 req_fulgora|true|true|" .. FREIGHT_REQUEST, c.marked)
    check(what .. "a service group without a section is deleted and a nameless section without a marker is left alone",
      "-|true|false|copper-plate/7:planet:-", c.orphan)
    check(what .. "the own sections of a group with foreign members are unlinked and marked",
      "1 hold|true|true|" .. HELD_MARKED .. ";1 req_fulgora|true|true|" .. FREIGHT_REQUEST, c.joined)
    check(what .. "a foreign member on another hub stays nameless with its filters and without the marker", "-|true|true|iron-plate/0:all:-", c["copy hub"])
    check(what .. "a foreign member on a landing pad stays nameless with its filters and without the marker",
      "-|true|true|;-|true|true|iron-plate/200:planet:fulgora", c.pad_line)
    check(what .. "a section with a role outside the plan is removed, the request of the assignment is kept",
      "1 req_fulgora|true|true|virtual:signal-unlock/#/1,copper-plate/50:planet:fulgora", c.stale)
    check(what .. "a named section without a registry record is removed", "", c.forgotten)
    check(what .. "the group the player renamed stays with its section, the other section is unlinked and marked",
      "\"Player renamed\"|true|true|iron-plate/0:all:-;1 req_fulgora|true|true|" .. FREIGHT_REQUEST, c.renamed)
    check(what .. "the groups and sections of the player are not touched",
      "\"Player group\"|true|true|iron-plate/5:planet:-;-|true|true|copper-plate/9:planet:-", c.player)
    check(what .. "no service group is left in the list of the force", "0/Player group:1,Player renamed:1", c.groups)
    check(what .. "a hub full of sections keeps its sections and its broken roles, only its groups go", "100/<>|hold,req_fulgora",
      hubs.full.get_logistic_sections().sections_count .. "/<" .. service_roles(hubs.full) .. ">|" .. c.broken)
    check(what .. "a second cleanup changes nothing", "0/0/0/0/0/true", c.again)
    check(what .. "the migration after the cleanup rewrites no slot and switches the sections by their place",
      "0:0/1 hold|true|true|" .. HELD_MARKED .. ";1 req_fulgora|true|false|" .. FREIGHT_REQUEST, c.migrated)
    check(what .. "a second migration changes nothing", "true", c.twice)
  end
end

local function retry_case()
  local case = new_case("cleanup failure on one hub")
  local faulty, spare, witness = hub(case, "faulty"), hub(case, "spare"), hub(case, "witness")
  cell(case, nil)
  case.late = true
  case.at[FINISH_AT + 340] = function(c)
    local index = faulty.surface.platform.index
    remote.call(ADAPTER, "debug_v2_legacy", faulty, { FREIGHT })
    remote.call(ADAPTER, "debug_v2_legacy", spare, { FREIGHT })
    assert(witness.get_logistic_sections().add_section(SERVICE .. "p" .. index .. " f1 transport hold · Freight"))
    remote.call(ADAPTER, "debug_cleanup_fault", faulty.unit_number)
    c.failed = cleanup_brief(remote.call(ADAPTER, "debug_cleanup_run"))
    c.faulty = state_line(faulty, index)
    c.spare = state_line(spare, spare.surface.platform.index)
    c.witness = state_line(witness, -1)
    c.service = force_groups(c.force).service .. "/" .. tostring(remote.call(ADAPTER, "debug_cleanup_pending"))
    if not options.negative then remote.call(ADAPTER, "debug_cleanup_fault", -1) end
    c.retried = cleanup_brief(remote.call(ADAPTER, "debug_first_tick")
      or { unlinked = 0, removed = 0, groups = 0, left = 0, failed = 0 })
    c.repaired = state_line(faulty, index)
    c.released = state_line(witness, -1)
    c.after = force_groups(c.force).service .. "/" .. tostring(remote.call(ADAPTER, "debug_cleanup_pending"))
    c.again = cleanup_brief(remote.call(ADAPTER, "debug_cleanup_run"))
    probe("C3", { "failed=" .. c.failed, "faulty={" .. c.faulty .. "}", "spare={" .. c.spare .. "}", "witness={" .. c.witness .. "}",
      "service=" .. c.service, "retried=" .. c.retried, "repaired={" .. c.repaired .. "}", "released={" .. c.released .. "}",
      "after=" .. c.after, "again=" .. c.again })
  end
  case.verify = function(c)
    local what = c.name .. ": "
    local own = "1 hold|true|true|" .. HELD_MARKED .. ";1 req_fulgora|true|true|" .. FREIGHT_REQUEST
    check(what .. "the cleanup of the failing hub is abandoned, the other hubs are cleaned and the failure is counted", "2/0/2/0/1", c.failed)
    check(what .. "the sections of the failing hub keep their service names", NAMED_HELD .. ";" .. NAMED_REQUEST, c.faulty)
    check(what .. "the hub without the failure is cleaned", own, c.spare)
    check(what .. "the service groups of the failing hub wait with their foreign member", NAMED_HELD, c.witness)
    check(what .. "two service groups are left and the save keeps the flag for a retry", "2/true", c.service)
    check(what .. "the first tick repeats the cleanup of the hub that failed", "2/0/2/0/0", c.retried)
    check(what .. "the first tick repairs the hub and keeps its Fulgora request inactive above Nauvis",
      "1 hold|true|true|" .. HELD_MARKED .. ";1 req_fulgora|true|false|" .. FREIGHT_REQUEST, c.repaired)
    check(what .. "the repeated cleanup releases the foreign member of the waiting group", "-|true|true|iron-plate/0:all:-", c.released)
    check(what .. "no service group is left and the flag is cleared", "0/false", c.after)
    check(what .. "a cleanup after the retry changes nothing", "0/0/0/0/0", c.again)
  end
end

local function odd_case()
  local case = new_case("service name that does not parse is left alone")
  case.service_left = 2
  local odd, real = hub(case, "odd"), hub(case, "real")
  cell(case, nil)
  local function sections()
    return state_line(odd, odd.surface.platform.index) .. "|" .. state_line(case.pad, -1)
  end
  local function groups()
    local parts = {}
    for _, name in pairs(case.force.get_logistic_groups()) do
      parts[#parts + 1] = quoted(name) .. ":" .. #case.force.get_logistic_group(name).members
    end
    table.sort(parts)
    return table.concat(parts, ",")
  end
  local function odd_groups()
    local parts = {}
    for _, name in ipairs({ ODD_NAME, UNKNOWN_KIND }) do
      local group = case.force.get_logistic_group(name)
      parts[#parts + 1] = quoted(name) .. ":" .. (group and #group.members or "gone")
    end
    return table.concat(parts, ",")
  end
  case.late = true
  case.at[FINISH_AT + 345] = function(c)
    local first = assert(odd.get_logistic_sections().add_section(ODD_NAME))
    first.set_slot(1, { value = item_value(COPPER), min = 3 })
    first.active = false
    local unknown = assert(odd.get_logistic_sections().add_section(UNKNOWN_KIND))
    unknown.set_slot(1, { value = item_value(IRON), min = 5 })
    local member = assert(case.pad.get_logistic_sections().add_section(ODD_NAME))
    member.active = false
    remote.call(ADAPTER, "debug_v2_legacy", real, { FREIGHT })
    local function phase()
      return foreign_line(first) .. "/" .. tostring(first.active) .. "|" .. foreign_line(unknown) .. "/" .. tostring(unknown.active)
        .. "|" .. foreign_line(member) .. "/" .. tostring(member.active) .. "|" .. odd_groups()
    end
    c.sections = sections()
    c.alone = phase()
    if options.negative then first.group = "" end
    local count = remote.call(ADAPTER, "debug_cleanup_run")
    c.summary = cleanup_brief(count)
    c.after = sections()
    c.groups = groups()
    remote.call(ADAPTER, "debug_migrate")
    c.migrated = sections()
    remote.call(ADAPTER, "set_enabled", false)
    c.off = phase()
    remote.call(ADAPTER, "set_enabled", true)
    c.on = phase()
    probe("C5", { "summary=" .. c.summary, "sections={" .. c.sections .. "}", "after={" .. c.after .. "}", "groups=" .. c.groups,
      "migrated={" .. c.migrated .. "}", "alone=" .. c.alone, "off=" .. c.off, "on=" .. c.on })
  end
  case.verify = function(c)
    local what = c.name .. ": "
    check(what .. "the sections of a service name that does not parse keep their group, filters and active flags",
      "\"⚙ Orbital Logistics — v2 leftover\"|true|false|copper-plate/3:planet:-;"
        .. "\"⚙ Orbital Logistics — v2 p# f9 unknown req · x\"|true|true|iron-plate/5:planet:-"
        .. "|\"⚙ Orbital Logistics — v2 leftover\"|true|false|copper-plate/3:planet:-;-|true|true|", c.sections)
    check(what .. "the cleanup leaves them alone", c.sections, c.after)
    check(what .. "their groups stay in the list of the force with their members",
      "\"⚙ Orbital Logistics — v2 leftover\":2,\"⚙ Orbital Logistics — v2 p3 f9 unknown req · x\":1", c.groups)
    check(what .. "the cleanup counts the names it left and still cleans the real service sections", "2/0/2/2/0", c.summary)
    check(what .. "the migration leaves them alone too", c.sections, c.migrated)
    check(what .. "switching the setting off leaves them alone too, sections and groups alike", c.alone, c.off)
    check(what .. "and so does switching it back on", c.alone, c.on)
  end
end

local function disabled_case()
  local case = new_case("cleanup with the setting off")
  local subject = hub(case, "off")
  cell(case, nil)
  case.late = true
  case.at[FINISH_AT + 360] = function(c)
    if not options.negative then remote.call(ADAPTER, "set_enabled", false) end
    remote.call(ADAPTER, "debug_v2_legacy", subject, { FREIGHT })
    c.seeded = state_line(subject, subject.surface.platform.index) .. "/" .. force_groups(c.force).service
    remote.call(ADAPTER, "debug_migrate")
    c.migrated = state_line(subject, subject.surface.platform.index) .. "/" .. force_groups(c.force).service .. "/"
      .. tostring(subject.providing_to_other_platforms)
    local state = helpers.json_to_table(remote.call(ADAPTER, "debug_v2"))
    c.registry = #state.v2[tostring(subject.surface.platform.index)].filters
    remote.call(ADAPTER, "set_enabled", true)
    c.enabled = section_state(subject) .. "/" .. force_groups(c.force).service .. "/" .. tostring(subject.providing_to_other_platforms)
    probe("C4", { "seeded={" .. c.seeded .. "}", "migrated={" .. c.migrated .. "}", "registry=" .. c.registry, "enabled=" .. c.enabled })
  end
  case.verify = function(c)
    local what = c.name .. ": "
    check(what .. "the named sections are seeded while the setting is off", NAMED_HELD .. ";" .. NAMED_REQUEST .. "/2", c.seeded)
    check(what .. "the cleanup of a disabled mod takes the sections and the service groups and leaves the hub flag alone",
      "/0/false", c.migrated)
    check(what .. "the registry of the assignments is kept", 1, c.registry)
    check(what .. "enabling the mod writes the sections again without names or service groups",
      "hold=true,req_fulgora=false/0/false", c.enabled)
  end
end

local function silo_load(silo, quality)
  local inventory = silo.get_inventory(defines.inventory.rocket_silo_rocket)
  local point = silo.get_logistic_point(defines.logistic_member_index.rocket_silo_requester)
  return inventory and inventory.get_item_count{name = IRON, quality = quality} or 0,
    contents_count(point.targeted_items_deliver, IRON, quality)
end

local function silo_first_case(name, supply_after_launch)
  local case = new_case(name)
  local reserve, neighbour, supplier = hub(case, "reserve"), hub(case, "neighbour"), hub(case, "supplier")
  local quota = 50
  for _, receiver in ipairs({reserve, neighbour}) do
    assign(case, receiver, {kind = "reserve", source = "any", from = {"nauvis"}, items = {{IRON, quota}}})
  end
  assign(case, supplier, {kind = "transport", source = "platforms", from = {"fulgora"}, to = {"nauvis"}, items = {{IRON, quota}}})
  local target, other = reserve, neighbour
  if options.negative then target, other = neighbour, reserve end
  seed(case, other, IRON, quota)
  local silo = cell(case, 1)[1]
  local role = case.roles[target.unit_number]
  local id = case.filters[role]

  local function snapshot(phase)
    local stored, on_the_way = remote.call(ADAPTER, "debug_slot_stock", target, id, IRON .. "|normal")
    local section = service_section(target, id, "req_nauvis")
    local request = section and section.active and request_text(section.get_slot(2)) or "inactive or missing"
    if request ~= IRON .. "/" .. quota .. ":planet:nauvis" then case.bad_request = phase .. ": " .. request end
    probe(name .. " " .. phase, {"tick=" .. age, "target=" .. role, "staged_at_acceptance=" .. tostring(case.staged),
      "can_leave=" .. tostring(target.surface.platform.can_leave_current_location()),
      "other_can_leave=" .. tostring(other.surface.platform.can_leave_current_location()),
      "launched=" .. case.launched, "hub=" .. count(target), "targeted=" .. incoming(target),
      "slot=" .. stored .. "/" .. on_the_way, "request=" .. request})
    return on_the_way
  end

  local function supply()
    case.available, case.launches_at_supply = age, case.launches
    local removed = inventory(other).remove{name = IRON, quality = "normal", count = quota}
    assert(removed == quota, "The other reserve did not keep its starting stock")
    case.introduced = case.introduced - removed
    seed(case, supplier, IRON, 2 * quota)
    case.at[age + 120] = function() snapshot("supplier+120") end
  end

  local function wait_for_load()
    if case.launches > 0 then return end
    if silo.transitional_request_target == target.surface.platform then
      local staged, robots = silo_load(silo, "normal")
      case.staged = staged
      if case.staged >= quota then
        case.accepted = age
        check(name .. ": the target slot counts staging iron and assigned robots before the supplier is available",
          case.staged + robots, snapshot("loading"))
        if not supply_after_launch then case.at[age + 1] = supply end
        return
      end
    end
    if age < FINISH_AT then case.at[age + 5] = wait_for_load end
  end
  case.at[1] = wait_for_load
  case.on_launch = function()
    case.ordered = age
    case.at[age + 1] = function()
      case.at_launch = snapshot("launch+1")
      if supply_after_launch then supply() end
    end
  end
  case.verify = function(c)
    local what = c.name .. ": "
    local settled = snapshot("settled")
    probe(name .. " supplier", {"available=" .. tostring(c.available), "ordered=" .. tostring(c.ordered),
      "supplier=" .. count(supplier), "reserve=" .. count(reserve), "neighbour=" .. count(neighbour)})
    check(what .. "the silo already held the shortage for its target when the supplier became available", true,
      c.accepted ~= nil and c.available ~= nil and c.accepted < c.available)
    check(what .. "rocket orders when the supplier became available", supply_after_launch and 1 or 0, c.launches_at_supply)
    check(what .. "the active planetary request kept its item, minimum and import planet", "", c.bad_request or "")
    check(what .. "one automatic rocket launched with enough real iron", true, c.launches == 1 and c.launched >= quota)
    if c.ordered then
      check(what .. "the target slot counts the actual rocket payload once just after launch", c.launched, c.at_launch)
      check(what .. "the reserve received exactly the physical rocket payload", c.launched, count(reserve))
    end
    check(what .. "no duplicate pod for the reserve already supplied by the rocket", 0, route_amount(c, "supplier", "reserve"))
    check(what .. "the neighbour with the same shortage got exactly one pod", "1/" .. quota,
      string.format("%d/%d", pods_to(c, "neighbour")))
    check(what .. "the neighbour received its quota and the supplier kept the other half", quota .. "/" .. quota,
      count(neighbour) .. "/" .. count(supplier))
    check(what .. "the target slot cleared after delivery", 0, settled)
  end
end

local function ordinary_rocket_case()
  local case = new_case("two ordinary planet requests beside platform-only assignments")
  local targets, requests, qualities = {}, {}, {"normal", "rare"}
  for index, quality in ipairs(qualities) do
    local receiver = hub(case, quality)
    targets[index] = receiver
    assign(case, receiver, {kind = "reserve", source = "platforms", items = {{IRON, 50}, {IRON, 50, "rare"}}})
    local request = assert(receiver.get_logistic_sections().add_section())
    request.set_slot(1, {value = {type = "item", name = IRON, quality = quality, comparator = "="},
      min = 50, request_from = "planet", import_from = "nauvis"})
    requests[index] = request
  end
  local silos, provider = cell(case, 2)
  for index, quality in ipairs(qualities) do
    provider.set_infinity_container_filter(index, {name = IRON, quality = quality, count = 2000, mode = "exactly"})
  end
  local cancelled = options.negative and 2 or 1
  local function displayed(slot, status)
    if not (slot and slot.valid and status and status.valid) then return "missing widget" end
    local tooltip, caption = slot.tooltip, status.caption
    for pos, part in ipairs(tooltip) do
      if type(part) == "table" and part[1] == "entity-status.on-the-way" then
        local amount = tostring(tooltip[pos + 2]):match("%S+")
        return slot.style.name .. "/" .. amount .. "/" .. tostring(caption[#caption][2])
      end
    end
    return "missing tooltip line"
  end
  local function watch(c)
    local expected = {{0, 0}, {0, 0}}
    for _, silo in ipairs(silos) do
      local target = silo.transitional_request_target
      for index, hub in ipairs(targets) do
        if target == hub.surface.platform then
          for k, quality in ipairs(qualities) do
            local staged, robots = silo_load(silo, quality)
            expected[index][k] = expected[index][k] + staged + robots
          end
        end
      end
    end
    local both = expected[1][1] > 0 and expected[2][2] > 0
    if (not c.cancelled and both) or (c.cancelled and expected[cancelled][cancelled] == 0) then
      local actual = {}
      for index, hub in ipairs(targets) do
        for k, quality in ipairs(qualities) do
          local point = hub.get_logistic_point(defines.logistic_member_index.space_platform_hub_requester)
          local addressed = contents_count(point.targeted_items_deliver, IRON, quality)
          local _, due = remote.call(ADAPTER, "debug_slot_stock", hub, c.filters[qualities[index]], IRON .. "|" .. quality)
          actual[#actual + 1] = due
          check(c.name .. ": " .. (c.cancelled and "after cancellation" or "while loading") .. " " .. qualities[index] .. " hub/" .. quality,
            expected[index][k] + addressed, due)
        end
      end
      probe(c.name, {"tick=" .. age, "normal/rare per hub=" .. table.concat(actual, "/")})
      if c.cancelled then c.cleared = actual[1] == 0 and actual[4] > 0 return end
      c.cancelled = age
      local previous = player.force
      player.force = c.force
      remote.call(ADAPTER, "debug_modal_open", player.index)
      local slot, status = remote.call(ADAPTER, "debug_stock_widgets", player.index, targets[1].surface.platform.index, c.filters.normal)
      check(c.name .. ": the open slot outline, tooltip and assignment line show the early reservation",
        "yellow_slot_button/" .. actual[1] .. "/" .. actual[1], displayed(slot, status))
      requests[cancelled].active = false
      c.at[age + 64] = function()
        check(c.name .. ": the same open slot and line clear on the normal GUI refresh after cancellation",
          "red_slot_button/0/0", displayed(slot, status))
        remote.call(ADAPTER, "debug_modal_open", player.index, false)
        player.force = previous
      end
    end
    if age < 3000 then c.at[age + 5] = watch end
  end
  case.at[1] = watch
  case.verify = function(c)
    check(c.name .. ": both silos carried simultaneous orders and cancelling one removed only its reservation", true,
      c.cancelled ~= nil and c.cleared == true)
    check(c.name .. ": only the rare shipment arrived", true, c.launches == 1 and count(targets[1]) == 0
      and inventory(targets[2]).get_item_count{name = IRON, quality = "rare"} >= 50)
  end
end

local function slow_rocket(case, receiver, amount)
  local silos, provider, port = cell(case, 1)
  provider.set_infinity_container_filter(1, nil)
  local stock = provider.get_inventory(defines.inventory.chest)
  stock.clear()
  assert(stock.insert{name = IRON, count = amount} == amount)
  local robots = port.get_inventory(defines.inventory.roboport_robot)
  robots.clear()
  assert(robots.insert{name = "logistic-robot", count = 1} == 1)
  case.force.worker_robots_storage_bonus = 6
  case.force.worker_robots_speed_modifier = -0.5
  local section = assert(receiver.get_logistic_sections().add_section())
  section.set_slot(1, {value = item_value(IRON), min = 50, minimum_delivery_count = math.min(amount, 1000),
    request_from = "planet", import_from = "nauvis"})
  return silos[1], robots
end

local function last_slot_case()
  local c = new_case("one empty stack shared with a loading rocket")
  local receiver, donor = hub(c, "reserve"), hub(c, "supplier")
  local items = {{IRON, 50}, {IRON, 50, "rare"}, {COPPER, 50}}
  assign(c, receiver, {kind = "reserve", source = "platforms", items = items})
  assign(c, donor, {kind = "transport", source = "platforms", from = {"fulgora"}, to = {"nauvis"}, items = items})
  local silo = slow_rocket(c, receiver, 14)
  local dest, origin = inventory(receiver), inventory(donor)
  local function stock(inv)
    return table.concat({inv.get_item_count(IRON), inv.get_item_count{name = IRON, quality = "rare"}, inv.get_item_count(COPPER)}, "/")
  end
  local function watch()
    local staged, robots = silo_load(silo, "normal")
    if silo.transitional_request_target == receiver.surface.platform and staged > 0 and staged + robots == 14 then
      local stone = (dest.count_empty_stacks() - (options.negative and 0 or 1)) * prototypes.item.stone.stack_size
      assert(dest.insert{name = "stone", count = stone} == stone)
      seed(c, donor, IRON, 50)
      seed(c, donor, COPPER, 50)
      assert(origin.insert{name = IRON, quality = "rare", count = 50} == 50)
      local start = game.tick
      c.insertable = dest.get_insertable_count(IRON)
      local function first_send()
        local moved = 50 - origin.get_item_count(IRON)
        if moved > 0 then
          c.sent_at, c.first_amount = game.tick, moved
        elseif game.tick < start + 39 then
          c.at[age + 1] = first_send
        end
      end
      c.at[age + 1] = first_send
      c.at[age + 40] = function()
        c.remaining, c.aboard, c.ordered = stock(origin), count(receiver), c.launches
        probe(c.name, {"loading=" .. start, "sample=" .. game.tick, "insertable=" .. c.insertable,
          "first_send=" .. tostring(c.sent_at) .. "/" .. tostring(c.first_amount), "filterable=" .. tostring(dest.supports_filters()),
          "normal/rare/copper=" .. c.remaining, "on_hub=" .. c.aboard, "orders=" .. c.ordered})
        dest.remove{name = "stone", count = (4 - dest.count_empty_stacks()) * prototypes.item.stone.stack_size}
      end
      return
    end
    if age < 3000 then c.at[age + 2] = watch end
  end
  c.at[1] = watch
  c.verify = function()
    check(c.name .. ": while 14 normal plates are addressed, the single slot accepts only the 36 missing normal plates",
      "100/14/50/50/0/0", table.concat({c.insertable or -1, c.remaining or "-", c.aboard or -1, c.ordered or -1}, "/"))
    check(c.name .. ": the first dispatch before rocket launch moves the whole residual shortage", 36, c.first_amount or 0)
    check(c.name .. ": after more slots open all three pairs arrive at quota", "50/50/50", stock(dest))
  end
end

local function sail(platform, from, to, wait)
  local tiles = {}
  for x = -3, 3 do
    for y = 2, 13 do tiles[#tiles + 1] = {name = "space-platform-foundation", position = {x, y}} end
  end
  platform.surface.set_tiles(tiles)
  local motor = assert(platform.surface.create_entity{name = "thruster", position = {0, 10}, force = platform.force})
  for _, fluid in ipairs({"thruster-fuel", "thruster-oxidizer"}) do assert(motor.insert_fluid{name = fluid, amount = 1000} > 0) end
  platform.schedule = {current = 1, records = {
    {station = from, wait_conditions = {{type = "time", ticks = wait}}},
    {station = to, wait_conditions = {{type = "time", ticks = 36000}}},
  }}
  platform.get_schedule().go_to_station(1)
end

local function state_change_case()
  local c = new_case("automatic state changes beside a loading silo")
  local receiver = hub(c, "reserve")
  local destination = hub(c, "Vulcanus supplier", false, "vulcanus")
  local p = receiver.surface.platform
  assign(c, receiver, {kind = "reserve", source = "platforms", from = {"nauvis"}, items = {{IRON, 5000}}})
  local id = assign(c, receiver, {key = "destination", kind = "reserve", source = "any", from = {"nauvis", "vulcanus"}, items = {{COPPER, 50}}})
  assign(c, hub(c, "empty supplier"), {kind = "transport", from = {"fulgora"}, to = {"nauvis"}, items = {{IRON, 50}}})
  local depot_id = assign(c, destination, {kind = "depot", supply = "planet", proxy = true, from = {"vulcanus"}, items = {{COPPER, 50}}})
  seed(c, destination, COPPER, 50)
  local silo, robots = slow_rocket(c, receiver, 2000)
  local groups, first_events = {}, {{}, {}}
  for group = 1, 2 do
    for i = 1, 8 do
      local from = i <= 4 and "nauvis" or "vulcanus"
      local shuttle = hub(c, "shuttle " .. group .. "/" .. i, false, from)
      if i % 2 == 0 then
        assign(c, shuttle, {kind = "reserve", source = "planet", from = {"gleba"}, items = {{COPPER, 5}}})
      end
      groups[shuttle.surface.platform.index] = group
      sail(shuttle.surface.platform, from, from == "nauvis" and "vulcanus" or "nauvis",
        group == 1 and 1450 or 1500 + i - 1)
    end
  end
  sail(p, "nauvis", "vulcanus", 1700)
  c.on_state = function(platform)
    local group = groups[platform.index]
    if group and c.watching then
      local events = first_events[group]
      if not events[platform.index] then
        events[platform.index] = game.tick
        if options.negative then pass() end
      end
    elseif platform == p then
      local place = p.space_location
      if not place and p.space_connection and c.in_flight == nil then
        c.departure_tick = game.tick
        c.in_flight = not service_section(receiver, id, "req_nauvis").active and service_section(receiver, id, "hold").active
      elseif place and place.name == "vulcanus" and c.arrived == nil then
        c.arrival_tick = game.tick
        c.arrived = service_section(receiver, id, "req_vulcanus").active and not service_section(receiver, id, "hold").active
        c.protected = service_section(destination, depot_id, "hold").active
      end
    end
  end
  c.at[1400] = function()
    c.loading_before = silo.transitional_request_target == p
    c.at_source = service_section(receiver, id, "req_nauvis").active and not service_section(receiver, id, "hold").active
    c.depot_open = not service_section(destination, depot_id, "hold").active
    c.watching = true
    remote.call(ADAPTER, "debug_loading_scans", c.force.name, "nauvis")
  end
  c.at[1550] = function()
    c.watching = false
    local scans = remote.call(ADAPTER, "debug_loading_scans")
    local total, extra = 0, 0
    for tick, n in pairs(scans) do
      total = total + n
      extra = extra + math.max(0, n - (tick % 10 == 0 and 1 or 0))
    end
    for group, events in ipairs(first_events) do
      local ticks = {}
      for _, tick in pairs(events) do ticks[#ticks + 1] = tick end
      table.sort(ticks)
      local observed, samples = #ticks == 8, {}
      for i, tick in ipairs(ticks) do
        observed = observed and tick == ticks[1] + (group == 1 and 0 or i - 1)
        samples[i] = tick .. ":" .. (scans[tick] or 0)
      end
      check(c.name .. ": eight automatic first transitions in " .. (group == 1 and "one tick" or "eight consecutive ticks"), true, observed)
      probe(c.name, {"group=" .. group, "tick:searches=" .. table.concat(samples, ","), "total=" .. total, "extra=" .. extra})
    end
    check(c.name .. ": the busy orbit was surveyed on the dispatcher cadence only", true,
      c.loading_before and silo.transitional_request_target == p and total > 0 and extra == 0)
    robots.insert{name = "logistic-robot", count = 49}
    c.force.worker_robots_speed_modifier = 8
  end
  local function finish_flight()
    if p.space_connection then
      p.distance = p.space_connection.to.name == "vulcanus" and 0.9999 or 0.0001
      p.speed = 100
    elseif p.space_location and p.space_location.name == "vulcanus" then
      return
    end
    if age < 9000 then c.at[age + 10] = finish_flight end
  end
  c.at[1710] = finish_flight
  c.verify = function()
    probe(c.name .. " receiver", {"departure=" .. tostring(c.departure_tick), "arrival=" .. tostring(c.arrival_tick),
      "iron=" .. count(receiver), "copper=" .. count(receiver, COPPER)})
    check(c.name .. ": the receiver switched its request and protection on departure and arrival", true,
      c.at_source == true and c.in_flight == true and c.arrived == true)
    check(c.name .. ": the open proxy depot protected the arriving collector before the next dispatch",
      true, c.depot_open == true and c.protected == true)
    check(c.name .. ": the receiver got its real rocket and was supplied on its new orbit", "1000/50/0",
      count(receiver) .. "/" .. count(receiver, COPPER) .. "/" .. count(destination, COPPER))
  end
end

local quota_cases = {}

function quota_cases.repeated_edits(c)
  local group_name, idle_name = "Queued rare copper", "Stationary rare copper"
  local label = "repeated group edits beside a proxy: "
  local workers = {}
  local group, requests, proxy, collector, normal_hold, rare_hold, mixed_hold, edit
  local seen, opened, posted, first_sweep = {}, false, false, nil
  local last_minimum, largest_slice = {}, 0
  local minimum, edits = 40, 100
  local function value(quality)
    return {type = "item", name = COPPER, quality = quality, comparator = "="}
  end
  local function lock(entity, id)
    local section = id and service_section(entity, id, "hold")
    if not section then return "missing" end
    return section.active and "on" or "off"
  end
  local function add_worker(i)
    local station = hub(c, "queued " .. i)
    local id = assign(c, station, {kind = "reserve", from = {"nauvis"}, source = "any", items = {}})
    local name = options.negative and i == 17 and idle_name or group_name
    remote.call(ADAPTER, "debug_group", player.index, station.surface.platform.index, id, 1, name, false)
    workers[i] = station
  end
  c.at[5800] = function()
    c.track_rare_copper = true
    local previous = player.force
    local sections = c.pad.get_logistic_sections()
    group = assert(sections.add_section(group_name))
    group.active = false
    group.set_slot(1, {value = value("rare"), min = minimum})
    if options.negative then
      local idle = assert(sections.add_section(idle_name))
      idle.active = false
      idle.set_slot(1, {value = value("rare"), min = minimum})
    end
    requests = assert(sections.add_section())
    for i = 1, 17 do add_worker(i) end
    proxy = hub(c, "queue proxy")
    normal_hold = assign(c, proxy, {key = "normal buffer", kind = "depot", supply = "planet", proxy = true,
      from = {"nauvis"}, items = {{COPPER, 120}}})
    rare_hold = assign(c, proxy, {key = "rare buffer", kind = "depot", supply = "planet", proxy = true,
      from = {"nauvis"}, items = {{COPPER, 6, "rare"}}})
    collector = hub(c, "normal copper collector")
    assign(c, collector, {key = "collector A", kind = "reserve", source = "platforms", from = {"nauvis"}, items = {}})
    patch(c, collector, "collector A", {blocks = {
      {active = true, items = {{name = COPPER, min = 60}}}, {active = true, items = {{name = COPPER, min = 40}}},
    }})
    assign(c, collector, {key = "collector B", kind = "reserve", source = "platforms", from = {"nauvis"}, items = {{COPPER, 20}}})
    local dest = inventory(collector)
    assert(dest.insert{name = "steel-plate", count = 4} == 4)
    local stone = dest.count_empty_stacks() * prototypes.item.stone.stack_size
    assert(dest.insert{name = "stone", count = stone} == stone)
    assert(inventory(proxy).insert{name = COPPER, count = 120} == 120)
    player.force = previous
  end
  c.at[6200] = function()
    check(label .. "both qualities are initially wanted and held for their collectors", "on/on", lock(proxy, normal_hold) .. "/" .. lock(proxy, rare_hold))
    local previous = player.force
    mixed_hold = assign(c, collector, {key = "steel proxy", kind = "depot", supply = "planet", proxy = true,
      from = {"nauvis"}, items = {{"steel-plate", 4}}})
    player.force = previous
    requests.set_slot(1, {value = value("normal"), min = 8})
    requests.set_slot(2, {value = value("rare"), min = 6})
  end
  c.at[6550] = function()
    local dest = inventory(collector)
    check(label .. "an unrelated steel proxy on the full collector does not remove its 120-plate copper demand",
      "on/off/0/120/0/0", lock(proxy, normal_hold) .. "/" .. lock(collector, mixed_hold) .. "/" .. dest.get_insertable_count(COPPER)
        .. "/" .. count(proxy, COPPER) .. "/" .. count(collector, COPPER) .. "/" .. count(c.pad, COPPER))
    if not options.negative then
      local stone = 2 * prototypes.item.stone.stack_size
      assert(dest.remove{name = "stone", count = stone} == stone)
    end
  end
  c.at[8100] = function()
    local normal_pods, delivered = 0, 0
    for _, route in ipairs(c.routes) do
      if route.source == "queue proxy" and route.destination == "normal copper collector" and route.copper > 0 then
        normal_pods, delivered = normal_pods + 1, delivered + route.copper
      end
    end
    check(label .. "one physical pod covers the mixed collector's 60+40+20 quota", "1/120", normal_pods .. "/" .. delivered)
    check(label .. "once space opens the mixed hub receives its full normal quota and its steel remains independent",
      "120/4/0/0", count(collector, COPPER) .. "/" .. count(collector, "steel-plate") .. "/" .. count(proxy, COPPER) .. "/" .. count(c.pad, COPPER))
    check(label .. "with all updates settled the satisfied normal pair opens while the rare pair stays held",
      "off/on", lock(proxy, normal_hold) .. "/" .. lock(proxy, rare_hold))
    assert(inventory(proxy).insert{name = COPPER, count = 8} == 8)
    assert(inventory(proxy).insert{name = COPPER, quality = "rare", count = 6} == 6)
    edit = 0
    local began = age
    local function revise()
      local visited, stale, changed = 0, 0, 0
      for i, station in ipairs(workers) do
        local active, physical = request_minimum(station, COPPER, "rare", "nauvis")
        if last_minimum[i] and physical ~= last_minimum[i] then changed = changed + 1 end
        last_minimum[i] = physical
        if active == physical and physical > minimum then seen[i] = true end
        if seen[i] then visited = visited + 1 end
        if physical ~= minimum + edit then stale = stale + 1 end
      end
      largest_slice = math.max(largest_slice, changed)
      if visited == #workers and not first_sweep then first_sweep = edit end
      if stale > 0 and edit > 0 then
        if lock(proxy, normal_hold) == "off" and lock(proxy, rare_hold) == "on" then opened = true end
        for _, route in ipairs(c.routes) do
          if route.tick >= began and route.source == "queue proxy" and route.destination == "planet" and route.copper == 8 then posted = true end
        end
      end
      if edit == edits then return end
      edit = edit + 1
      group.set_slot(1, {value = value("rare"), min = minimum + edit})
      c.at[age + 10] = revise
    end
    revise()
  end
  c.at[10800] = function()
    local final, rare = 0, 0
    for _, station in ipairs(workers) do
      local active, physical = request_minimum(station, COPPER, "rare", "nauvis")
      if active == minimum + edits and physical == active then final = final + 1 end
      rare = rare + count(station, COPPER, "rare")
    end
    check(label .. "every hub advances while the group is still being edited once per slice", true, first_sweep ~= nil and first_sweep < edits)
    check(label .. "each ten-tick sample of the broad native edits changes at most eight real hub minima",
      true, largest_slice > 0 and largest_slice <= 8)
    check(label .. "all hubs converge to the last native value after edits stop", #workers, final)
    check(label .. "the already open normal pair can serve the pad during repeated edits to the rare pair", true, opened)
    check(label .. "normal cargo leaves for the pad before the repeated native edits drain", true, posted)
    check(label .. "the pad gets eight normal and no rare copper", "8/0", count(c.pad, COPPER) .. "/" .. count(c.pad, COPPER, "rare"))
    check(label .. "rare cargo reaches collectors instead of the pad; the mixed hub keeps its normal quota",
      "6/120/0/0", rare .. "/" .. count(collector, COPPER) .. "/" .. count(proxy, COPPER) .. "/" .. count(proxy, COPPER, "rare"))
    probe("repeated group edits", {"first full sweep at edit=" .. tostring(first_sweep), "largest slice=" .. largest_slice, "settled hubs=" .. final,
      "independent lock=" .. tostring(opened), "pad departure during edits=" .. tostring(posted)})
  end
end

function quota_cases.incompatible()
  local c = new_case("incompatible assignments on one hub")
  local subject = hub(c, "reserve")
  local index = subject.surface.platform.index
  cell(c, nil)
  local group = "Import from Fulgora"
  local member = assert(c.pad.get_logistic_sections().add_section(group))
  member.active = false
  member.set_slot(1, {value = item_value(COPPER), min = 100})
  local first = assign(c, subject, {key = "first", kind = "reserve", source = "any", from = {"nauvis"}, items = {{IRON, 100}}})
  local second = assign(c, subject, {key = "second", kind = "reserve", source = "any",
    from = {options.negative and "nauvis" or "fulgora"}, items = {}})
  remote.call(ADAPTER, "debug_group", player.index, index, second, 1, group, false)
  assign(c, subject, {key = "third", kind = "reserve", source = "any", from = {"nauvis"}, items = {{IRON, 20}}})
  local editor = hub(c, "remote editor")
  local editor_index = editor.surface.platform.index
  local linked = assign(c, editor, {kind = "reserve", source = "any", from = {"fulgora"}, items = {}})
  remote.call(ADAPTER, "debug_group", player.index, editor_index, linked, 1, group, false)
  local function minima(item)
    local _, nauvis = request_minimum(subject, item, "normal", "nauvis")
    local _, fulgora = request_minimum(subject, item, "normal", "fulgora")
    return nauvis .. "/" .. fulgora
  end
  local function board(id, items)
    remote.call(ADAPTER, "debug_board_set", player.index, index, id, 1, items)
  end
  local function notice(id)
    local notices = helpers.json_to_table(remote.call(ADAPTER, "debug_notices"))[c.force.name] or {}
    local on_hub = notices[index] or notices[tostring(index)] or {}
    local current = on_hub[id] or on_hub[tostring(id)]
    return current and (current.item .. "/" .. current.other) or "-"
  end
  c.at[1000] = function()
    local previous = player.force
    player.force = c.force
    board(second, {{name = COPPER, min = 100}, {name = IRON, min = 50}})
    check(c.name .. ": a later incompatible assignment cannot pick the earlier owners' iron", "120/0", minima(IRON))
    check(c.name .. ": the notice on the later assignment names its pair and owner", IRON .. "|normal/" .. first, notice(second))
    board(first, {{name = IRON, min = 100}, {name = COPPER, min = 50}})
    check(c.name .. ": an earlier assignment cannot pick the later one's copper", "0/100", minima(COPPER))
    check(c.name .. ": the notice on the earlier assignment names its pair and owner", COPPER .. "|normal/" .. second, notice(first))
    player.force = previous
  end
  c.at[2000] = function()
    local previous = player.force
    player.force = c.force
    if options.negative then
      board(first, {{name = IRON, min = 100}})
      member.clear_slot(2)
      patch(c, subject, "second", {from = {"fulgora"}})
    end
    member.set_slot(2, {value = item_value(IRON), min = 50})
    player.force = previous
  end
  c.at[3000] = function()
    check(c.name .. ": the external edit remains in the player's group", 50, member.get_slot(2).min)
    check(c.name .. ": the first and third contributions sum while the middle ID is suppressed", "120/0", minima(IRON))
    check(c.name .. ": the linked assignment keeps its independent copper", "0/100", minima(COPPER))
  end
  c.at[4000] = function()
    if not options.negative then
      local previous = player.force
      player.force = c.force
      board(first, {})
      player.force = previous
    end
  end
  c.at[4900] = function()
    check(c.name .. ": releasing the earliest ID promotes the previously suppressed linked group", "0/50", minima(IRON))
    check(c.name .. ": the empty assignment leaves no service section", "", assignment_slots(subject, first))
    member.clear_slot(2)
  end
  c.at[5100] = function()
    check(c.name .. ": clearing the group's iron restores the third assignment without another edit", "20/0", minima(IRON))
    check(c.name .. ": clearing iron never clears the group's copper", "0/100", minima(COPPER))
  end
  local rare_board = {{name = COPPER, min = 100, pos = 1}, {name = IRON, quality = "rare", min = 7, pos = 2}}
  local added = {rare_board[1], rare_board[2], {name = IRON, min = 50, pos = 3}}
  local function remote_board(items)
    local previous = player.force
    player.force = c.force
    remote.call(ADAPTER, "debug_board_set", player.index, editor_index, linked, 1, items)
    player.force = previous
  end
  local function pair_on_both(quality)
    local _, near = request_minimum(editor, IRON, quality, "fulgora")
    local _, far = request_minimum(subject, IRON, quality, "fulgora")
    return near .. "/" .. far
  end
  c.at[5200] = function() remote_board(rare_board) end
  c.at[5300] = function()
    check(c.name .. ": an eligible rare group pick on another hub reaches both hubs", "7/7", pair_on_both("rare"))
    if options.negative then member.set_slot(3, {value = item_value(IRON), min = 50})
    else remote_board(added) end
  end
  c.at[5450] = function()
    check(c.name .. ": a manual edit that conflicts only on a different hub leaves the native group intact",
      "1=copper-plate/100,2=iron-plate/7", filters_text(member))
    check(c.name .. ": refusal leaves both physical normal requests untouched", "0/0", pair_on_both("normal"))
    check(c.name .. ": refusal preserves the eligible quality on both hubs", "7/7", pair_on_both("rare"))
    if member.get_slot(3) then member.clear_slot(3) end
    local previous = player.force
    player.force = c.force
    remote.call(ADAPTER, "debug_group", player.index, index, second, 1, "", false)
    player.force = previous
    remote_board(added)
  end
  c.verify = function()
    check(c.name .. ": the same manual edit succeeds after the conflicting remote link is removed",
      "50/0", pair_on_both("normal"))
    local accepted = member.get_slot(3)
    check(c.name .. ": the native group contains the accepted slot while the detached hub keeps its saved quality",
      "50/7/7", tostring(accepted and accepted.min or "-") .. "/" .. pair_on_both("rare"))
  end
  quota_cases.repeated_edits(c)
end

function quota_cases.compatible()
  local c = new_case("compatible reserve quotas on one hub")
  local reserve, advance, freight = hub(c, "reserve"), hub(c, "advance"), hub(c, "freight")
  local index = reserve.surface.platform.index
  local group = "Reserve supplement"
  local native = assert(advance.get_logistic_sections().add_section(group))
  native.active = false
  native.set_slot(1, {value = item_value(IRON), min = 40})
  local a = assign(c, reserve, {key = "A", kind = "reserve", source = "any", from = {"nauvis"}, items = {{IRON, 60}}})
  local function blocks(enabled)
    return {{active = true, items = {{name = IRON, min = 60}}}, {active = enabled, group = group}}
  end
  patch(c, reserve, "A", {blocks = blocks(true)})
  local b = assign(c, reserve, {key = "B", kind = "reserve", source = "any", from = {"nauvis"}, items = {}})
  local part = options.negative and 19 or 20
  remote.call(ADAPTER, "debug_board_set", player.index, index, b, 1,
    {{name = IRON, min = part}, {name = IRON, quality = "rare", min = 11}})
  remote.call(ADAPTER, "debug_board_set", player.index, index, b, 1,
    {{name = IRON, min = part}, {name = IRON, quality = "rare", min = 11},
      {name = IRON, quality = options.negative and "epic" or "normal", min = 70}})
  check(c.name .. ": a duplicate cannot occupy two slots of the same editor block",
    "-|true|false|iron-plate|normal@1/20,iron-plate|rare@2/11", block_state(reserve, b))
  for _, entity in ipairs({advance, freight}) do
    assign(c, entity, {kind = "transport", source = "platforms", from = {"fulgora"}, to = {"aquilo"}, sink = "platforms",
      items = {{IRON, 200}, {IRON, 20, "rare"}}})
  end
  seed(c, reserve, IRON, 50)
  seed(c, advance, IRON, 30)
  seed(c, freight, IRON, 200)
  assert(inventory(reserve).insert{name = IRON, quality = "rare", count = 4} == 4)
  assert(inventory(freight).insert{name = IRON, quality = "rare", count = 20} == 20)
  c.track_rare = 24
  local function at(tick, action)
    c.at[tick] = function()
      local previous = player.force
      player.force = c.force
      action()
      player.force = previous
    end
  end
  local function move(destination, amount, quality)
    if amount <= 0 then return end
    local stack = {name = IRON, quality = quality or "normal", count = amount}
    stack.count = inventory(reserve).remove(stack)
    if stack.count > 0 then assert(inventory(destination).insert(stack) == stack.count, "Returned stock did not fit") end
  end
  local function quotas(label, normal, rare)
    for quality, want in pairs({normal = normal, rare = rare}) do
      local active, prepared = request_minimum(reserve, IRON, quality, "nauvis")
      check(c.name .. ": " .. label .. " active and prepared " .. quality .. " minimum on the real hub",
        want .. "/" .. want, active .. "/" .. prepared)
    end
  end
  local function stock(entity)
    return count(entity) .. "/" .. count(entity, IRON, "rare")
  end
  local function physical_slots()
    local parts, sections = {}, reserve.get_logistic_sections()
    for index = 1, sections.sections_count do
      local section = sections.get_section(index)
      if section.is_manual then
        parts[#parts + 1] = index .. ":" .. section.group .. "/" .. tostring(section.active) .. "/" .. section.multiplier
        for position = 1, section.filters_count do
          parts[#parts + 1] = position .. "=" .. slot_detail(section.get_slot(position))
        end
      end
    end
    return table.concat(parts, ";")
  end
  local function manifest(first)
    local routes = {}
    for i = first, #c.routes do
      local route = c.routes[i]
      routes[#routes + 1] = route.source .. ">" .. route.destination .. ":" .. route.iron .. "/" .. route.rare_iron
    end
    table.sort(routes)
    return table.concat(routes, ",")
  end
  local function delivery_round(start, stop, label)
    local first, supplied, in_flight
    local function watch()
      if not supplied and count(reserve) == 50 and incoming(reserve) == 30 then
        supplied = true
        local previous = player.force
        patch(c, freight, nil, {to = {"nauvis"}})
        player.force = previous
      elseif supplied and count(reserve) == 50 and count(freight) == 160 and incoming(reserve) == 70 then
        in_flight = true
        return
      end
      if age + 1 < stop then c.at[age + 1] = watch end
    end
    at(start, function()
      patch(c, freight, nil, {to = {"aquilo"}})
      move(advance, 30 - count(advance))
      move(freight, 200 - count(freight))
      move(freight, 20 - count(freight, IRON, "rare"), "rare")
      check(c.name .. ": " .. label .. " starts with the same physical supply, receiver and empty reservation",
        "30/0,200/20,50/4,0", stock(advance) .. "," .. stock(freight) .. "," .. stock(reserve) .. "," .. incoming(reserve))
      quotas(label, 120, 11)
      first = #c.routes + 1
      patch(c, advance, nil, {to = {"nauvis"}})
      c.at[age + 1] = watch
    end)
    at(stop, function()
      check(c.name .. ": " .. label .. " opens the second supplier with 50 aboard and 30 addressed", true, supplied == true)
      check(c.name .. ": " .. label .. " sends the remaining 40 before the advance lands", true, in_flight == true)
      check(c.name .. ": " .. label .. " physical pod manifest by origin, destination and quality",
        "advance>reserve:30/0,freight>reserve:0/7,freight>reserve:40/0", manifest(first))
      check(c.name .. ": " .. label .. " retains all surplus on the supplier and clears the reservation",
        "0/0,160/13,120/11,0", stock(advance) .. "," .. stock(freight) .. "," .. stock(reserve) .. "," .. incoming(reserve))
    end)
  end
  delivery_round(1200, 3300, "original order")
  local original_slots, launches
  at(3501, function()
    original_slots, launches = physical_slots(), #c.routes
    reorder_watch = {hub = reserve, writes = 0}
    remote.call(ADAPTER, "persistence_reorder", player.index, index)
    local order = remote.call(ADAPTER, "debug_reorder_orders", player.index, index, a)
    check(c.name .. ": both editor lists really moved", "2,1/2,1", order.assignments .. "/" .. order.blocks)
    if options.negative then native.set_slot(1, {value = item_value(IRON), min = 41}) end
  end)
  at(3900, function()
    check(c.name .. ": moving the rows leaves every physical slot and its position intact", original_slots, physical_slots())
    check(c.name .. ": moving the rows causes no hub slot event", 0, reorder_watch.writes)
    check(c.name .. ": a saturated reordered hub causes no new departure", launches, #c.routes)
    reorder_watch = nil
    if options.negative then native.set_slot(1, {value = item_value(IRON), min = 40}) end
  end)
  delivery_round(4500, 6600, "reversed order")
  local first
  at(6800, function()
    first = #c.routes + 1
    native.set_slot(1, {value = item_value(IRON), min = 50})
  end)
  at(8100, function()
    quotas("external group edit", 130, 11)
    check(c.name .. ": the edited group adds only ten normal plates", "freight>reserve:10/0", manifest(first))
    check(c.name .. ": stock after external edit", "130/11", stock(reserve))
    patch(c, reserve, "A", {blocks = blocks(false)})
    move(freight, count(reserve) - 25)
    first = #c.routes + 1
  end)
  at(9500, function()
    quotas("disabled linked block", 80, 11)
    check(c.name .. ": disabling the fifty leaves a refill of 55 above 25 on board", "freight>reserve:55/0", manifest(first))
    check(c.name .. ": stock with the linked block off", "80/11", stock(reserve))
    remote.call(ADAPTER, "debug_assignment_remove", player.index, index, a)
    move(freight, count(reserve) - 5)
    first = #c.routes + 1
  end)
  c.verify = function()
    quotas("removed assignment A", 20, 11)
    check(c.name .. ": B refills only its surviving fifteen normal plates", "freight>reserve:15/0", manifest(first))
    check(c.name .. ": the remaining normal and rare stocks are separate", "20/11", stock(reserve))
  end
end

local function build()
  local reserve = new_case("reserve from planets")
  local r = hub(reserve, "reserve", true)
  assign(reserve, r, {kind = "reserve", source = "planet", from = {"nauvis"}, items = {{IRON, 200}}})
  cell(reserve, 1)
  demand(reserve, 100, false)
  reserve.at[6000] = function(c)
    c.stock_at_switch, c.launches_at_switch = count(r), c.launches
    patch(c, r, nil, {from = {"vulcanus"}})
  end
  reserve.verify = function(c)
    check(c.name .. ": rocket replenished the reserve over the source planet", true,
      c.launches_at_switch >= 1 and c.stock_at_switch >= 200)
    check(c.name .. ": the hub giving flag is forced off", false, r.providing_to_other_platforms)
    check(c.name .. ": the pad never received", 0, count(c.pad))
    check(c.name .. ": away from the source planet the reserve keeps its stock", c.stock_at_switch, count(r))
    check(c.name .. ": no rocket away from the source planet", c.launches_at_switch, c.launches)
    check(c.name .. ": away from the source planet the lock is on and the request off", "hold=true,req_vulcanus=false",
      section_state(r))
  end

  local pods_case = new_case("reserve from platforms")
  local taken = hub(pods_case, "reserve")
  assign(pods_case, taken, {kind = "reserve", source = "platforms", from = {}, items = {{IRON, 200}}})
  local supplier = hub(pods_case, "supplier")
  assign(pods_case, supplier, {kind = "transport", source = "platforms", from = {"fulgora"}, to = {"nauvis"}, items = {{IRON, 500}}})
  seed(pods_case, supplier, IRON, 400)
  cell(pods_case, nil)
  demand(pods_case, 100, false)
  pods_case.verify = function(c)
    local number, amount = pods_to(c, "reserve")
    check(c.name .. ": the reserve got its quota by a mod pod", 200, count(taken))
    check(c.name .. ": one pod of exactly the shortage from the supplier", "1/200", number .. "/" .. amount)
    check(c.name .. ": the pad took from the transport at its To, not from the reserve", "100/100", count(supplier) .. "/" .. count(c.pad))
    check(c.name .. ": no rocket without a request", 0, c.launches)
  end

  local transport = new_case("transport gives and holds")
  local carrier = hub(transport, "transport")
  assign(transport, carrier, {kind = "transport", source = "planet", from = {"fulgora"}, to = {"nauvis"}, items = {{IRON, 200}}})
  seed(transport, carrier, IRON, 300)
  cell(transport, nil)
  demand(transport, 100, true)
  transport.at[5900] = function(c) c.stock_at_switch = count(carrier) end
  transport.at[6000] = function(c)
    c.drained_at_switch = c.drained
    patch(c, carrier, nil, {to = {"vulcanus"}})
    seed(c, carrier, IRON, 300)
  end
  transport.verify = function(c)
    check(c.name .. ": the pad took the whole cargo at To", 300, c.drained_at_switch)
    check(c.name .. ": the transport was emptied at To", 0, c.stock_at_switch)
    check(c.name .. ": outside both lists the cargo is held", "300/same", count(carrier) .. "/" .. (c.drained == c.drained_at_switch and "same" or c.drained))
    check(c.name .. ": no rocket for a planet that is not the source", 0, c.launches)
    check(c.name .. ": outside both lists the lock is on and the request off", "hold=true,req_fulgora=false",
      section_state(carrier))
  end

  local both = new_case("transport both lists")
  local dual = hub(both, "transport")
  assign(both, dual, {kind = "transport", source = "planet", from = {"nauvis"}, to = {"nauvis"}, items = {{IRON, 400}}})
  local dual_silo = cell(both, 1)[1]
  demand(both, 50, true)
  local function watch_dual(c)
    if c.launches > 0 then return end
    if dual_silo.transitional_request_target == dual.surface.platform then
      local staged, robots = silo_load(dual_silo, "normal")
      if staged + robots >= 400 then
        c.loading_quota = true
        local request = service_section(dual, c.filters.transport, "req_nauvis")
        if not request or not request.active then c.closed_while_loading = age end
      end
    end
    if age < 3000 then c.at[age + 5] = watch_dual end
  end
  both.at[1] = watch_dual
  both.at[3000] = function(c) c.drained_before_rocket = c.drained end
  both.verify = function(c)
    check(c.name .. ": the request stayed active while the silo was still loading the covered quota", true,
      c.loading_quota == true and not c.closed_while_loading)
    check(c.name .. ": the rocket came while the request was on", 1, c.launches)
    check(c.name .. ": the pad got nothing while the transport was short", 0, c.drained_before_rocket)
    check(c.name .. ": the pad took the surplus above the quota", true, c.drained > c.drained_before_rocket)
    check(c.name .. ": the quota stays protected from the pad", true, count(dual) >= 300)
  end

  local down = new_case("depot from platforms")
  local store = hub(down, "depot")
  assign(down, store, {kind = "depot", supply = "planet", from = {"nauvis"}, items = {{IRON, 200}}})
  local donor = hub(down, "donor")
  assign(down, donor, {kind = "transport", source = "platforms", from = {"fulgora"}, to = {"nauvis"}, items = {{IRON, 400}}})
  seed(down, donor, IRON, 400)
  local collector = hub(down, "collector")
  assign(down, collector, {kind = "reserve", source = "platforms", from = {"nauvis"}, items = {{IRON, 100}}})
  cell(down, nil)
  demand(down, 100, true)
  down.verify = function(c)
    local number, amount = pods_to(c, "collector")
    check(c.name .. ": the transport supplied the depot by pods", 200, route_amount(c, "donor", "depot"))
    check(c.name .. ": without the proxy the depot gives collectors nothing", 0, route_amount(c, "depot", "collector"))
    check(c.name .. ": the collector was served by the transport directly", "1/100", number .. "/" .. amount)
    check(c.name .. ": the depot is empty: the pad took everything", "0/0", count(store) .. "/" .. count(donor))
    check(c.name .. ": the pad took from the depot and from the transport at its To", 300, c.drained)
    check(c.name .. ": the depot ordered nothing from the planet", 0, c.launches)
  end

  local proxy = new_case("depot holds for collectors")
  local buffer = hub(proxy, "depot")
  assign(proxy, buffer, {kind = "depot", supply = "planet", from = {"nauvis"}, proxy = true, items = {{IRON, 200}}})
  local short = hub(proxy, "collector")
  assign(proxy, short, {kind = "reserve", source = "platforms", from = {"nauvis"}, items = {{IRON, 5000}}})
  seed(proxy, buffer, IRON, 100)
  cell(proxy, nil)
  demand(proxy, 100, true)
  proxy.at[2500] = function(c)
    c.hold_while_short = section_state(buffer)
    c.drained_while_short = c.drained
  end
  proxy.at[5000] = function(c)
    patch(c, short, nil, {items = {{IRON, 100}}})
    seed(c, buffer, IRON, 200)
  end
  proxy.verify = function(c)
    check(c.name .. ": the collector got what the depot had by a pod", 100, count(short))
    check(c.name .. ": the lock is on while a collector is short", "hold=true", c.hold_while_short)
    check(c.name .. ": the pad got nothing while a collector was short", 0, c.drained_while_short)
    check(c.name .. ": the lock is off once the collector demand is gone", "hold=false", section_state(buffer))
    check(c.name .. ": the pad was served then", 200, c.drained - c.drained_while_short)
    check(c.name .. ": the depot ordered nothing from the planet", 0, c.launches)
  end

  local up = new_case("depot from planet")
  local station = hub(up, "depot")
  assign(up, station, {kind = "depot", supply = "platform", from = {"nauvis"}, items = {{IRON, 200}}})
  cell(up, 1)
  demand(up, 100, false)
  local taker = hub(up, "collector")
  assign(up, taker, {kind = "reserve", source = "platforms", from = {"nauvis"}, items = {{IRON, 100}}})
  up.at[4500] = function(c)
    c.collector_before, c.stock_before = count(taker), count(station)
    patch(c, station, nil, {proxy = true})
  end
  up.verify = function(c)
    local number, amount = pods_to(c, "collector")
    check(c.name .. ": rockets filled the depot", true, c.stock_before >= 200)
    check(c.name .. ": the pad never received", 0, count(c.pad))
    check(c.name .. ": without the proxy collectors get nothing", 0, c.collector_before)
    check(c.name .. ": with the proxy the collector got its quota by a pod", "1/100", number .. "/" .. amount)
    check(c.name .. ": the depot gave exactly the shortage", 100, c.stock_before - count(station))
  end

  local fed = new_case("depot feeds a transport collector")
  local supplied = hub(fed, "donor")
  assign(fed, supplied, {kind = "depot", supply = "platform", from = {"nauvis"}, items = {{IRON, 200}}})
  seed(fed, supplied, IRON, 400)
  local hauler = hub(fed, "collector")
  assign(fed, hauler, {kind = "transport", source = "platforms", from = {"nauvis"}, to = {"aquilo"}, sink = "any",
    items = {{IRON, 100}}})
  cell(fed, nil)
  demand(fed, 100, false)
  fed.at[4500] = function(c)
    c.pods_before, c.stock_before = #c.routes, count(supplied)
    patch(c, supplied, nil, {proxy = true})
  end
  fed.verify = function(c)
    local number, amount = pods_to(c, "collector")
    check(c.name .. ": without the proxy the transport got nothing and the depot kept its stock", "0/400",
      c.pods_before .. "/" .. c.stock_before)
    check(c.name .. ": with the proxy the transport got its shortage by one pod", "1/100", number .. "/" .. amount)
    check(c.name .. ": the depot gave exactly the shortage", 100, c.stock_before - count(supplied))
    check(c.name .. ": the transport keeps the delivered quota", 100, count(hauler))
    check(c.name .. ": the pad never received", 0, count(c.pad))
  end

  local bulk = new_case("depot feeds a transport collector with many items")
  local assortment = {}
  for index, name in ipairs(MIX) do assortment[index] = {name, 10} end
  local packed = hub(bulk, "donor")
  assign(bulk, packed, {kind = "depot", supply = "platform", proxy = true, from = {"nauvis"}, items = assortment})
  for _, name in ipairs(MIX) do seed(bulk, packed, name, 10) end
  local loader = hub(bulk, "collector")
  assign(bulk, loader, {kind = "transport", source = "platforms", from = {"nauvis"}, to = {"aquilo"}, sink = "any",
    items = assortment})
  bulk.verify = function(c)
    local number = pods_to(c, "collector")
    local left, got = {}, {}
    for _, name in ipairs(MIX) do
      left[#left + 1] = count(packed, name)
      got[#got + 1] = count(loader, name)
    end
    check(c.name .. ": one pod per item", #MIX, number)
    check(c.name .. ": no pod to any other destination", 0, #c.routes - number)
    check(c.name .. ": the depot gave everything away", "0/0/0/0/0/0/0", table.concat(left, "/"))
    check(c.name .. ": the transport got ten of each item", "10/10/10/10/10/10/10", table.concat(got, "/"))
  end

  local exchange = new_case("exchange on one orbit")
  local market = hub(exchange, "depot")
  assign(exchange, market, {kind = "depot", supply = "planet", from = {"nauvis"}, proxy = true, items = {{IRON, 200}, {COPPER, 200}}})
  local a = hub(exchange, "transport A")
  assign(exchange, a, {key = "a-out", name = "A out", kind = "transport", source = "platforms", from = {"vulcanus"}, to = {"nauvis"}, items = {{IRON, 400}}})
  assign(exchange, a, {key = "a-in", name = "A in", kind = "transport", source = "platforms", from = {"nauvis"}, to = {"vulcanus"}, items = {{COPPER, 200}}})
  local b = hub(exchange, "transport B")
  assign(exchange, b, {key = "b-out", name = "B out", kind = "transport", source = "platforms", from = {"vulcanus"}, to = {"nauvis"}, items = {{COPPER, 400}}})
  assign(exchange, b, {key = "b-in", name = "B in", kind = "transport", source = "platforms", from = {"nauvis"}, to = {"vulcanus"}, items = {{IRON, 200}}})
  seed(exchange, a, IRON, 400)
  seed(exchange, b, COPPER, 400)
  exchange.at[7000] = function(c) c.routes_at_rest = #c.routes end
  exchange.verify = function(c)
    check(c.name .. ": the depot took iron from A and copper from B", "200/200", count(market, IRON) .. "/" .. count(market, COPPER))
    check(c.name .. ": A took copper and B iron", "200/200", count(a, COPPER) .. "/" .. count(b, IRON))
    check(c.name .. ": the transports handed over all their cargo", "0/0", count(a, IRON) .. "/" .. count(b, COPPER))
    check(c.name .. ": the flow converged: no new pod after saturation", c.routes_at_rest, #c.routes)
    check(c.name .. ": no rocket in a platform-only exchange", 0, c.launches)
  end

  local cycle = new_case("no circulation of one item")
  local keep = hub(cycle, "depot")
  assign(cycle, keep, {kind = "depot", supply = "planet", from = {"nauvis"}, proxy = true, items = {{IRON, 100}}})
  seed(cycle, keep, IRON, 100)
  local shuttle = hub(cycle, "shuttle")
  assign(cycle, shuttle, {kind = "transport", source = "platforms", from = {"nauvis"}, to = {"nauvis"}, items = {{IRON, 100}}})
  cycle.verify = function(c)
    check(c.name .. ": not a single pod", 0, #c.routes)
    check(c.name .. ": the depot kept its cargo", 100, count(keep))
    check(c.name .. ": the shuttle stayed empty", 0, count(shuttle))
  end

  local cleaned = new_case("reserve from planets after the cleanup")
  local stocked = hub(cleaned, "reserve", true)
  remote.call(ADAPTER, "debug_v2_legacy", stocked, {
    { id = 1, name = "Iron reserve", kind = "reserve", source = "planet", from = {"nauvis"}, items = {{IRON, 200}} },
  }, options.negative and { steps = { { op = "full" } } } or nil)
  cleaned.filters.reserve = 1
  cell(cleaned, 1)
  demand(cleaned, 100, false)
  cleaned.at[6000] = function(c)
    c.stock_at_switch, c.launches_at_switch = count(stocked), c.launches
    patch(c, stocked, nil, {from = {"vulcanus"}})
  end
  cleaned.verify = function(c)
    check(c.name .. ": the rocket replenished the unlinked reserve over the source planet", true,
      c.launches_at_switch >= 1 and c.stock_at_switch >= 200)
    check(c.name .. ": the hub giving flag is forced off", false, stocked.providing_to_other_platforms)
    check(c.name .. ": the pad never received", 0, count(c.pad))
    check(c.name .. ": away from the source planet the reserve keeps its stock", c.stock_at_switch, count(stocked))
    check(c.name .. ": no rocket away from the source planet", c.launches_at_switch, c.launches)
    check(c.name .. ": away from the source planet the lock is on and the request off", "hold=true,req_vulcanus=false",
      section_state(stocked))
  end

  local bartered = new_case("exchange on one orbit after the cleanup")
  local stall = hub(bartered, "depot")
  remote.call(ADAPTER, "debug_v2_legacy", stall, {
    { id = 1, name = "Market", kind = "depot", supply = "planet", from = {"nauvis"}, proxy = true, items = {{IRON, 200}, {COPPER, 200}} },
  }, options.negative and { steps = { { op = "forget", id = 1 } } } or nil)
  local one = hub(bartered, "transport A")
  remote.call(ADAPTER, "debug_v2_legacy", one, {
    { id = 1, name = "A out", kind = "transport", source = "platforms", from = {"vulcanus"}, to = {"nauvis"}, items = {{IRON, 400}} },
    { id = 2, name = "A in", kind = "transport", source = "platforms", from = {"nauvis"}, to = {"vulcanus"}, items = {{COPPER, 200}} },
  })
  local two = hub(bartered, "transport B")
  remote.call(ADAPTER, "debug_v2_legacy", two, {
    { id = 1, name = "B out", kind = "transport", source = "platforms", from = {"vulcanus"}, to = {"nauvis"}, items = {{COPPER, 400}} },
    { id = 2, name = "B in", kind = "transport", source = "platforms", from = {"nauvis"}, to = {"vulcanus"}, items = {{IRON, 200}} },
  })
  seed(bartered, one, IRON, 400)
  seed(bartered, two, COPPER, 400)
  bartered.at[7000] = function(c) c.routes_at_rest = #c.routes end
  bartered.verify = function(c)
    check(c.name .. ": the unlinked depot took iron from A and copper from B", "200/200", count(stall, IRON) .. "/" .. count(stall, COPPER))
    check(c.name .. ": A took copper and B iron", "200/200", count(one, COPPER) .. "/" .. count(two, IRON))
    check(c.name .. ": the transports handed over all their cargo", "0/0", count(one, IRON) .. "/" .. count(two, COPPER))
    check(c.name .. ": the flow converged: no new pod after saturation", c.routes_at_rest, #c.routes)
    check(c.name .. ": no rocket in a platform-only exchange", 0, c.launches)
  end

  local vanilla = new_case("vanilla platform not served")
  local giver = hub(vanilla, "giver")
  assign(vanilla, giver, {kind = "transport", source = "platforms", from = {"fulgora"}, to = {"nauvis"}, items = {{IRON, 500}}})
  seed(vanilla, giver, IRON, 500)
  local plain = hub(vanilla, "plain", true)
  local request = assert(plain.get_logistic_sections().add_section("plain request"))
  request.set_slot(1, {value = {type = "item", name = IRON, quality = "normal", comparator = "="}, min = 50, request_from = "platforms", import_from = "nauvis"})
  vanilla.verify = function(c)
    check(c.name .. ": the dispatcher sent no pod", 0, #c.routes)
    check(c.name .. ": the hub with assignments gives nothing natively", 0, count(plain))
    check(c.name .. ": the transport kept its cargo", 500, count(giver))
  end

  local any = new_case("any source prefers pods")
  local mix = hub(any, "reserve")
  assign(any, mix, {kind = "reserve", source = "any", from = {"nauvis"}, items = {{IRON, 1000}}})
  local source = hub(any, "supplier")
  assign(any, source, {kind = "transport", source = "platforms", from = {"fulgora"}, to = {"nauvis"}, items = {{IRON, 1000}}})
  seed(any, source, IRON, 1000)
  cell(any, 1)
  any.verify = function(c)
    check(c.name .. ": the reserve got its quota by a pod", 1000, count(mix))
    check(c.name .. ": the supplier was emptied", 0, count(source))
    check(c.name .. ": the rocket was not ordered", 0, c.launches)
  end
  local anywhere = new_case("reserve over any planet")
  local roaming = hub(anywhere, "reserve")
  assign(anywhere, roaming, {kind = "reserve", source = "planet", from = {}, items = {{IRON, 200}}})
  cell(anywhere, 1)
  demand(anywhere, 100, false)
  anywhere.verify = function(c)
    local seen = {}
    for name, prototype in pairs(prototypes.space_location) do
      seen[#seen + 1] = name .. "=" .. tostring(prototype.map_gen_settings ~= nil)
    end
    table.sort(seen)
    log("ASSIGNMENT_SECTIONS " .. c.name .. " " .. section_slots(roaming) .. " state=" .. section_state(roaming) .. " stock=" .. count(roaming) .. " planets=" .. table.concat(seen, " "))
    check(c.name .. ": the rocket replenished the reserve over the planet it stands on", true, c.launches == 1 and count(roaming) >= 200)
    check(c.name .. ": the pad never received", 0, count(c.pad))
    local _, entries = string.gsub(section_slots(roaming), ",", "")
    local planets = 0
    for _, prototype in pairs(prototypes.space_location) do
      if prototype.map_gen_settings ~= nil then planets = planets + 1 end
    end
    check(c.name .. ": one request slot per planet of the map in import", planets + 1, entries + 1)
  end

  local open = new_case("transport with an empty To")
  local elsewhere = hub(open, "loaded elsewhere")
  assign(open, elsewhere, {kind = "transport", source = "planet", from = {"fulgora"}, to = {}, items = {{IRON, 200}}})
  seed(open, elsewhere, IRON, 300)
  local source = hub(open, "loaded here")
  assign(open, source, {kind = "transport", source = "planet", from = {"nauvis"}, to = {}, items = {{IRON, 200}}})
  seed(open, source, IRON, 300)
  cell(open, nil)
  demand(open, 100, true)
  open.verify = function(c)
    check(c.name .. ": away from the source planet the pad took the cargo", 300, c.drained)
    check(c.name .. ": over the source planet the cargo is held", 300, count(source))
    check(c.name .. ": no rocket while the quota is met", 0, c.launches)
    check(c.name .. ": over the source planet the request is on and there is no lock", "req_nauvis=true", section_state(source))
    check(c.name .. ": away from the source planet no section is on", "req_fulgora=false", section_state(elsewhere))
  end

  local idle = new_case("arrival does not oblige")
  local arrival = hub(idle, "transport")
  assign(idle, arrival, {kind = "transport", source = "planet", from = {"fulgora"}, to = {"nauvis"}, items = {{IRON, 200}}})
  seed(idle, arrival, IRON, 300)
  cell(idle, nil)
  idle.verify = function(c)
    check(c.name .. ": the cargo stayed aboard without a pad demand", 300, count(arrival))
  end

  local kept = new_case("reserve is never a supplier")
  local full_reserve = hub(kept, "full reserve")
  assign(kept, full_reserve, {kind = "reserve", source = "platforms", from = {}, items = {{IRON, 200}}})
  seed(kept, full_reserve, IRON, 200)
  local second = hub(kept, "other reserve")
  assign(kept, second, {key = "other", name = "other reserve", kind = "reserve", source = "platforms", from = {}, items = {{IRON, 100}}})
  kept.verify = function(c)
    check(c.name .. ": not a single pod", 0, #c.routes)
    check(c.name .. ": the filled reserve kept its stock", 200, count(full_reserve))
    check(c.name .. ": the other reserve got nothing from it", 0, count(second))
  end

  local depots = new_case("depots do not feed depots")
  local full = hub(depots, "full depot")
  assign(depots, full, {kind = "depot", supply = "planet", from = {"nauvis"}, proxy = true, items = {{IRON, 100}}})
  seed(depots, full, IRON, 100)
  local empty = hub(depots, "empty depot")
  assign(depots, empty, {key = "empty", name = "empty depot", kind = "depot", supply = "planet", from = {"nauvis"}, proxy = true, items = {{IRON, 100}}})
  depots.verify = function(c)
    check(c.name .. ": not a single pod between the depots", 0, #c.routes)
    check(c.name .. ": both depots kept their stock", "100/0", count(full) .. "/" .. count(empty))
  end

  quota_cases.incompatible()

  local sealed = new_case("transport delivers to platforms only")
  local carrier = hub(sealed, "giver")
  assign(sealed, carrier, {kind = "transport", source = "planet", from = {"fulgora"}, to = {"nauvis"},
    sink = "platforms", items = {{IRON, 200}}})
  seed(sealed, carrier, IRON, 300)
  local neighbour = hub(sealed, "reserve")
  assign(sealed, neighbour, {kind = "reserve", source = "platforms", from = {"nauvis"}, items = {{IRON, 200}}})
  cell(sealed, nil)
  demand(sealed, 100, true)
  sealed.verify = function(c)
    check(c.name .. ": the pad got nothing from a transport that delivers to platforms only", 0, c.drained)
    local number, amount = pods_to(c, "reserve")
    check(c.name .. ": the reserve got its quota by a pod", "1/200", number .. "/" .. amount)
    check(c.name .. ": the transport kept the surplus", 100, count(carrier))
    check(c.name .. ": the lock is on at the destination", "hold=true,req_fulgora=false", section_state(carrier))
  end

  local surfaced = new_case("transport delivers to the planet only")
  local landed = hub(surfaced, "giver")
  assign(surfaced, landed, {kind = "transport", source = "planet", from = {"fulgora"}, to = {"nauvis"},
    sink = "planet", items = {{IRON, 300}}})
  seed(surfaced, landed, IRON, 300)
  local bystander = hub(surfaced, "reserve")
  assign(surfaced, bystander, {kind = "reserve", source = "platforms", from = {"nauvis"}, items = {{IRON, 200}}})
  cell(surfaced, nil)
  demand(surfaced, 100, true)
  surfaced.verify = function(c)
    check(c.name .. ": the pad took the whole cargo at To", 300, c.drained)
    local number, amount = pods_to(c, "reserve")
    check(c.name .. ": the dispatcher sent no pod to the reserve", "0/0", number .. "/" .. amount)
    check(c.name .. ": the reserve got nothing", 0, count(bystander))
    check(c.name .. ": no lock at the destination", "hold=false,req_fulgora=false", section_state(landed))
  end

  local unassigned = new_case("assignment removed")
  local former = hub(unassigned, "giver")
  assign(unassigned, former, {kind = "transport", source = "platforms", from = {"fulgora"}, to = {"nauvis"}, items = {{IRON, 300}}})
  seed(unassigned, former, IRON, 300)
  local needy = hub(unassigned, "reserve")
  assign(unassigned, needy, {kind = "reserve", source = "platforms", from = {}, items = {{IRON, 200}}})
  unassigned.at[4000] = function(c)
    player.force = c.force
    local on_hub = count(needy)
    if on_hub > 0 then
      c.introduced = c.introduced - inventory(needy).remove{name = IRON, count = on_hub}
    end
    remote.call("shm-orbital-ui-tests", "debug_assignment_remove", player.index, former.surface.platform.index, c.filters.giver)
    c.sections_after_removal = section_state(former)
  end
  unassigned.verify = function(c)
    local number, amount = pods_to(c, "reserve")
    check(c.name .. ": the removed assignment took its sections along", "", c.sections_after_removal)
    check(c.name .. ": no second pod to the short reserve", "1/200", number .. "/" .. amount)
    check(c.name .. ": the former supplier kept the rest of its cargo", 100, count(former))
    check(c.name .. ": the short reserve got nothing", 0, count(needy))
  end

  local guarded = new_case("shared group edits preserve player data")
  local guarded_hub = hub(guarded, "reserve")
  local guarded_id = assign(guarded, guarded_hub, {kind = "reserve", source = "platforms", items = {{IRON, 12}}})
  guarded.at[500] = function(c)
    player.force = c.force
    local platform_index = guarded_hub.surface.platform.index
    local sections = guarded_hub.get_logistic_sections()
    local name, renamed = "Player ore", "Renamed ore"
    local member = assert(sections.add_section(name))
    member.set_slot(1, {value = {type = "item", name = IRON, quality = "normal", comparator = "="}, min = 12, max = 42})
    sections.remove_section(member.index)
    remote.call("shm-orbital-ui-tests", "debug_group", player.index, platform_index, guarded_id, 1, name, false)
    remote.call("shm-orbital-ui-tests", "debug_board_set", player.index, platform_index, guarded_id, 1,
      {{name = IRON, quality = "normal", pos = 1, min = 12}})
    c.unchanged_max = c.force.get_logistic_group(name).filters[1].max

    local before = sections.sections_count
    while sections.sections_count < 100 do assert(sections.add_section("")) end
    remote.call("shm-orbital-ui-tests", "debug_group", player.index, platform_index, guarded_id, 1, renamed, true)
    local retained = c.force.get_logistic_group(name)
    c.retained_max = retained and retained.filters[1].max
    c.no_empty_group = c.force.get_logistic_group(renamed) == nil
    while sections.sections_count > before do sections.remove_section(sections.sections_count) end
    remote.call("shm-orbital-ui-tests", "debug_group", player.index, platform_index, guarded_id, 1, renamed, true)
    local replacement = c.force.get_logistic_group(renamed)
    c.renamed_max = replacement and replacement.filters[1].max
    c.old_removed = c.force.get_logistic_group(name) == nil
  end
  guarded.verify = function(c)
    check(c.name .. ": unchanged board keeps the native maximum", 42, c.unchanged_max)
    check(c.name .. ": a full hub keeps the old group with all fields", 42, c.retained_max)
    check(c.name .. ": failed rename leaves no empty group", true, c.no_empty_group)
    check(c.name .. ": retry transfers the maximum before deleting the original", "42/true", tostring(c.renamed_max) .. "/" .. tostring(c.old_removed))
  end

  local toggle = new_case("mod off and on")
  local switched = hub(toggle, "transport")
  local neighbour = hub(toggle, "neighbour")
  assign(toggle, switched, {kind = "transport", source = "planet", from = {"nauvis"}, to = {"fulgora"}, items = {{IRON, 200}}})
  cell(toggle, nil)
  local counted_name = "Player stock"
  local counted = assert(neighbour.get_logistic_sections().add_section(counted_name))
  counted.active = false
  counted.set_slot(1, { value = item_value(COPPER), min = 5 })
  assign(toggle, switched, { key = "usage", kind = "reserve", items = {} })
  local links = { { group = counted_name, active = false } }
  if not options.negative then links[2] = { group = counted_name, active = false } end
  patch(toggle, switched, "usage", { blocks = links })
  toggle.late = true
  toggle.at[FINISH_AT + 10] = function(c)
    c.sections_before = section_state(switched)
    c.uses_on = #c.force.get_logistic_group(counted_name).members
    c.dressed = remote.call(ADAPTER, "debug_v2_dress", switched, true) .. "/" .. named_marks(switched) .. "/" .. force_groups(c.force).service
    c.copy = assert(neighbour.get_logistic_sections().add_section(service_section(switched, c.filters.transport, "hold").group))
    c.copy.active = false
    c.mirror = assert(c.pad.get_logistic_sections().add_section(service_section(switched, c.filters.transport, "req_nauvis").group))
    c.joined = foreign_line(c.copy) .. "|" .. foreign_line(c.mirror)
    remote.call("shm-orbital-ui-tests", "set_enabled", false)
    c.released = section_state(switched) .. "/" .. named_marks(switched) .. "/" .. force_groups(c.force).service
      .. "|" .. foreign_line(c.copy) .. "|" .. foreign_line(c.mirror)
  end
  toggle.at[FINISH_AT + 310] = function(c)
    c.sections_off, c.flag_off = section_state(switched), switched.providing_to_other_platforms
    c.uses_off = #c.force.get_logistic_group(counted_name).members
    patch(c, switched, nil, {items = {{IRON, 175}}})
    c.edited_off, c.edited_flag = section_state(switched), switched.providing_to_other_platforms
    remote.call("shm-orbital-ui-tests", "set_enabled", true)
  end
  toggle.verify = function(c)
    local group = c.force.get_logistic_group(counted_name)
    check(c.name .. ": off removes only assignment uses and on restores both disabled block links once", "3/1/3/5",
      table.concat({ c.uses_on, c.uses_off, #group.members, counted.get_slot(1).min }, "/"))
    check(c.name .. ": the assignment had its two sections, the request on over its source planet", "hold=false,req_nauvis=true", c.sections_before)
    check(c.name .. ": the sections of the old scheme are named and marked, a hub and a landing pad joined their groups", "2/2/2|true/named/marked/iron-plate/0|true/named/marked/iron-plate/200", c.dressed .. "|" .. c.joined)
    check(c.name .. ": off takes the named sections of the old scheme and their service groups, the foreign members stay nameless with their filters and without the marker",
      "/0/0|true/-/-/iron-plate/0|true/-/-/iron-plate/200", c.released)
    check(c.name .. ": off removes the mod's sections", "", c.sections_off)
    check(c.name .. ": off restores the hub giving flag", true, c.flag_off)
    check(c.name .. ": editing while off leaves the hub released", "/true", c.edited_off .. "/" .. tostring(c.edited_flag))
    check(c.name .. ": on writes the same sections again", c.sections_before, section_state(switched))
    check(c.name .. ": on leaves the foreign sections of the old scheme with the player", "true/-/-/iron-plate/0|true/-/-/iron-plate/200",
      foreign_line(c.copy) .. "|" .. foreign_line(c.mirror))
    check(c.name .. ": on forces the hub giving flag off again", false, switched.providing_to_other_platforms)
  end

  local tracked = new_case("probe P3 section reference")
  local named, plain = hub(tracked, "named"), hub(tracked, "plain")
  tracked.at[PROBE_AT] = function(c)
    local groups = {}
    for index = 1, #PROBE_ITEMS do groups[index] = PROBE_MARK .. "P3 " .. string.char(64 + index) end
    c.named_first, c.named_second, c.named_third, c.named_groups = reference_probe(named.get_logistic_sections(), groups, "P3 named", c.force)
    c.plain_first, c.plain_second, c.plain_third, c.plain_groups = reference_probe(plain.get_logistic_sections(), nil, "P3 unnamed", c.force)
  end
  tracked.verify = function(c)
    check(c.name .. ": after an earlier named section is removed the saved reference still reads its own section", PROBE_KEPT_FIRST, c.named_first)
    check(c.name .. ": after a second named section is removed the saved reference still reads its own section", PROBE_KEPT_SECOND, c.named_second)
    check(c.name .. ": sections added afterwards do not revive the references to the removed named ones", PROBE_KEPT_THIRD, c.named_third)
    check(c.name .. ": after an earlier unnamed section is removed the saved reference still reads its own section", PROBE_KEPT_FIRST, c.plain_first)
    check(c.name .. ": after a second unnamed section is removed the saved reference still reads its own section", PROBE_KEPT_SECOND, c.plain_second)
    check(c.name .. ": sections added afterwards do not revive the references to the removed unnamed ones", PROBE_KEPT_THIRD, c.plain_third)
    check(c.name .. ": removing the named sections leaves their force groups behind", 3, c.named_groups)
    check(c.name .. ": unnamed sections add no force group", 0, c.plain_groups)
  end

  local detached = new_case("probe P4 empty group name")
  local subject = hub(detached, "subject")
  detached.at[PROBE_AT] = function(c)
    local name = PROBE_MARK .. "P4"
    local section = assert(subject.get_logistic_sections().add_section(name))
    section.set_slot(1, { value = item_value(IRON), min = 10 })
    section.set_slot(2, { value = item_value(COPPER), min = 0 })
    section.active = false
    local before = section_text(section, c.force, name) .. " group_filters=" .. group_filters_text(c.force, name)
    local ok, message = outcome(function()
      section.group = ""
    end)
    if options.negative then
      section.clear_slot(1)
      section.clear_slot(2)
    end
    c.detached = section_text(section, c.force, name) .. " group_filters=" .. group_filters_text(c.force, name)
    c.force.delete_logistic_group(name)
    c.deleted = section_text(section, c.force, name) .. " group_filters=" .. group_filters_text(c.force, name)
    probe("P4", { "written=" .. outcome_text(ok, message), "before=" .. before, "detached=" .. c.detached, "deleted=" .. c.deleted })
  end
  detached.verify = function(c)
    check(c.name .. ": the section keeps its filters and the disabled state after the empty name is written", PROBE_DETACHED, c.detached)
    check(c.name .. ": deleting the abandoned group leaves the unnamed section as it was", PROBE_DELETED, c.deleted)
  end

  local anonymous = new_case("probe P5 unnamed section")
  local bare = hub(anonymous, "subject")
  anonymous.at[PROBE_AT] = function(c)
    local sections = bare.get_logistic_sections()
    local before = #c.force.get_logistic_groups()
    local ok, made = outcome(function() return sections.add_section() end)
    if options.negative then c.force.create_logistic_group(PROBE_MARK .. "P5 mutation") end
    c.groups = #c.force.get_logistic_groups() - before
    local fields = { "added=" .. outcome_text(ok, made), "groups=" .. before .. ">" .. #c.force.get_logistic_groups() }
    if ok then
      local wrote, detail = outcome(function()
        made.set_slot(1, { value = item_value(IRON), min = 7 })
      end)
      c.state = section_text(made, nil, "") .. ",written=" .. outcome_text(wrote, detail)
      made.active = false
    else
      c.state = "error:" .. tostring(made)
    end
    fields[#fields + 1] = "section=" .. c.state
    local blank_ok, blank = outcome(function() return sections.add_section("") end)
    fields[#fields + 1] = "blank=" .. (blank_ok and section_text(blank, nil, "") or "error:" .. tostring(blank))
    probe("P5", fields)
  end
  anonymous.verify = function(c)
    check(c.name .. ": a section added without a group adds no force group", 0, c.groups)
    check(c.name .. ": the section without a group is manual, unnamed and takes a filter", PROBE_UNNAMED, c.state)
  end

  local typed = new_case("probe P6 group of another type")
  local mixed = hub(typed, "subject")
  typed.at[PROBE_AT] = function(c)
    local name = PROBE_MARK .. "P6"
    local roboport = defines.logistic_group_type.roboport
    local own_type_before = members_text(c.force, name)
    c.force.create_logistic_group(name, options.negative and defines.logistic_group_type.with_trash or roboport)
    local ok, added = outcome(function() return mixed.get_logistic_sections().add_section(name) end)
    local fields = { "created=" .. own_type_before .. ">" .. members_text(c.force, name) .. "/" .. members_text(c.force, name, roboport) }
    if ok then
      local wrote, detail = outcome(function()
        added.set_slot(1, { value = item_value(IRON), min = 5 })
      end)
      c.state = table.concat({
        "group=" .. quoted(added.group), "type=" .. section_type(added), "manual=" .. tostring(added.is_manual),
        "written=" .. outcome_text(wrote, detail), "slot=" .. slot_text(added.get_slot(1)),
        "with_trash=" .. members_text(c.force, name), "roboport=" .. members_text(c.force, name, roboport),
        "groups=" .. #c.force.get_logistic_groups() .. "/" .. #c.force.get_logistic_groups(roboport),
      }, ",")
    else
      c.state = "error:" .. tostring(added)
    end
    fields[#fields + 1] = "section=" .. c.state
    probe("P6", fields)
  end
  typed.verify = function(c)
    check(c.name .. ": a section added under the name of a roboport group joins a new group of its own type and leaves the roboport group alone",
      PROBE_OTHER_TYPE, c.state)
  end

  local marked = new_case("probe P7 marker signal")
  local signal, orderer, origin = hub(marked, "signal"), hub(marked, "orderer"), hub(marked, "origin", true)
  seed(marked, origin, IRON, 500)
  marked.peak = 0
  marked.at[PROBE_AT] = function(c)
    local named_section = assert(signal.get_logistic_sections().add_section(PROBE_MARK .. "P7"))
    local plain_section = assert(signal.get_logistic_sections().add_section())
    local order = assert(orderer.get_logistic_sections().add_section())
    c.named, c.plain, c.order = named_section, plain_section, order
    local fields = {}
    for index, entry in ipairs({ { "named", named_section }, { "plain", plain_section }, { "order", order } }) do
      local ok, detail = outcome(function()
        entry[2].set_slot(1, { value = MARKER, min = 0 })
      end)
      fields[index] = entry[1] .. "=" .. outcome_text(ok, detail) .. "," .. slot_text(entry[2].get_slot(1))
    end
    local ok, detail = outcome(function()
      order.set_slot(2, { value = item_value(IRON), min = 50, request_from = "platforms", import_from = "nauvis" })
    end)
    fields[#fields + 1] = "request=" .. outcome_text(ok, detail) .. "," .. slot_text(order.get_slot(2))
    c.markers = slot_text(named_section.get_slot(1)) .. "," .. slot_text(plain_section.get_slot(1))
    if options.negative then
      named_section.clear_slot(1)
      c.introduced = c.introduced - inventory(origin).remove{ name = IRON, count = count(origin) }
    end
    probe("P7 written", fields)
  end
  local function watch_marker(c, offset)
    local own, seen = targets(signal)
    local _, due = targets(orderer)
    c.peak = math.max(c.peak, own)
    c.samples = c.samples or {}
    c.samples[#c.samples + 1] = "+" .. offset .. ":" .. seen .. "/" .. due .. "/" .. count(orderer)
  end
  for offset = 100, 1500, 100 do
    marked.at[PROBE_AT + offset] = function(c) watch_marker(c, offset) end
  end
  for _, offset in ipairs({ 3000, 6000, 11400 }) do
    marked.at[PROBE_AT + offset] = function(c) watch_marker(c, offset) end
  end
  marked.verify = function(c)
    local kept = slot_text(c.named.get_slot(1)) .. "," .. slot_text(c.plain.get_slot(1)) .. "," .. slot_text(c.order.get_slot(1))
    probe("P7 samples", { table.concat(c.samples, " "), "kept=" .. kept, "order=" .. slot_text(c.order.get_slot(1)) .. "," .. slot_text(c.order.get_slot(2)),
      "stock=" .. count(signal) .. "/" .. count(orderer) .. "/" .. count(origin) })
    check(c.name .. ": the marker slot reads back from a named and from an unnamed section", PROBE_MARKER_SLOT .. "," .. PROBE_MARKER_SLOT, c.markers)
    check(c.name .. ": all three marker slots are still in place at the end of the run", PROBE_KEPT_MARKERS, kept)
    check(c.name .. ": the hub holding only markers is targeted with nothing", 0, c.peak)
    check(c.name .. ": the hub holding only markers keeps an empty hub inventory", 0, count(signal))
    check(c.name .. ": an item request in a marked section is served from a neighbouring platform", 50, count(orderer))
    check(c.name .. ": the neighbouring platform gave exactly the shortage", 450, count(origin))
  end

  count_probe("probe P8 marker count", "P8", "signal-0", PROBE_COUNTS, true)
  count_probe("probe P9 marker signal", "P9", PROBE_RARE, PROBE_RARE_COUNTS, false)
  request_probe()
  share_probe()
  cost_probe()
  legacy_reference()
  still_case()
  repair_case()
  legacy_damaged()
  shift_probe()
  event_probe()
  unnamed_case()
  unlink_case()
  recovery_case()
  planet_edit_case()
  planet_swap_case()
  cleanup_case()
  retry_case()
  odd_case()
  disabled_case()
  lost_case()
  group_usage_case()
  silo_first_case("any source with a silo already loading", false)
  silo_first_case("any source with a rocket already ordered", true)
  ordinary_rocket_case()
  last_slot_case()
  state_change_case()
  local previous = player.force
  quota_cases.compatible()
  player.force = previous
end

local function verify_common(case)
  local errors = {}
  for name, message in pairs(case.errors) do errors[#errors + 1] = name .. ": " .. message end
  table.sort(errors)
  check(case.name .. ": no invariant violation", "", table.concat(errors, "; "))
  local mismatches = helpers.json_to_table(remote.call(ADAPTER, "debug_sections"))
  local problems = {}
  for role, entity in pairs(case.entities) do
    if entity.valid and entity.type == "space-platform-hub" and mismatches["p" .. entity.surface.platform.index] then
      problems[#problems + 1] = role .. ": " .. mismatches["p" .. entity.surface.platform.index]
    end
  end
  check(case.name .. ": the marked sections of its hubs are exactly the sections the registry holds",
    "", table.concat(problems, "; "))
  local left = case.service_left or 0
  check(case.name .. ": the force lists no service group of the mod" .. (left > 0 and " beyond the " .. left .. " left to the player" or ""),
    left, force_groups(case.force).service)
  local reserved, loaded = 0, false
  for _, entity in pairs(case.entities) do reserved = reserved + incoming(entity) end
  for _, pod in pairs(case.pods) do
    if pod.valid and not pod.get_inventory(defines.inventory.cargo_unit).is_empty() then loaded = true end
  end
  check(case.name .. ": no reservations left", 0, reserved)
  check(case.name .. ": no loaded pod left in flight", false, loaded)
  log("ASSIGNMENT_ACCEPTANCE " .. case.name .. " " .. helpers.table_to_json{
    routes = case.routes, launches = case.launches, drained = case.drained,
  })
end

local function verify(case)
  sample(case)
  verify_common(case)
  case.verify(case)
  case.done = true
end

local function capture(role)
  game.take_screenshot{player = player, path = "ui-test/" .. role .. ".png",
    show_gui = true, force_render = true, anti_alias = false}
  game.set_wait_for_screenshots_to_finish()
  emit{type = "capture", role = role}
end

script.on_event(defines.events.on_cargo_pod_started_ascending, function(event)
  safely(function() observe_departure(event) end)
end)
script.on_event(defines.events.on_rocket_launch_ordered, function(event)
  safely(function() observe_rocket(event) end)
end)

script.on_event(defines.events.on_space_platform_changed_state, function(event)
  local c = by_force[event.platform.force.index]
  if c and c.on_state then safely(function() c.on_state(event.platform) end) end
end)

script.on_event(defines.events.on_entity_logistic_slot_changed, function(event)
  local section = event.section
  if reorder_watch and section and section.valid and section.owner == reorder_watch.hub then
    reorder_watch.writes = reorder_watch.writes + 1
  end
  if not slot_watch then return end
  local alive = section and section.valid or false
  slot_events[#slot_events + 1] = table.concat({
    slot_phase, "i=" .. tostring(event.slot_index), "v=" .. tostring(alive),
    "now=" .. (alive and slot_text(section.get_slot(event.slot_index)) or "-"), "p=" .. tostring(event.player_index),
  }, ",")
end)

script.on_event(defines.events.on_player_created, function(event)
  safely(function()
    assert(not game.simulation, "Assignment acceptance must run on an ordinary map")
    assert(script.active_mods[OWNER], "Production mod is missing")
    assert(script.active_mods["shm-ui-test-engine"], "The mod's test adapter is missing")
    assert(settings.global["shm-orbital-logistics-enabled"].value, "Production controller is disabled")
    player = assert(game.get_player(event.player_index))
    player.gui.screen.add{type = "label", caption = "Assignment acceptance", ignored_by_interaction = true}.location = {16, 16}
    if options.shared_quota_cases then
      quota_cases.incompatible()
      quota_cases.compatible()
    else
      build()
    end
    if not options.negative then pass() end
    game.speed = 10
    emit{type = "started", scenario = "orbital-assignments-production-world"}
  end)
end)

script.on_event(defines.events.on_tick, function()
  if not player or failed then return end
  safely(function()
    age = age + 1
    if age == 1 and options.negative then
      for _, case in ipairs(cases) do
        for role, entity in pairs(case.entities) do
          if role == "supplier" or role == "donor" or role == "giver" or role == "transport A" or role == "transport B" then
            local stock = count(entity)
            if stock > 0 then
              case.introduced = case.introduced - inventory(entity).remove{name = IRON, count = stock}
            end
          end
        end
      end
    end
    if not frozen then
      for _, case in ipairs(cases) do
        if not case.done then
          local action = case.at[age]
          if action then action(case) end
          drain(case)
        end
      end
      if age % 30 == 0 then
        for _, case in ipairs(cases) do
          if not case.done then sample(case) end
        end
      end
    end
    if age == 120 then capture("before")
    elseif age == FINISH_AT then
      for _, case in ipairs(cases) do
        if not case.late then verify(case) end
      end
    elseif age == RESULT_AT then
      for _, case in ipairs(cases) do
        if not case.done then verify(case) end
      end
      frozen = true
    elseif age == RESULT_AT + 3 then emit{type = "result", checks = checks}
    elseif age == RESULT_AT + 30 then capture("after")
    elseif age == RESULT_AT + 31 then emit{type = "complete"}
    end
  end)
end)
