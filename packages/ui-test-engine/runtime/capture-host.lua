local CONSTANTS = require("shared.constants")

local capture_host = {}

local function roles_of(options)
  local roles = options.capture_roles or {options.capture_role}
  assert(#roles > 0, "[capture] before or after role required")
  local seen = {}
  for _, role in ipairs(roles) do
    assert((role == "before" or role == "after") and not seen[role], "[capture] before or after role required")
    seen[role] = true
  end
  return roles, seen
end

function capture_host.new(options, emit)
  local roles, known = roles_of(options)
  assert(type(options.node_port) == "number" and options.node_port % 1 == 0
    and options.node_port >= 1 and options.node_port <= 65535, "[capture] valid Node UDP port required")
  assert(type(options.run_id) == "string" and options.run_id ~= "", "[capture] run identity required")

  local host = {}
  local player
  local wanted = {}
  local saved = {}
  local pending
  local complete_requested = false
  local completed = false

  script.on_event(defines.events.on_udp_packet_received, function(event)
    if not player or game.simulation or completed then return end
    if event.source_port ~= options.node_port or type(event.payload) ~= "string"
      or #event.payload > CONSTANTS.MAX_CAPTURE_PACKET_BYTES then return end
    local ok, packet = pcall(helpers.json_to_table, event.payload)
    if not ok or type(packet) ~= "table" or packet.protocol ~= 1 or packet.run_id ~= options.run_id then return end
    if packet.kind == "capture" then
      if known[packet.role] and not saved[packet.role] then wanted[packet.role] = true end
    elseif packet.kind == "complete" then
      complete_requested = true
    end
  end)

  local function all_saved()
    for _, role in ipairs(roles) do
      if not saved[role] then return false end
    end
    return true
  end

  function host.start(value)
    assert(not game.simulation, "[capture] host must be an ordinary OUTER game")
    assert(value and (not player or player == value), "[capture] host player cannot change")
    player = value
  end

  function host.saved(role)
    return saved[role] == true
  end

  function host.completed()
    return completed
  end

  function host.update()
    if not player or game.simulation or completed then return end
    helpers.recv_udp()
    if pending and pending.tick and game.tick > pending.tick and not saved[pending.role] then
      saved[pending.role] = true
      emit{type = "capture", role = pending.role}
      pending = nil
    end
    if not pending then
      for _, role in ipairs(roles) do
        if wanted[role] and not saved[role] then
          assert(player.display_scale == options.display_scale, "[capture] Outer GUI scale differs from requested scale")
          pending = {role = role}
          game.take_screenshot{
            player = player, path = "ui-test/" .. role .. ".png", show_gui = true,
            show_entity_info = false, anti_alias = false, force_render = true, daytime = 0, hide_clouds = true,
          }
          game.set_wait_for_screenshots_to_finish()
          pending.tick = game.tick
          break
        end
      end
    end
    if complete_requested and all_saved() then
      completed = true
      emit{type = "complete"}
    end
  end

  return host
end

return capture_host
