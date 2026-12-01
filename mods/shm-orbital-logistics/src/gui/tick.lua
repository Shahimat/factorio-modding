local tick = {}

tick.steps = {}

function tick.add(name, run, report)
  tick.steps[#tick.steps + 1] = { name = name, run = run, report = report }
end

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
