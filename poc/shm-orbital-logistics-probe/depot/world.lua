-- Ordinary-map capability driver, not a mod GUI acceptance scenario.
local options = require("run-options")
local scenario = require("scenario")
local player
local age = 0
local failed = false

local function emit(event)
  event.protocol, event.run_id, event.tick = 1, options.run_id, game.tick
  log("SHM_UI_TEST " .. helpers.table_to_json(event))
end

local function safely(callback)
  local ok, message = pcall(callback)
  if not ok then
    failed = true
    emit{type = "error", source = "ordinary-world-control", message = tostring(message)}
  end
end

local function capture(role)
  game.take_screenshot{
    player = player, path = "ui-test/" .. role .. ".png",
    show_gui = true, force_render = true, anti_alias = false
  }
  game.set_wait_for_screenshots_to_finish()
  emit{type = "capture", role = role}
end

script.on_event(defines.events.on_player_created, function(event)
  safely(function()
    player = assert(game.get_player(event.player_index))
    scenario.setup(player)
    game.speed = 10
    emit{type = "started", scenario = scenario.name .. "-world"}
  end)
end)

script.on_event(defines.events.on_tick, function()
  if not player or failed then return end
  safely(function()
    age = age + 1
    if scenario.update then scenario.update(age) end
    if age == scenario.capture.before then capture("before")
    elseif age == scenario.result_at then emit{type = "result", checks = scenario.checks()}
    elseif age == scenario.capture.after then capture("after")
    elseif age == scenario.capture.after + 1 then emit{type = "complete"} end
  end)
end)
