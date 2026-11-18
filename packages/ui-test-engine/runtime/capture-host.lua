local CONSTANTS = require("shared.constants")

local capture_host = {}

function capture_host.new(options, emit)
  assert(options.capture_role == "before" or options.capture_role == "after", "[capture] before or after role required")
  assert(type(options.node_port) == "number" and options.node_port % 1 == 0
    and options.node_port >= 1 and options.node_port <= 65535, "[capture] valid Node UDP port required")
  assert(type(options.run_id) == "string" and options.run_id ~= "", "[capture] run identity required")

  local host = {}
  local player
  local queued = false
  local started = false
  local writer_tick
  local captured = false
  local complete_requested = false
  local completed = false

  -- Этот handler регистрируется при загрузке control.lua в каждом мире.
  -- Только OUTER вызывает start/update; у INNER нет игрока этого host.
  script.on_event(defines.events.on_udp_packet_received, function(event)
    if not player or game.simulation or completed then return end
    if event.source_port ~= options.node_port or type(event.payload) ~= "string"
      or #event.payload > CONSTANTS.MAX_CAPTURE_PACKET_BYTES then return end
    local ok, packet = pcall(helpers.json_to_table, event.payload)
    if not ok or type(packet) ~= "table" or packet.protocol ~= 1 or packet.run_id ~= options.run_id then return end
    if packet.kind == "capture" then
      if packet.role == options.capture_role and not started then queued = true end
    elseif packet.kind == "complete" then
      complete_requested = true
    end
  end)

  function host.start(value)
    assert(not game.simulation, "[capture] host must be an ordinary OUTER game")
    assert(value and (not player or player == value), "[capture] host player cannot change")
    player = value
  end

  function host.update()
    if not player or game.simulation or completed then return end
    helpers.recv_udp()
    if writer_tick and game.tick > writer_tick and not captured then
      captured = true
      emit{type = "capture", role = options.capture_role}
    end
    if queued and not started then
      assert(player.display_scale == options.display_scale, "Outer GUI scale differs from requested scale")
      started = true
      game.take_screenshot{
        player = player, path = "ui-test/" .. options.capture_role .. ".png", show_gui = true,
        show_entity_info = false, anti_alias = false, force_render = true, daytime = 0, hide_clouds = true,
      }
      game.set_wait_for_screenshots_to_finish()
      writer_tick = game.tick
    end
    if complete_requested and captured then
      completed = true
      emit{type = "complete"}
    end
  end

  return host
end

return capture_host
