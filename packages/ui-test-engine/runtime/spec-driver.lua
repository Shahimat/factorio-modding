local OPTIONS = require("run-options")
local SUITE = require("suite")
local PAGE = require("spec-page")
local CAPTURE_HOST = require("capture-host")

local player
local host_age = 0
local failed = false
local runner
local observed = {}
local capture_requested = false

local function emit(event)
  event.protocol, event.run_id, event.tick = 1, OPTIONS.run_id, game.tick
  log("SHM_UI_TEST " .. helpers.table_to_json(event))
end

-- A suite must request the terminal capture; otherwise the phase would hang until the Node timeout.
local function tracked_emit(event)
  if event.type == "capture-request" then capture_requested = true end
  emit(event)
end

local function safely(source, callback)
  local ok, err = pcall(callback)
  if not ok then failed = true; emit{type = "error", source = source, message = tostring(err)} end
end

local host = CAPTURE_HOST.new(OPTIONS, emit)

script.on_event(defines.events.on_gui_click, function(event)
  observed[#observed + 1] = {element = event.element, player_index = event.player_index}
end)

remote.add_interface("shm-ui-test-engine", {
  host_start = function(player_index)
    safely("host", function()
      assert(not game.simulation, "Screenshot host must be an ordinary game")
      player = assert(game.get_player(player_index))
      player.surface.daytime, player.surface.freeze_daytime = 0, true
      player.hide_locked_prototypes_in_factoriopedia = false
      host.start(player)
    end)
  end,
  host_update = function()
    if failed or not player then return end
    safely("host", function()
      host_age = host_age + 1
      if host_age == 30 then player.open_factoriopedia_gui(prototypes.entity["shm-ui-test-scene"]) end
      host.update()
    end)
  end,
  start = function()
    safely("simulation", function()
      assert(OPTIONS.display_scale == 1, "Spec profile currently accepts GUI scale 1 only")
      local simulation = assert(game.simulation)
      player = simulation.create_test_player{name = "E2E"}
      simulation.camera_player, simulation.camera_position, simulation.camera_zoom = player, {0, 0}, 1
      simulation.hide_cursor = true
      game.speed = 1
      game.tick_paused = false
      player.surface.daytime, player.surface.freeze_daytime = 0, true
      local names = {}
      for _, definition in ipairs(SUITE.tests) do names[#names + 1] = definition.name end
      runner = SUITE:runner(PAGE.new(player, tracked_emit, observed, function() return game.tick end, OPTIONS.capture_role))
      emit{type = "started", scenario = SUITE.name, tests = names}
    end)
  end,
  update = function()
    if failed or not runner or runner.reported then return end
    safely("simulation", function()
      runner:update()
      if runner.done then
        runner.reported = true
        if not capture_requested then
          failed = true
          emit{type = "error", source = "spec",
            message = "suite finished without terminal capture; screenshot must be the last operation of the last test or teardown"}
          return
        end
        emit{type = "result", checks = {
          {name = "all declared tests completed", expected = #SUITE.tests, actual = #runner.results},
          {name = "simulation player scale stays stable", expected = 1, actual = player.display_scale},
        }}
      end
    end)
  end,
})
