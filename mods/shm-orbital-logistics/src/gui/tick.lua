-- The per-tick dispatcher of the mod. The game keeps one handler per event
-- per mod: a second `script.on_event` for the same event replaces the first
-- one silently (engine-ui-simulations, 2.1.25), so control.lua subscribes
-- on `on_tick` once and this module calls every step in order. A failing
-- step is reported through its own `report` (the default writes a log line)
-- and does not stop the others. `tools/lib/lua-dialect.ts` rejects a second
-- subscription for the same event in one file.
--
-- In Factoriopedia simulations the mod's on_tick does not tick: the
-- ui-test-engine driver hands the per-tick hooks to the mod through remote
-- (`on_sim_tick`, `on_game_tick` — the same dispatcher).

local tick = {}

--- Шаги тика в порядке вызова: { name, run(event), report = function(err) }.
tick.steps = {}

--- Добавить шаг тика. Вызывается только при загрузке control.lua.
function tick.add(name, run, report)
  tick.steps[#tick.steps + 1] = { name = name, run = run, report = report }
end

--- Сбросить шаги — только для тестов.
function tick.reset()
  tick.steps = {}
end

local function report_failure(step, err)
  if step.report then
    step.report(err)
  elseif log then
    log('OL-TICK-ERROR ' .. step.name .. ': ' .. tostring(err))
  end
end

--- Один тик: все шаги по порядку, каждому передаётся событие. Упавший шаг
--- журналируется, остальные идут. Возвращает число упавших шагов.
function tick.run(event)
  local failed = 0
  for _, step in ipairs(tick.steps) do
    local ok, err = xpcall(step.run, function(message)
      return message .. '\n' .. debug.traceback(message, 2)
    end, event)
    if not ok then
      failed = failed + 1
      report_failure(step, err)
    end
  end
  return failed
end

return tick
