local CAPTURE_HOST = require("capture-host")
local CONSTANTS = require("shared.constants")
local SPEC = require("spec")

local function environment(settings)
  settings = settings or {}
  local result = {
    options = {capture_role = settings.role or "after", capture_roles = settings.roles, node_port = 45678, run_id = "phase-run", display_scale = 1},
    events = {}, shots = {}, handlers = {}, interfaces = {}, decoded = {}, decode_calls = 0, polls = 0, waits = 0,
    opens = 0, clicks = 0, cursor_moves = 0, packet_index = 0,
  }
  result.player = {valid = true, index = 1, display_scale = 1, surface = {},
    gui = {screen = {valid = true, children = {}}}}
  result.player.open_factoriopedia_gui = function() result.opens = result.opens + 1 end
  defines = {events = {on_udp_packet_received = 10, on_gui_click = 11}}
  script = {on_event = function(name, callback) result.handlers[name] = callback end}
  remote = {add_interface = function(name, methods) result.interfaces[name] = methods end}
  prototypes = {entity = {["shm-ui-test-scene"] = {}}}
  game = {
    tick = 0,
    get_player = function() return result.player end,
    take_screenshot = function(options) result.shots[#result.shots + 1] = options end,
    set_wait_for_screenshots_to_finish = function() result.waits = result.waits + 1 end,
  }
  helpers = {
    recv_udp = function() result.polls = result.polls + 1 end,
    json_to_table = function(payload)
      result.decode_calls = result.decode_calls + 1
      if result.decoded[payload] == nil then error("malformed JSON") end
      return result.decoded[payload]
    end,
    table_to_json = function(event) result.events[#result.events + 1] = event; return "{}" end,
  }
  log = function() end
  function result.emit(event) result.events[#result.events + 1] = event end
  function result.receive(packet, source_port)
    result.packet_index = result.packet_index + 1
    local payload = "packet-" .. result.packet_index
    result.decoded[payload] = packet
    result.handlers[defines.events.on_udp_packet_received]{source_port = source_port or result.options.node_port, payload = payload}
  end
  function result.capture(role)
    result.receive{protocol = 1, run_id = result.options.run_id, kind = "capture", role = role or result.options.capture_role}
  end
  function result.complete()
    result.receive{protocol = 1, run_id = result.options.run_id, kind = "complete"}
  end
  function result.update(tick)
    game.tick = tick
    result.host.update()
  end
  function result.count(kind)
    local count = 0
    for _, event in ipairs(result.events) do if event.type == kind then count = count + 1 end end
    return count
  end
  if settings.with_host ~= false then result.host = CAPTURE_HOST.new(result.options, result.emit) end
  return result
end

local function with_modules(overrides, callback)
  local previous = {}
  for name, value in pairs(overrides) do
    previous[name] = {package.loaded[name]}
    package.loaded[name] = value
  end
  local ok, err = pcall(callback)
  for name, value in pairs(previous) do package.loaded[name] = value[1] end
  if not ok then error(err, 0) end
end

local function scenario_for(fixture)
  local scenario = {name = "counter", target = {type = "text-button", text = "CLICK-UI"}}
  scenario.setup = function() fixture.value = "0"; fixture.setups = (fixture.setups or 0) + 1 end
  scenario.checks = function(_, observed)
    fixture.assertions = (fixture.assertions or 0) + 1
    return {
      {name = "clicked", expected = "1", actual = fixture.value},
      {name = "real event", expected = "fixture", actual = observed[1] and observed[1].owner},
    }
  end
  return scenario
end

local function inner_game(fixture)
  game.simulation = {
    create_test_player = function() return fixture.player end,
    get_widget_position = function() return {x = 1, y = 2} end,
    move_cursor = function() fixture.cursor_moves = fixture.cursor_moves + 1; return true end,
    mouse_click = function()
      fixture.clicks = fixture.clicks + 1
      fixture.value = "1"
      fixture.handlers[defines.events.on_gui_click]{
        element = {valid = true, name = "counter", get_mod = function() return "fixture" end},
        player_index = 1, tick = game.tick,
      }
    end,
  }
end

describe("terminal OUTER screenshot host", function()
  it("ignores packets and never polls before OUTER start or inside INNER", function()
    local fixture = environment()
    fixture.capture()
    fixture.complete()
    fixture.update(1)
    assert_eq(fixture.polls, 0)
    assert_eq(fixture.shots, {})
    game.simulation = {}
    assert_error(function() fixture.host.start(fixture.player) end, "OUTER")
    fixture.capture()
    fixture.update(2)
    assert_eq(fixture.polls, 0)
    game.simulation = nil
    fixture.host.start(fixture.player)
    fixture.update(3)
    assert_eq(fixture.shots, {})
    assert_eq(fixture.events, {})
  end)

  it("rejects malformed, oversized, foreign and conflicting-role packets safely", function()
    local fixture = environment()
    fixture.host.start(fixture.player)
    local invalid = {
      {protocol = 2, run_id = "phase-run", kind = "capture", role = "after"},
      {protocol = 1, run_id = "wrong-run", kind = "capture", role = "after"},
      {protocol = 1, run_id = "phase-run", kind = "capture", role = "before"},
      {protocol = 1, run_id = "phase-run", kind = "capture", role = "../../other"},
      {protocol = 1, run_id = "phase-run", kind = "capture"},
      {protocol = 1, run_id = "phase-run", kind = "other", role = "after"},
      {},
      false,
      7,
    }
    for _, packet in ipairs(invalid) do fixture.receive(packet) end
    fixture.receive({protocol = 1, run_id = "phase-run", kind = "capture", role = "after"}, 12345)
    local handler = fixture.handlers[defines.events.on_udp_packet_received]
    handler{source_port = fixture.options.node_port, payload = "malformed"}
    handler{source_port = fixture.options.node_port, payload = 123}
    local decoded = fixture.decode_calls
    handler{source_port = fixture.options.node_port, payload = string.rep("x", CONSTANTS.MAX_CAPTURE_PACKET_BYTES + 1)}
    assert_eq(fixture.decode_calls, decoded)
    fixture.update(5000)
    assert_eq(fixture.shots, {})
    assert_eq(fixture.events, {})
    fixture.capture()
    fixture.update(5001)
    assert_eq(#fixture.shots, 1)
  end)

  it("deduplicates retries and reports capture only on a later outer tick after the writer", function()
    local fixture = environment()
    fixture.host.start(fixture.player)
    for _ = 1, 10 do fixture.capture() end
    assert_eq(fixture.shots, {})
    fixture.update(20)
    assert_eq(#fixture.shots, 1)
    assert_eq(fixture.waits, 1)
    assert_eq(fixture.events, {})
    assert_eq(fixture.shots[1], {
      player = fixture.player, path = "ui-test/after.png", show_gui = true,
      show_entity_info = false, anti_alias = false, force_render = true, daytime = 0, hide_clouds = true,
    })
    fixture.capture()
    fixture.update(20)
    assert_eq(fixture.events, {})
    fixture.update(21)
    assert_eq(fixture.events, {{type = "capture", role = "after"}})
    for tick = 22, 40 do fixture.capture(); fixture.update(tick) end
    assert_eq(#fixture.shots, 1)
    assert_eq(fixture.count("capture"), 1)
    assert_eq(fixture.count("complete"), 0)
    fixture.complete()
    fixture.complete()
    fixture.update(41)
    assert_eq(fixture.events[2], {type = "complete"})
    local polls = fixture.polls
    fixture.complete()
    fixture.capture()
    fixture.update(42)
    assert_eq(fixture.polls, polls)
    assert_eq(fixture.count("complete"), 1)
  end)

  it("queues early complete but cannot finish before a capture and its writer boundary", function()
    local fixture = environment{role = "before"}
    fixture.host.start(fixture.player)
    fixture.complete()
    fixture.update(90000)
    assert_eq(fixture.events, {})
    fixture.capture("after")
    fixture.update(90001)
    assert_eq(fixture.shots, {})
    fixture.capture("before")
    fixture.update(90002)
    assert_eq(fixture.shots[1].path, "ui-test/before.png")
    assert_eq(fixture.events, {})
    fixture.update(90003)
    assert_eq(fixture.events, {{type = "capture", role = "before"}, {type = "complete"}})
  end)

  it("serves both screenshots of one process by request and completes after the second", function()
    local fixture = environment{roles = {"before", "after"}}
    fixture.host.start(fixture.player)
    fixture.update(10)
    assert_eq(fixture.shots, {})
    fixture.capture("before")
    fixture.complete()
    fixture.update(11)
    assert_eq(#fixture.shots, 1)
    assert_eq(fixture.shots[1].path, "ui-test/before.png")
    fixture.update(12)
    assert_eq(fixture.events, {{type = "capture", role = "before"}})
    fixture.update(13)
    assert_eq(#fixture.shots, 1)
    assert_eq(fixture.count("complete"), 0)
    fixture.capture("after")
    fixture.update(14)
    assert_eq(#fixture.shots, 2)
    assert_eq(fixture.shots[2].path, "ui-test/after.png")
    fixture.update(15)
    assert_eq(fixture.events[2], {type = "capture", role = "after"})
    assert_eq(fixture.events[3], {type = "complete"})
    assert_eq(fixture.count("complete"), 1)
  end)

  it("polls only in OUTER and keeps the scalar display scale guard", function()
    local fixture = environment()
    fixture.host.start(fixture.player)
    game.simulation = {}
    fixture.capture()
    fixture.update(1)
    assert_eq(fixture.polls, 0)
    game.simulation = nil
    fixture.player.display_scale = 2
    fixture.capture()
    assert_error(function() fixture.update(2) end, "scale")
    assert_eq(fixture.shots, {})
    assert_eq(fixture.events, {})
  end)

  it("never reports or retries a capture after screenshot writer failure", function()
    local fixture = environment()
    fixture.host.start(fixture.player)
    game.set_wait_for_screenshots_to_finish = function() error("writer failure") end
    fixture.capture()
    assert_error(function() fixture.update(10) end, "writer failure")
    fixture.complete()
    fixture.capture()
    fixture.update(11)
    assert_eq(#fixture.shots, 1)
    assert_eq(fixture.events, {})
  end)

  it("validates the configured capture role, phase identity and Node port", function()
    local fixture = environment()
    for _, port in ipairs({0, 65536, 1.5, "123"}) do
      fixture.options.node_port = port
      assert_error(function() CAPTURE_HOST.new(fixture.options, fixture.emit) end, "port")
    end
    fixture.options.node_port = 123
    fixture.options.capture_role = "invalid"
    assert_error(function() CAPTURE_HOST.new(fixture.options, fixture.emit) end, "role")
    fixture.options.capture_role = "after"
    for _, roles in ipairs({{"before", "before"}, {"after", "other"}, {}}) do
      fixture.options.capture_roles = roles
      assert_error(function() CAPTURE_HOST.new(fixture.options, fixture.emit) end, "role")
    end
    fixture.options.capture_roles = {"before", "after"}
    fixture.options.run_id = ""
    assert_error(function() CAPTURE_HOST.new(fixture.options, fixture.emit) end, "identity")
  end)
end)

describe("terminal capture driver integration without Factorio", function()
  it("requests the before screenshot at the scenario age and the after screenshot right after the result", function()
    local fixture = environment{with_host = false}
    fixture.options.capture_roles = {"before", "after"}
    local scenario = scenario_for(fixture)
    scenario.capture = {before = 180}
    inner_game(fixture)
    with_modules({["run-options"] = fixture.options, scenario = scenario, ["scenario-driver"] = false}, function()
      require("scenario-driver")
      local driver = fixture.interfaces["shm-ui-test-engine"]
      driver.start()
      for tick = 1, 240 do game.tick = tick; driver.update() end
      local kinds = {}
      for _, event in ipairs(fixture.events) do
        kinds[#kinds + 1] = event.type .. (event.role and ":" .. event.role or "") .. "@" .. event.tick
      end
      assert_eq(kinds, {
        "started@0", "located@121", "input@150", "capture-request:before@180", "result@240", "capture-request:after@240",
      })
      assert_eq(fixture.clicks, 1)
      assert_eq(fixture.polls, 0)
      assert_eq(fixture.count("complete"), 0)
      assert_eq(fixture.count("capture"), 0)
    end)
  end)

  it("keeps main scenario native actions, provenance and result before its terminal request", function()
    local fixture = environment{with_host = false}
    inner_game(fixture)
    with_modules({["run-options"] = fixture.options, scenario = scenario_for(fixture), ["scenario-driver"] = false}, function()
      require("scenario-driver")
      local driver = fixture.interfaces["shm-ui-test-engine"]
      driver.start()
      for tick = 1, 500 do game.tick = tick; driver.update() end
      assert_eq(fixture.clicks, 1)
      assert_eq(fixture.cursor_moves, 2)
      assert_eq(fixture.assertions, 1)
      assert_eq(fixture.count("located"), 1)
      assert_eq(fixture.count("input"), 1)
      assert_eq(fixture.count("result"), 1)
      assert_eq(fixture.count("capture-request"), 1)
      assert_eq(fixture.polls, 0)
      assert_eq(fixture.events[#fixture.events].role, "after")
      assert_eq(fixture.events[#fixture.events - 1].type, "result")
      assert_eq(fixture.events[#fixture.events - 1].checks[2].actual, "fixture")
      assert_eq(fixture.count("complete"), 0)
    end)
  end)

  it("takes no timer screenshot: the host waits for INNER requests over UDP", function()
    local fixture = environment{with_host = false}
    fixture.options.capture_roles = {"before", "after"}
    with_modules({["run-options"] = fixture.options, scenario = scenario_for(fixture), ["scenario-driver"] = false}, function()
      require("scenario-driver")
      local driver = fixture.interfaces["shm-ui-test-engine"]
      driver.host_start(1)
      for tick = 1, 20000 do game.tick = tick; driver.host_update() end
      assert_eq(fixture.opens, 1)
      assert_eq(fixture.shots, {})
      assert_eq(fixture.count("complete"), 0)
      assert_eq(fixture.count("error"), 0)
      assert_eq(fixture.polls, 20000)
    end)
  end)

  it("turns a missed host deadline into a named error instead of a timer screenshot", function()
    local fixture = environment{with_host = false}
    fixture.options.capture_roles = {"before", "after"}
    local scenario = scenario_for(fixture)
    scenario.capture = {before = 180}
    scenario.deadline = {before = 300, complete = 500}
    with_modules({["run-options"] = fixture.options, scenario = scenario, ["scenario-driver"] = false}, function()
      require("scenario-driver")
      local driver = fixture.interfaces["shm-ui-test-engine"]
      driver.host_start(1)
      for tick = 1, 299 do game.tick = tick; driver.host_update() end
      assert_eq(fixture.count("error"), 0)
      game.tick = 300
      driver.host_update()
      assert_eq(#fixture.shots, 0)
      assert_eq(fixture.count("error"), 1)
      assert_eq(fixture.events[#fixture.events].source, "host")
      assert_eq(string.find(fixture.events[#fixture.events].message, "before screenshot was not saved by host tick 300", 1, true) ~= nil, true)
      for tick = 301, 600 do game.tick = tick; driver.host_update() end
      assert_eq(fixture.count("error"), 1)
      assert_eq(fixture.count("complete"), 0)
    end)

    local slow = environment{with_host = false}
    slow.options.capture_roles = {"before", "after"}
    scenario = scenario_for(slow)
    scenario.capture = {before = 180}
    scenario.deadline = {before = 300, complete = 500}
    with_modules({["run-options"] = slow.options, scenario = scenario, ["scenario-driver"] = false}, function()
      require("scenario-driver")
      local driver = slow.interfaces["shm-ui-test-engine"]
      driver.host_start(1)
      for tick = 1, 289 do game.tick = tick; driver.host_update() end
      slow.capture("before")
      for tick = 290, 499 do game.tick = tick; driver.host_update() end
      assert_eq(#slow.shots, 1)
      assert_eq(slow.count("capture"), 1)
      assert_eq(slow.count("error"), 0)
      game.tick = 500
      driver.host_update()
      assert_eq(slow.count("error"), 1)
      assert_eq(string.find(slow.events[#slow.events].message, "did not complete by host tick 500", 1, true) ~= nil, true)
    end)
  end)

  it("rejects a scenario whose before capture or deadline cannot be met", function()
    for _, case in ipairs({
      {capture = {before = 240}, fragment = "capture.before"},
      {capture = {before = 0}, fragment = "capture.before"},
      {capture = {before = 120}, checkpoint = true, fragment = "capture.before"},
      {deadline = {before = 300}, fragment = "before deadline"},
    }) do
      local fixture = environment{with_host = false}
      local scenario = scenario_for(fixture)
      if case.checkpoint then scenario.before = function() return {} end end
      scenario.capture = case.capture
      scenario.deadline = case.deadline
      with_modules({["run-options"] = fixture.options, scenario = scenario, ["scenario-driver"] = false}, function()
        assert_error(function() require("scenario-driver") end, case.fragment)
      end)
    end
    local fixture = environment{with_host = false}
    fixture.options.node_port = nil
    with_modules({["run-options"] = fixture.options, scenario = scenario_for(fixture), ["scenario-driver"] = false}, function()
      assert_error(function() require("scenario-driver") end, "capture bridge")
    end)
  end)

  it("uses UDP rather than fixed outer capture clocks for paired scenario and spec hosts", function()
    for _, name in ipairs({"scenario-driver", "spec-driver"}) do
      local fixture = environment{with_host = false}
      with_modules({
        ["run-options"] = fixture.options, scenario = scenario_for(fixture), suite = {tests = {}}, [name] = false,
      }, function()
        require(name)
        local driver = fixture.interfaces["shm-ui-test-engine"]
        driver.host_start(1)
        for tick = 1, 1500 do game.tick = tick; driver.host_update() end
        assert_eq(fixture.opens, 1)
        assert_eq(fixture.shots, {})
        assert_eq(fixture.count("complete"), 0)
        fixture.capture()
        game.tick = 1501
        driver.host_update()
        assert_eq(#fixture.shots, 1)
        assert_eq(fixture.count("capture"), 0)
        game.tick = 1502
        driver.host_update()
        assert_eq(fixture.count("capture"), 1)
        fixture.complete()
        game.tick = 1503
        driver.host_update()
        assert_eq(fixture.count("complete"), 1)
      end)
    end
  end)

  it("emits spec results after a terminal request without inner complete or UDP", function()
    local fixture = environment{with_host = false}
    local suite = SPEC.new{name = "terminal"}
    suite.test("holds", function(page)
      suite.expect(true):toBe(true)
      page:screenshot{name = "after"}
    end)
    inner_game(fixture)
    with_modules({["run-options"] = fixture.options, suite = suite, ["spec-driver"] = false}, function()
      require("spec-driver")
      local driver = fixture.interfaces["shm-ui-test-engine"]
      driver.start()
      for tick = 1, 100 do game.tick = tick; driver.update() end
      assert_eq(game.speed, 1)
      assert_eq(fixture.polls, 0)
      assert_eq(fixture.count("capture-request"), 1)
      assert_eq(fixture.count("test-end"), 1)
      assert_eq(fixture.count("result"), 1)
      assert_eq(fixture.count("complete"), 0)
      assert_eq(fixture.count("capture"), 0)
      assert_eq(fixture.events[#fixture.events].checks[2].actual, 1)
      for _, event in ipairs(fixture.events) do
        assert_eq(event.protocol, 1)
        assert_eq(event.run_id, fixture.options.run_id)
      end
    end)
  end)
end)
