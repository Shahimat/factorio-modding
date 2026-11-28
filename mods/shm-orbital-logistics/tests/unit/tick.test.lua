local tick = require('src.gui.tick')

describe('the per-tick dispatcher', function()
  it('runs every step in order and passes the event along', function()
    tick.reset()
    local order = {}
    tick.add('first', function(event) order[#order + 1] = 'first:' .. tostring(event) end)
    tick.add('second', function(event) order[#order + 1] = 'second:' .. tostring(event) end)
    assert_eq(tick.run('e'), 0)
    assert_eq(table.concat(order, ','), 'first:e,second:e')
    tick.reset()
  end)

  it('reports a failing step through its own report and keeps the others running', function()
    tick.reset()
    local order, reported = {}, nil
    tick.add('boom', function() error('boom on purpose') end, function(err) reported = err end)
    tick.add('next', function() order[#order + 1] = 'next' end)
    assert_eq(tick.run(), 1)
    assert_eq(order[1], 'next')
    assert_true(type(reported) == 'string' and string.find(reported, 'boom on purpose', 1, true) ~= nil)
    tick.reset()
  end)

  it('logs a failing step that has no report of its own', function()
    tick.reset()
    local logged = nil
    local before = log
    log = function(line) logged = line end
    tick.add('quiet', function() error('silent step') end)
    assert_eq(tick.run(), 1)
    log = before
    assert_true(type(logged) == 'string' and string.find(logged, 'OL-TICK-ERROR quiet', 1, true) ~= nil)
    tick.reset()
  end)
end)
