local constants = require('src.gui.modal.shared.constants')

local function assignment(id, card)
  return {reorder_kind = 'assignment', card = card or 4, assignment = id}
end

local function block(index, token, id)
  return {reorder_kind = 'block', card = 4, assignment = id or 7, block = index, block_guard = {token = token, group = ''}}
end

local function fixture(order)
  local s = {saved = {}, starts = {}, moves = {}, restores = {}, interrupts = {}, matches = 0, order = order, accept = true}
  s.forces = {crew = {name = 'crew', index = 1}, visitors = {name = 'visitors', index = 2}}
  local players, windows, states = {}, {}, {}
  local engine = {
    window_open = function(_, key) return states[key] == true end,
    window_element = function(_, key) return windows[key] end,
  }
  local view = {}
  function view.begin(attached, player, frame, hit, source, point)
    assert_true(attached == engine)
    s.starts[player.index] = {hit = hit, point = point, source = source, order = s.order}
    if s.refuse then return nil end
    local session = {frame = frame, index = player.index, origin = frame.location, order = s.order}
    frame.visible = false
    if s.begin_hook then s.begin_hook(player.index, frame) end
    return session
  end
  function view.move(session, raw)
    assert_true(raw == session.frame.location)
    if s.stale_on_move then session.stale = true; return nil end
    return s.target
  end
  function view.restore(session, show)
    assert_nil(s.saved.row_drags and s.saved.row_drags[session.index], 'disarm before touching any native GUI')
    s.restores[#s.restores + 1] = {session.index,show}
    session.frame.location, session.frame.visible = session.origin, show
    if s.restore_hook then s.restore_hook(session.index, session.frame) end
  end
  function view.interrupt_grip(hit, attached)
    assert_true(attached == engine)
    hit.valid = false
    s.interrupts[#s.interrupts + 1] = hit
  end
  local function moved(player, ...)
    assert_true(players[player.index] == player)
    assert_nil(s.saved.row_drags and s.saved.row_drags[player.index])
    s.moves[#s.moves + 1] = {player.index, ...}
  end
  local apply = {
    assignment_move = moved, block_move = moved, click_outside_popup = function() end,
    reorder_matches = function(player, source, expected)
      assert_true(expected == s.starts[player.index].order)
      assert_true(players[player.index] == player)
      assert_eq(source, s.starts[player.index].source)
      s.matches = s.matches + 1
      return s.accept
    end,
  }
  local env = setmetatable({
    storage = s.saved, game = {forces = s.forces, get_player = function(index) return players[index] end},
    defines = {mouse_button_type = {left = 1}}, script = {mod_name = constants.PREFIX},
    require = function(name)
      if name == 'src.gui.modal.shared.apply' then return apply end
      if name == 'src.gui.modal.shared.reorder_view' then return view end
      return require(name)
    end,
  }, {__index = _G})
  function s.peer()
    local api = assert(loadfile(assert(package.searchpath('src.gui.modal.shared.reorder', package.path)), 't', env))()
    api.attach(engine)
    return api
  end
  function s.display_handler(api)
    local handler_env = setmetatable({require = function(name)
      if name == 'src.gui.modal.shared.reorder' then return api end
      if name == 'src.gui.events.guard' then return {wrap = function(_, f) return f end} end
      return require(name)
    end}, {__index = env})
    return assert(loadfile(assert(package.searchpath('src.gui.events.on_display_changed', package.path)), 't', handler_env))().handle
  end
  function s.player(index, source, force)
    local root = {valid = true, visible = true, location = {x = 100, y = 52}, tags = {}}
    local screen = {[constants.NAME] = root}
    local player = {index = index, gui = {screen = screen}, force = force or s.forces.crew, display_scale = 1.5,
      display_resolution = {width = 1920, height = 1080}, opened = root}
    local key = constants.ROOT_KEY .. index
    players[index], windows[key], states[key] = player, root, true
    function screen.add(options)
      assert_nil(screen[options.name])
      local r = {valid = true, visible = false, style = {}, type = options.type, name = options.name, fronts = 0}
      function r.get_mod() return constants.PREFIX end
      function r.bring_to_front() r.fronts = r.fronts + 1 end
      function r.destroy() r.valid = false; screen[r.name] = nil end
      screen[r.name] = r
      return r
    end
    local tags = {reorder_grip = true}
    for k,v in pairs(source) do tags[k] = v end
    local function part(kind, parent, element_tags)
      return {valid = true, type = kind, parent = parent, tags = element_tags, drag_target = root, get_mod = function() return constants.PREFIX end}
    end
    local handle = part('flow', root, tags)
    local hits = part('flow', handle, {})
    local upper = part('flow', hits, {reorder_offset = 4})
    local lower = part('empty-widget', upper, {reorder_offset = 5, reorder_grip = true, assignment = 900})
    local p = {frame = root, grip = handle, upper = upper, hit = lower, player = player}
    function p.event(el) return {element = el, player_index = index, tick = 1, button = 1} end
    function p.start(api, el)
      assert_true(api.press(index, el or lower, {x = 128, y = 96}))
      return screen.shm_ol_reorder_receiver
    end
    function p.move(api, target)
      s.target = target
      root.location = {x = 110, y = 132}
      api.location(p.event(root))
    end
    function p.close() states[key] = false end
    return p
  end
  return s
end

describe('native reorder input', function()
  it('uses the actual pressed band, current parent identity and native screen point; commits only on receiver hover', function()
    local a, b = assignment(11), assignment(44)
    local s = fixture({a,b})
    local p, api = s.player(1,a), s.peer()
    local receiver = p.start(api)
    assert_eq(s.starts[1].point, {x = 128,y = 96})
    assert_eq(s.starts[1].source, a)
    assert_true(s.starts[1].hit == p.hit)
    assert_false(p.frame.visible)
    assert_true(receiver.visible)
    assert_eq(receiver.style.size, {1280,720})
    assert_true(api.click(p.event(p.hit)), 'empty-widget clicks on mouse-down')
    api.hover(p.event(p.upper))
    api.location(p.event(p.upper))
    p.move(api,b)
    assert_eq(receiver.fronts, 2)
    assert_eq(s.moves, {})
    s.restore_hook = function() api.hover(p.event(receiver)) end
    local release = p.event(receiver)
    release.tick = 380
    api.hover(release)
    api.hover(release)
    assert_eq(s.moves, {{1,4,11,44}})
    assert_eq(s.matches, 1)
    assert_true(p.frame.visible)
    assert_eq(p.frame.location, {x = 100,y = 52})
    assert_false(receiver.valid)
    assert_eq(s.interrupts, {})
  end)

  it('passes both physical block guards and aborts a stale registry, retagged source or stale last position', function()
    local a, b = block(3,14), block(1,8)
    local s = fixture({a,b})
    local api = s.peer()
    for _,reason in ipairs({'refused','retagged','position','geometry','force','valid'}) do
      local p = s.player(1,a)
      local r = p.start(api,p.upper)
      p.move(api,b)
      s.accept = reason ~= 'refused'
      if reason == 'retagged' then p.grip.tags.block_guard = {token = 900,group = ''} end
      if reason == 'position' then p.frame.location = {x = 111,y = 132} end
      if reason == 'geometry' then s.target = nil end
      if reason == 'force' then p.player.force = {index = 2} end
      api.hover(p.event(r))
      assert_false(r.valid)
    end
    assert_eq(s.moves, {{1,4,7,3,a.block_guard,1,b.block_guard}})
    assert_eq(s.matches, 2)
  end)

  it('keeps the cursor untouched and does not commit a click, an outside return, another list or an invented target', function()
    local a, b = assignment(1), assignment(3)
    local s = fixture({a,b})
    local p, api = s.player(1,a), s.peer()
    for _,target in ipairs({false,a,assignment(3,90),block(2,3),assignment(88)}) do
      local r = p.start(api,p.grip)
      if target then p.move(api,target) end
      api.hover(p.event(r))
      api.hover(p.event(p.grip))
    end
    assert_eq(s.moves, {})
    assert_eq(s.matches, 0)
    assert_nil(s.saved.row_drags)
  end)

  it('recovers persisted native references on a fresh peer and isolates cancellation and shared-order changes between players', function()
    local a, b = assignment(1), assignment(2)
    local s = fixture({a,b})
    local first, other, api = s.player(1,a), s.player(2,b), s.peer()
    local r1, r2 = first.start(api), other.start(api)
    first.move(api,b)
    other.move(api,a)
    local peer = s.peer()
    assert_true(s.saved.row_drags[1].receiver == r1 and s.saved.row_drags[2].receiver == r2)
    peer.hover(other.event(r1))
    assert_eq(s.moves,{})
    peer.hover(other.event(r2))
    s.accept = false
    api.hover(first.event(r1))
    assert_eq(s.moves,{{2,4,2,1}})
    assert_nil(s.saved.row_drags)
    assert_true(first.frame.visible and other.frame.visible)
    local one, two = first.start(api), other.start(api)
    api.cancel(1)
    assert_false(one.valid)
    assert_true(two.valid and not other.frame.visible)
    api.cancel(2)
    assert_eq(s.interrupts,{first.hit,other.hit})
  end)

  it('replaces the physical input before restoring on interruption or rejection, without reviving a closed or replaced window', function()
    local a, b = assignment(8), assignment(9)
    local s = fixture({a,b})
    local p, api = s.player(1,a), s.peer()
    s.begin_hook = function(index,frame) assert_true(api.internal_gui_event(index,frame)) end
    s.restore_hook = function(index,frame) assert_true(api.internal_gui_event(index,frame)) end
    local r = p.start(api)
    p.move(api,b)
    assert_false(api.internal_gui_event(1,p.frame))
    assert_true(api.closing(1,p.frame))
    api.hover(p.event(r))
    assert_nil(s.saved.row_drags)
    assert_false(p.frame.visible)
    assert_false(p.hit.valid)
    assert_false(r.valid)
    local replaced = s.player(1,a)
    replaced.start(api)
    replaced.close()
    api.cancel(1)
    assert_false(replaced.frame.visible)
    local rejected = s.player(1,a)
    s.refuse = true
    assert_nil(rejected.start(api))
    assert_false(rejected.hit.valid)
    assert_true(rejected.frame.visible)
    assert_eq(s.moves,{})
  end)

  it('revalidates only holds on the edited platform, or only holds in the edited force for a force-wide change', function()
    local a, b = assignment(1), assignment(2)
    local s = fixture({a,b})
    local api = s.peer()
    api.cancel_stale('crew', a.card)
    local first, second = s.player(1,a), s.player(2,b)
    local one, two = first.start(api), second.start(api)
    local visitor = s.player(3,a,s.forces.visitors)
    local other_force = visitor.start(api)
    local elsewhere = assignment(1,17)
    s.order = {elsewhere}
    local other_platform = s.player(4,elsewhere).start(api)

    s.accept = false
    api.cancel_stale('crew', a.card)
    assert_eq(s.matches, 2)
    assert_false(one.valid or two.valid)
    assert_true(other_platform.valid and other_force.valid)
    api.cancel_stale('crew')
    assert_eq(s.matches, 3)
    assert_false(other_platform.valid)
    assert_true(other_force.valid)
    assert_eq(s.moves, {})
  end)

  it('interrupts a stale view on movement but keeps tracking an ordinary nil destination outside the list', function()
    local a, b = assignment(1), assignment(2)
    local s = fixture({a,b})
    local api, p = s.peer(), s.player(1,a)
    local receiver = p.start(api)
    p.move(api,b)
    p.move(api,nil)
    assert_true(receiver.valid and p.hit.valid and not p.frame.visible)
    s.restore_hook = function() assert_false(p.hit.valid, 'release the native capture before showing the window') end
    s.stale_on_move = true
    p.move(api,nil)
    assert_true(p.frame.visible)
    assert_eq(p.frame.location, {x = 100,y = 52})
    assert_false(receiver.valid)
    assert_false(api.hover(p.event(receiver)))
    assert_nil(s.saved.row_drags)
    assert_eq(s.moves, {})
  end)

  it('leaves a foreign receiver untouched on press and replaces an orphaned receiver belonging to this mod', function()
    local a = assignment(8)
    local s = fixture({a})
    local api, p = s.peer(), s.player(1,a)
    local name = 'shm_ol_reorder_receiver'
    local foreign = p.player.gui.screen.add{type = 'sprite-button', name = name}
    foreign.get_mod = function() return 'another-mod' end
    foreign.visible = true
    assert_true(p.start(api) == foreign)
    assert_true(foreign.valid and foreign.visible and p.frame.visible)
    assert_eq(foreign.fronts, 0)
    assert_nil(s.starts[1], 'no snapshot or hidden root on name collision')
    assert_nil(s.saved.row_drags)
    assert_eq(s.interrupts, {p.hit})
    assert_false(api.hover(p.event(foreign)))

    local other = s.player(2,a)
    local orphan = other.player.gui.screen.add{type = 'sprite-button', name = name}
    local receiver = other.start(api)
    assert_false(orphan.valid)
    assert_true(receiver ~= orphan and receiver.visible)
    assert_true(api.hover(other.event(receiver)))
    assert_true(other.frame.visible and foreign.valid)

    local late = s.player(3,a)
    local claimed
    s.begin_hook = function()
      claimed = late.player.gui.screen.add{type = 'sprite-button', name = name}
      claimed.get_mod = foreign.get_mod
    end
    assert_true(late.start(api) == claimed)
    assert_true(claimed.valid and late.frame.visible)
    assert_false(late.hit.valid)
    assert_nil(s.saved.row_drags)
    assert_eq(s.moves, {})
  end)

  it('cleans abandoned sessions and old grip records on cold recovery; idle hovers never inspect incoming GUI elements', function()
    local a = assignment(8)
    local s = fixture({a})
    local p, api = s.player(1,a), s.peer()
    local r = p.start(api)
    s.saved.row_drags[2] = {grip = {}, source = a}
    local loaded = s.peer()
    loaded.reset()
    assert_nil(s.saved.row_drags)
    assert_true(p.frame.visible)
    assert_false(r.valid)
    assert_eq(s.interrupts,{})
    local untouched = setmetatable({}, {__index = function() error('idle handler inspected a GUI element') end})
    loaded.hover(p.event(untouched))
    loaded.location(p.event(untouched))
    assert_false(loaded.click(p.event(untouched)))
    assert_false(loaded.press(1,{valid = true,type = 'sprite-button'}, {x = 0,y = 0}))
    assert_eq(s.moves,{})
  end)

  it('cancels a held drag on display changes, ignores its stale release and does nothing to idle windows or other players', function()
    local a, b = assignment(1), assignment(2)
    local s = fixture({a,b})
    local api = s.peer()
    local resized = s.display_handler(api)
    local p, other = s.player(1,a), s.player(2,a)
    resized({player_index = 1})
    assert_eq(s.restores,{})
    local r, untouched = p.start(api), other.start(api)
    p.move(api,b)
    p.player.display_scale = 2
    resized({player_index = 1})
    assert_false(r.valid)
    assert_false(api.hover(p.event(r)))
    assert_eq(s.moves,{})
    assert_true(p.frame.visible and untouched.valid and not other.frame.visible)
    assert_eq(s.restores,{{1,true}})
  end)
end)
