local options = require("run-options")
local scenario = require("scenario")
local locator = require("locator")
local capture_host = require("capture-host")

local HOST_OPEN_AT = 30
local CHECKPOINT_AT = 120
local DEFAULT_RESULT_AT = 240

local player
local simulation_scale
local age = 0
local finished = false
local host_age = 0
local host_failed = false
local observed = {}
local targets = {}
local drag_targets = {}
local result_at = scenario.result_at or DEFAULT_RESULT_AT
local actions = scenario.actions or {{locate_at = 120, click_at = 150, query = scenario.target}}
local capture_before_at = scenario.capture and scenario.capture.before
local deadline = scenario.deadline or {}

assert(type(options.node_port) == "number", "[driver] the scenario backend requires the capture bridge")
assert(capture_before_at == nil or (type(capture_before_at) == "number"
  and capture_before_at > (scenario.before and CHECKPOINT_AT or 0) and capture_before_at < result_at),
  "[driver] capture.before must lie after the checkpoint and before the result")
assert(deadline.before == nil or capture_before_at ~= nil, "[driver] a before deadline requires capture.before")

script.on_event(defines.events.on_gui_click, function(event)
  local element = event.element
  if element and element.valid then
    observed[#observed + 1] = {
      name = element.name, owner = element.get_mod(), tick = event.tick,
      cursor = event.cursor_display_location,
    }
  end
end)

local function emit(event)
  event.protocol = 1
  event.run_id = options.run_id
  event.tick = game.tick
  log("SHM_UI_TEST " .. helpers.table_to_json(event))
end

local host = capture_host.new(options, emit)

local function safely(source, callback)
  local ok, err = pcall(callback)
  if not ok then
    finished = true
    host_failed = true
    emit{type = "error", source = source, message = tostring(err) .. " [native events: " .. helpers.table_to_json(observed) .. "]"}
  end
end

local function with_scale_check(checks)
  checks[#checks + 1] = {name = "simulation player scale stays stable", expected = simulation_scale, actual = player.display_scale}
  return checks
end

local sim_tick_consumers = {}

remote.add_interface("shm-ui-test-engine", {
  register_sim_tick = function(mod_name, function_name)
    assert(type(mod_name) == "string" and type(function_name) == "string", "[driver] sim tick registration requires names")
    sim_tick_consumers[mod_name .. "/" .. function_name] = {mod = mod_name, fn = function_name}
  end,
  unregister_sim_tick = function(mod_name, function_name)
    sim_tick_consumers[mod_name .. "/" .. function_name] = nil
  end,
  host_start = function(player_index)
    safely("host", function()
      assert(not game.simulation, "Screenshot host must be an ordinary game")
      player = game.get_player(player_index)
      player.surface.daytime = 0
      player.surface.freeze_daytime = true
      player.hide_locked_prototypes_in_factoriopedia = false
      host.start(player)
    end)
  end,
  host_update = function()
    if not player or host_failed then return end
    safely("host", function()
      host_age = host_age + 1
      if host_age == HOST_OPEN_AT then
        player.open_factoriopedia_gui(prototypes.entity["shm-ui-test-scene"])
      end
      host.update()
      if deadline.before and host_age == deadline.before and not host.saved("before") then
        error("[capture] the before screenshot was not saved by host tick " .. deadline.before
          .. ": the simulation is behind schedule or the bridge is down")
      end
      if deadline.complete and host_age == deadline.complete and not host.completed() then
        error("[capture] the run did not complete by host tick " .. deadline.complete
          .. ": the simulation is behind schedule")
      end
    end)
  end,
  start = function()
    safely("simulation", function()
      local simulation = game.simulation
      assert(simulation, "Input driver requires a native simulation")
      player = simulation.create_test_player{name = "UI test"}
      simulation_scale = player.display_scale
      simulation.camera_player = player
      simulation.camera_position = {0, 0}
      simulation.camera_zoom = 1
      simulation.hide_cursor = true
      game.tick_paused = false
      player.surface.daytime = 0
      player.surface.freeze_daytime = true
      scenario.setup(player, options)
      if options.viewport then
        for index, point in ipairs(options.markers) do
          local marker = player.gui.screen.add{type = "label", caption = "+", ignored_by_interaction = true}
          marker.location = point
          marker.style.font_color = index == 1 and {1, 0, 1} or {0, 1, 1}
        end
      end
      emit{type = "started", scenario = scenario.name}
    end)
  end,
  update = function()
    if finished then return end
    safely("simulation", function()
      age = age + 1
      for _, hook in pairs(sim_tick_consumers) do
        local ok, err = pcall(remote.call, hook.mod, hook.fn)
        if not ok then
          log('SIM-TICK consumer ' .. hook.mod .. ' failed: ' .. tostring(err))
        end
      end
      for index, action in ipairs(actions) do
        if action.hooks and action.hooks[age] then action.hooks[age](player) end
        if age == action.locate_at then
          if action.before then action.before(player) end
          targets[index] = action.element and locator.prepare(action.element(player)) or {query = action.query}
          if action.drag_to then
            drag_targets[index] = locator.prepare(action.drag_to(player))
          end
        elseif age == action.locate_at + 1 then
          local position = locator.position(targets[index])
          assert(game.simulation.move_cursor{position = position, speed = 1000}, "Cursor did not reach target")
          emit{type = "located", step = action.id, position = position}
        elseif age == action.click_at - 3 and action.control then
          game.simulation.move_cursor{position = {1000, 1000}, speed = 10000}
        elseif age == action.click_at - 1 and action.control then
          local position = locator.position(targets[index])
          assert(game.simulation.move_cursor{position = position, speed = 1000}, "Cursor did not reach the target again")
        elseif age == action.click_at then
          if action.drag_to then
            game.simulation.mouse_down()
          elseif action.control then
            game.simulation.control_press{ control = action.control, notify = true }
            emit{type = "input", action = "control", step = action.id}
          else
            game.simulation.mouse_click()
            emit{type = "input", action = "mouse_click", step = action.id}
          end
        elseif age == action.click_at + 3 and action.drag_to then
          local position = locator.position(drag_targets[index])
          assert(game.simulation.move_cursor{position = position, speed = 1000}, "Cursor did not reach the drag target")
        elseif age == action.click_at + 12 and action.drag_to then
          game.simulation.mouse_up()
          emit{type = "input", action = "mouse_drag", step = action.id}
        elseif age == (action.drag_to and action.click_at + 17 or action.click_at + 5) then
          game.simulation.move_cursor{position = {1000, 1000}, speed = 10000}
          locator.clear(targets[index])
          if drag_targets[index] then
            locator.clear(drag_targets[index])
            drag_targets[index] = nil
          end
          if action.after then action.after(player) end
        end
      end
      if capture_before_at and age == capture_before_at then
        emit{type = "capture-request", role = "before"}
      end
      if age == CHECKPOINT_AT and scenario.before then
        if scenario.reference_title then
          local title = scenario.reference_title(player)
          local reference = player.gui.screen.add{type = "frame", style = "inside_shallow_frame_with_padding"}
          reference.location = {x = options.reference.x, y = options.reference.y}
          reference.style.width = options.reference.width
          reference.style.height = options.reference.height
          reference.add{type = "label", caption = title.caption, style = title.style}
        end
        emit{type = "checkpoint", checks = with_scale_check(scenario.before(player)), frame = scenario.frame(player)}
      elseif age == result_at then
        emit{type = "result", checks = with_scale_check(scenario.checks(player, observed)), frame = scenario.frame and scenario.frame(player)}
        emit{type = "capture-request", role = "after"}
        finished = true
      end
    end)
  end
})
