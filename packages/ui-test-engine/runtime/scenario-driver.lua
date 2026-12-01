-- require допустим только при загрузке control.lua, не внутри callbacks.
local options = require("run-options")
local scenario = require("scenario")
local locator = require("locator")
local capture_host = require("capture-host")
local player
local simulation_scale
local age = 0
local finished = false
local host_age = 0
local host_failed = false
local observed = {}
local targets = {}
-- The second element of a drag step: where the button goes up.
local drag_targets = {}
local capture_at = scenario.capture or {before = 120, after = 420}
local actions = scenario.actions or {{locate_at = 120, click_at = 150, query = scenario.target}}

script.on_event(defines.events.on_gui_click, function(event)
  local element = event.element
  if element and element.valid then
    -- The cursor point lets a scenario check where a popup had to open.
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

local host = options.capture_role and capture_host.new(options, emit) or nil

local function safely(source, callback)
  local ok, err = pcall(callback)
  if not ok then
    finished = true
    host_failed = true
    emit{type = "error", source = source, message = tostring(err) .. " [native events: " .. helpers.table_to_json(observed) .. "]"}
  end
end

local function capture(role)
  -- Снимок делает OUTER game: capture из simulation не включает её GUI.
  assert(player.display_scale == options.display_scale, "Outer GUI display scale does not match the requested scale")
  game.take_screenshot{
    player = player,
    path = "ui-test/" .. role .. ".png",
    show_gui = true,
    show_entity_info = false,
    anti_alias = false,
    force_render = true,
    daytime = 0,
    hide_clouds = true
  }
  game.set_wait_for_screenshots_to_finish()
  emit{type = "capture", role = role}
end

local function with_scale_check(checks)
  -- Test player reports its own scale (1 on the checked build), not the outer
  -- rendered GUI scale. The PNG oracle independently measures the latter.
  checks[#checks + 1] = {name = "simulation player scale stays stable", expected = simulation_scale, actual = player.display_scale}
  return checks
end

local sim_tick_consumers = {}

remote.add_interface("shm-ui-test-engine", {
  --- Generic per-tick hook for consumer mods inside the simulation: Factorio
  --- does not fire mod on_tick/on_nth_tick in Factoriopedia simulations, so
  --- consumers register a remote function and the driver calls it per tick.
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
      if host then host.start(player) end
    end)
  end,
  host_update = function()
    if not player or host_failed then return end
    safely("host", function()
      host_age = host_age + 1
      if host_age == 30 then
        player.open_factoriopedia_gui(prototypes.entity["shm-ui-test-scene"])
      elseif not host and host_age == capture_at.before then
        capture("before")
      elseif not host and host_age == capture_at.after then
        capture("after")
      elseif not host and host_age == capture_at.after + 1 then
        -- Новый тик после ожидания screenshot writer, не преждевременный итог.
        emit{type = "complete"}
      end
      if host then host.update() end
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
      if options.capture_role == "before" then
        emit{type = "result", checks = with_scale_check{
          {name = "baseline GUI root is valid", expected = true, actual = player.gui.screen.valid}
        }}
        emit{type = "capture-request", role = "before"}
        finished = true
      end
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
        -- Late hooks of a step — tick -> function(player): a step can act
        -- long after its own click (close a window the click opened, give
        -- a layout time to settle before the next step finds its target).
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
          -- A fresh approach for a key: the cursor leaves the element it
          -- rested on (it may have been destroyed since) and comes to the
          -- target again, so the target raises its hover.
          game.simulation.move_cursor{position = {1000, 1000}, speed = 10000}
        elseif age == action.click_at - 1 and action.control then
          local position = locator.position(targets[index])
          assert(game.simulation.move_cursor{position = position, speed = 1000}, "Cursor did not reach the target again")
        elseif age == action.click_at then
          if action.drag_to then
            -- A press-and-hold drag: the button goes down on the target of
            -- the step, the cursor moves to the second element, the button
            -- goes up there — one input event for the whole gesture.
            game.simulation.mouse_down()
          elseif action.control then
            -- A control of the game (a key) pressed with the cursor on the
            -- target: the only way to send a key; the mods are notified.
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
          -- The button goes up with the cursor resting on the target for a
          -- few ticks: the game raises the hover of the element under the
          -- cursor at the release.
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
      if age == 120 and scenario.before then
        if scenario.reference_title then
          local title = scenario.reference_title(player)
          local reference = player.gui.screen.add{type = "frame", style = "inside_shallow_frame_with_padding"}
          reference.location = {x = options.reference.x, y = options.reference.y}
          reference.style.width = options.reference.width
          reference.style.height = options.reference.height
          reference.add{type = "label", caption = title.caption, style = title.style}
        end
        emit{type = "checkpoint", checks = with_scale_check(scenario.before(player)), frame = scenario.frame(player)}
      elseif age == (scenario.result_at or 240) then
        emit{type = "result", checks = with_scale_check(scenario.checks(player, observed)), frame = scenario.frame and scenario.frame(player)}
        if options.capture_role == "after" then emit{type = "capture-request", role = "after"} end
        finished = true
      end
    end)
  end
})
