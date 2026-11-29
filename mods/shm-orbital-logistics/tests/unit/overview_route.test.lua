local route = require('src.gui.overview_route')
local stops = { 'nauvis', 'vulcanus', 'fulgora' }

describe('overview route loop', function()
  it('keeps the schedule order and highlights only the current planet', function()
    for index, name in ipairs(stops) do
      local model = route.build(stops, index, name)
      assert_eq(model.stops, stops)
      assert(model.loop and model.active_stop == index and model.active_leg == nil)
    end
  end)

  it('highlights every leg including the closing one from the last stop to the first', function()
    for from = 1, #stops do
      local to = from % #stops + 1
      local model = route.build(stops, to, nil, stops[from], stops[to])
      assert_eq(model.stops, stops)
      assert(model.loop and model.active_stop == nil and model.active_leg == from)
    end
  end)

  it('repeated stops and identical legs are told apart by the schedule index', function()
    local repeated = { 'nauvis', 'vulcanus', 'nauvis', 'vulcanus' }
    assert(route.build(repeated, 3, 'nauvis').active_stop == 3)
    assert(route.build(repeated, 4, 'nauvis').active_stop == 3)
    assert(route.build(repeated, 4, nil, 'nauvis', 'vulcanus').active_leg == 3)
    assert(route.build(repeated, 1, nil, 'vulcanus', 'nauvis').active_leg == 4)
  end)

  it('an intermediate connection does not change the target or order of a long schedule leg', function()
    local model = route.build({ 'nauvis', 'aquilo' }, 2, nil, 'gleba', 'aquilo', 1)
    assert_eq(model.stops, { 'nauvis', 'aquilo' })
    assert(model.active_leg == 1)
  end)

  it('a manual skip must not pass the destination predecessor off as the real origin', function()
    assert(route.build(stops, 3, nil, 'nauvis', 'fulgora', 1).active_leg == nil)
    assert(route.build(stops, 3, nil, 'nauvis', 'fulgora').active_leg == nil)
  end)

  it('without intermediate flight history and with ambiguous repeated legs it does not guess', function()
    assert(route.build({ 'nauvis', 'aquilo' }, 2, nil, 'gleba', 'aquilo').active_leg == nil)
    assert(route.build({ 'nauvis', 'vulcanus', 'nauvis', 'vulcanus' }, nil, nil, 'nauvis', 'vulcanus').active_leg == nil)
  end)

  it('without a schedule it shows the real place or an open leg without an invented loop', function()
    assert_eq(route.build({}, nil, 'nauvis'), { stops = { 'nauvis' }, loop = false, active_stop = 1 })
    assert_eq(route.build({}, nil, nil, 'vulcanus', 'nauvis'), {
      stops = { 'vulcanus', 'nauvis' }, loop = false, active_leg = 1,
    })
    assert_eq(route.build({}, nil, nil), { stops = {}, loop = false })
  end)

  it('a single stop never depicts a flight to itself, a foreign orbit gets no false highlight', function()
    assert_eq(route.build({ 'nauvis' }, 1, 'nauvis'), { stops = { 'nauvis' }, loop = false, active_stop = 1 })
    assert_eq(route.build(stops, 1, 'aquilo'), { stops = stops, loop = true })
    assert(route.build(stops, nil, nil, 'fulgora', 'nauvis').active_leg == 3)
  end)

  it('a loop that does not fit is a window around the centre, closing into a circle', function()
    -- Ten stops, the centre at the first: three on the left close over the end.
    assert_eq(route.window(10, 1, 3), { 8, 9, 10, 1, 2, 3, 4 })
    -- The centre in the middle of the schedule.
    assert_eq(route.window(10, 5, 3), { 2, 3, 4, 5, 6, 7, 8 })
    -- The centre near the end: three on the right close over the start.
    assert_eq(route.window(10, 9, 3), { 6, 7, 8, 9, 10, 1, 2 })
    -- A narrow header shows fewer stops on each side.
    assert_eq(route.window(10, 5, 1), { 4, 5, 6 })
    assert_eq(route.window(10, 5, 0), { 5 })
    -- Everything that fits in one line is no window.
    assert(route.window(7, 1, 3) == nil)
    assert(route.window(3, 2, 3) == nil)
    -- Without a centre the first stop is the centre.
    assert_eq(route.window(5, nil, 1), { 5, 1, 2 })
  end)
end)
