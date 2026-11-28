local CONSTANTS = require("gui-engine.shared.constants")
local VALUE = require("gui-engine.value")
local STORE = require("gui-engine.store")
local BINDING = require("gui-engine.binding")
local EVENTS = require("gui-engine.events")

local component = {}

function component.state()
  return {version = CONSTANTS.SCHEMA_VERSION, next_id = 1, instances = {}, roots = {}}
end

function component.define(registry, name, definition)
  assert(type(name) == "string" and registry[name] == nil, "[gui-engine] unique component name required")
  assert(type(definition) == "table" and definition.extends == nil, "[gui-engine] component inheritance is not supported")
  assert((definition.view ~= nil) ~= (definition.render ~= nil), "[gui-engine] provide view or render")
  assert(definition.render == nil or type(definition.render) == "function", "[gui-engine] render must be a function")
  assert(definition.state == nil or type(definition.state) == "table", "[gui-engine] state table required")
  assert(definition.on_create == nil or type(definition.on_create) == "function", "[gui-engine] on_create must be a function")
  assert(definition.on_destroy == nil or type(definition.on_destroy) == "function", "[gui-engine] on_destroy must be a function")
  assert(definition.version == nil or (type(definition.version) == "number" and definition.version >= 1 and definition.version % 1 == 0),
    "[gui-engine] positive component version required")
  VALUE.copy(definition.state or {})
  BINDING.props(definition.props)
  for event, action in pairs(definition.events or {}) do
    assert(type(event) == "string" and type(action) == "string" and type((definition.actions or {})[action]) == "function",
      "[gui-engine] event action is not defined")
  end
  registry[name] = definition
end

function component.new(state, data, adapter, definitions)
  assert(state.version == CONSTANTS.SCHEMA_VERSION, "[gui-engine] unsupported storage schema")
  local engine = {state = state, adapter = adapter, definitions = definitions}
  local subscriptions = EVENTS.new()
  local depth = 0
  local rendering = false
  local refreshing = false
  local removing = {}
  local refresh_instance
  local reconcile
  local dispose_node
  local create_instance
  local invoke
  local context

  local function writable()
    assert(not rendering, "[gui-engine] render and binding mappers must not mutate state")
  end

  engine.store = STORE.new(data, writable)
  -- Восстановление локальных индексов: без defaults/hooks/GUI и записей в state.
  for _, id in ipairs(VALUE.keys(state.instances)) do
    local record = state.instances[id]
    if definitions[record.type] then subscriptions:add(id, definitions[record.type]) end
  end

  local function get(id)
    local record = state.instances[id]
    assert(record and not removing[id], "[gui-engine] component no longer exists")
    return record
  end

  local function root_of(record) return state.instances[record.root] end

  local function element_of(node)
    if not node then return nil end
    if node.kind == "component" then
      local child = state.instances[node.id]
      return child and element_of(child.view) or nil
    end
    return node.element
  end

  local function resolved_props(record, paths)
    local definition = assert(definitions[record.type], "[gui-engine] component definition missing")
    return BINDING.resolve(VALUE.merge(definition.props, record.props), {}, engine.store, paths)
  end

  local function transaction(callback)
    writable()
    depth = depth + 1
    local ok, result = pcall(callback)
    depth = depth - 1
    if not ok then error(result, 0) end
    if depth == 0 then engine:refresh() end
    return result
  end

  context = function(record, props)
    local result = {id = record.id, player_index = record.player_index, props = VALUE.readonly(props)}
    function result:get(name) return VALUE.copy(get(record.id).state[name]) end
    function result:set(name, item)
      writable()
      assert(type(name) == "string" and name ~= "", "[gui-engine] state name required")
      local current = get(record.id)
      local copied = VALUE.copy(item)
      if VALUE.equal(current.state[name], copied) then return false end
      current.state[name] = copied
      if depth == 0 and current.view then engine:refresh() end
      return true
    end
    function result:store()
      assert(not rendering, "[gui-engine] render must use props or bindings for model dependencies")
      return engine.store
    end
    function result:element()
      assert(not rendering, "[gui-engine] render must not inspect existing GUI")
      return element_of(get(record.id).view)
    end
    function result:open() return engine:open(record.root) end
    function result:close() return engine:close(record.root) end
    function result:emit(name, payload)
      local current = get(record.id)
      local action = (current.outputs or {})[name]
      if action then
        assert(current.parent ~= nil, "[gui-engine] root has no parent event receiver")
        invoke(get(current.parent), action, {source = current.key, payload = VALUE.copy(payload)})
      end
    end
    return result
  end

  invoke = function(record, action, event)
    local definition = assert(definitions[record.type], "[gui-engine] component definition missing")
    local handler = (definition.actions or {})[action]
    assert(type(handler) == "function", "[gui-engine] action is not defined: " .. tostring(action))
    handler(context(record, resolved_props(record, {})), event)
  end

  create_instance = function(name, parent, host, props, key, outputs)
    local definition = assert(definitions[name], "[gui-engine] unknown component: " .. tostring(name))
    local id = state.next_id
    local record = {
      id = id, type = name, key = key, parent = parent and parent.id or nil,
      root = parent and parent.root or id,
      player_index = parent and parent.player_index or adapter.owner(host),
      host = host, props = BINDING.props(props), outputs = VALUE.copy(outputs or {}),
      state = VALUE.copy(definition.state or {}), children = {}, dependencies = {}, renders = 0,
    }
    state.next_id = id + 1
    state.instances[id] = record
    subscriptions:add(id, definition)
    if definition.on_create then
      local ok, message = pcall(definition.on_create, context(record, resolved_props(record, {})))
      if not ok then
        subscriptions:remove(id)
        state.instances[id] = nil
        error(message, 0)
      end
    end
    return record
  end

  local function destroy_instance(id)
    local record = get(id)
    subscriptions:remove(id)
    -- Hook видит собственный state, но новые события уже не доставляются.
    local definition = definitions[record.type]
    if definition and definition.on_destroy then
      definition.on_destroy(context(record, resolved_props(record, {})))
    end
    removing[id] = true
    dispose_node(record.view)
    state.instances[id] = nil
    state.roots[id] = nil
    removing[id] = nil
  end

  dispose_node = function(node)
    if not node then return end
    if node.kind == "component" then
      if state.instances[node.id] then destroy_instance(node.id) end
    else
      for _, child in ipairs(node.children) do dispose_node(child) end
      adapter.destroy(node.element)
    end
  end

  local function node_key(specification, index)
    local key = specification.key
    if specification.component then
      assert(type(key) == "string" or type(key) == "number", "[gui-engine] child component requires a stable key")
    end
    key = key == nil and index or key
    assert(type(key) == "string" or type(key) == "number", "[gui-engine] invalid node key")
    return type(key) .. ":" .. tostring(key)
  end

  local function evaluate(item, ctx, paths)
    rendering = true
    local ok, result = pcall(BINDING.resolve, item, ctx, engine.store, paths)
    rendering = false
    if not ok then error(result, 0) end
    return VALUE.copy(result)
  end

  --- Поля создания описания native-узла — ровно те, по которым решается
  --- пересоздание. Оцениваются отдельно, чтобы приговорить старого ребёнка
  --- до того, как родитель начнёт создавать новых.
  local function creation_options(owner, specification, ctx, paths, path)
    local options = {}
    for key in pairs(CONSTANTS.CREATION_KEYS) do
      if specification[key] ~= nil then options[key] = evaluate(specification[key], ctx, paths) end
    end
    options.name = options.name or ("shm-gui-" .. owner.id .. "-" .. path)
    if options.type == "choose-elem-button" then
      for key in pairs(CONSTANTS.SELECTION_KEYS) do
        if specification[key] ~= nil then options[key] = evaluate(specification[key], ctx, paths) end
      end
    end
    return options
  end

  --- Можно ли оставить старого ребёнка под этим ключом: тот же компонент
  --- с тем же ключом либо native-узел, который не нужно пересоздавать.
  local function reusable_child(owner, old, specification, ctx, paths, path)
    if specification.component then
      local child = old.kind == "component" and state.instances[old.id] or nil
      return child ~= nil and child.type == specification.component and child.key == specification.key
    end
    if old.kind ~= "element" or not adapter.valid(old.element) then return false end
    return not adapter.recreate(old.options, creation_options(owner, specification, ctx, paths, path))
  end

  reconcile = function(owner, old, specification, host, ctx, paths, path)
    assert(type(specification) == "table", "[gui-engine] view must describe one root node")
    if specification.component then
      node_key(specification, "root")
      local child = old and old.kind == "component" and state.instances[old.id] or nil
      if child and (child.type ~= specification.component or child.key ~= specification.key) then
        dispose_node(old)
        child = nil
      end
      if old and old.kind ~= "component" then dispose_node(old) end
      if not child then
        child = create_instance(specification.component, owner, host, specification.props,
          specification.key, specification.on)
      else
        child.host = host
        child.props = BINDING.props(specification.props)
        child.outputs = VALUE.copy(specification.on or {})
      end
      refresh_instance(child)
      return {kind = "component", id = child.id}
    end
    assert(type(specification.type) == "string", "[gui-engine] native element type required")
    if old and old.kind ~= "element" then dispose_node(old); old = nil end
    local options, actions = {}, {}
    for key, item in pairs(specification) do
      if CONSTANTS.GUI_ACTIONS[key] then
        assert(type(item) == "string", "[gui-engine] GUI action must be a registered action name")
        assert(type((definitions[owner.type].actions or {})[item]) == "function", "[gui-engine] GUI action is not defined")
        actions[CONSTANTS.GUI_ACTIONS[key]] = item
      elseif not CONSTANTS.VIEW_KEYS[key] then
        options[key] = evaluate(item, ctx, paths)
      end
    end
    options.name = options.name or ("shm-gui-" .. owner.id .. "-" .. path)
    options.tags = options.tags or {}
    assert(options.tags[CONSTANTS.TAG_NAME] == nil, "[gui-engine] reserved GUI tag")
    options.tags[CONSTANTS.TAG_NAME] = {id = owner.id}
    local mods = evaluate(specification.style_mods or {}, ctx, paths)
    -- Static properties carry heavy values, a long chooser filter for one:
    -- they are written at creation and only when their version changes,
    -- and never take part in the per-pass diff.
    local static, static_version = nil, nil
    if specification.static ~= nil then
      static = evaluate(specification.static, ctx, paths)
      static_version = evaluate(specification.static_version, ctx, paths)
      assert(type(static) == "table" and static_version ~= nil,
        "[gui-engine] static needs a table and a static_version")
    end
    local reusable = old and adapter.valid(old.element) and not adapter.recreate(old.options, options)
    local node = old or {kind = "element", children = {}, options = {}, style_mods = {}}
    if not reusable then
      if old then adapter.destroy(old.element) end
      node.element, node.default_style = adapter.create(host, options)
      node.options, node.style_mods = {}, {}
    end
    local patch_ok, patch_message = pcall(adapter.patch, node.element, node.options, options, node.style_mods, mods, node.default_style)
    if not patch_ok then
      -- A failed property/style application must not leave a half-built
      -- element attached to the host: the next pass recreates this node
      -- from scratch instead of colliding with its name.
      adapter.destroy(node.element)
      node.element = nil
      error(patch_message, 0)
    end
    if static and (not reusable or node.static_version ~= static_version) then
      local static_ok, static_message = pcall(function()
        -- A plain copy: read-only prop proxies are not handed to the game.
        local plain = VALUE.copy(static)
        for key, item in pairs(plain) do node.element[key] = item end
      end)
      if not static_ok then
        adapter.destroy(node.element)
        node.element = nil
        error(static_message, 0)
      end
      node.static_version = static_version
    end
    node.options, node.style_mods, node.actions = options, mods, actions
    local previous = {}
    for _, child in ipairs(node.children) do previous[child.key] = child end
    -- Every old child that cannot be reused — a key that is gone, another
    -- component under the same key, a native node that must be recreated —
    -- is disposed BEFORE the first new child is created. A shifted
    -- positional key may take the explicit element name of a later sibling
    -- that is still to be recreated; creating first collides in Factorio
    -- with "already present in the parent element".
    local specifications = specification.children or {}
    local doomed, kept = {}, {}
    for index, child_specification in ipairs(specifications) do
      local key = node_key(child_specification, index)
      assert(not kept[key], "[gui-engine] duplicate child key")
      kept[key] = true
      local reused = previous[key]
      if reused and not reusable_child(owner, reused, child_specification, ctx, paths, path .. "/" .. key) then
        doomed[#doomed + 1] = reused
        previous[key] = nil
      end
    end
    for key, stale in pairs(previous) do
      if not kept[key] then
        doomed[#doomed + 1] = stale
        previous[key] = nil
      end
    end
    for _, stale in ipairs(doomed) do dispose_node(stale) end
    local children, elements = {}, {}
    for index, child_specification in ipairs(specifications) do
      local key = node_key(child_specification, index)
      local child = reconcile(owner, previous[key], child_specification, node.element, ctx, paths, path .. "/" .. key)
      child.key = key
      children[#children + 1] = child
      elements[#elements + 1] = assert(element_of(child), "[gui-engine] child GUI missing")
      previous[key] = nil
    end
    node.children = children
    adapter.reorder(node.element, elements)
    return node
  end

  local function child_instances(node, result)
    if node.kind == "component" then
      result[#result + 1] = node.id
    else
      for _, child in ipairs(node.children) do child_instances(child, result) end
    end
  end

  -- Обычные native-потомки тоже могут быть удалены внешним кодом.
  -- За native-дерево дочернего компонента отвечает уже его собственная проверка.
  local function native_valid(node)
    if not node then return false end
    if node.kind == "component" then return state.instances[node.id] ~= nil end
    if not adapter.valid(node.element) then return false end
    for _, child in ipairs(node.children) do if not native_valid(child) then return false end end
    return true
  end

  local function restore_order(node)
    if node.kind == "component" then return end
    local elements = {}
    for _, child in ipairs(node.children) do
      elements[#elements + 1] = assert(element_of(child), "[gui-engine] child GUI missing")
      restore_order(child)
    end
    adapter.reorder(node.element, elements)
  end

  refresh_instance = function(record)
    local root = root_of(record)
    if not root or not root.open then return false end
    local definition = assert(definitions[record.type], "[gui-engine] component definition missing")
    local paths = {}
    local props = resolved_props(record, paths)
    local snapshot = {
      props = VALUE.copy(props), state = VALUE.copy(record.state),
      sources = BINDING.sources(record.dependencies, engine.store), version = definition.version or 1,
    }
    if record.cache and VALUE.equal(record.cache, snapshot) and native_valid(record.view) then
      local changed = false
      for _, id in ipairs(record.children) do
        if state.instances[id] and refresh_instance(state.instances[id]) then changed = true end
      end
      if changed then restore_order(record.view) end
      return changed
    end
    local ctx = context(record, props)
    local description = definition.view
    if definition.render then
      rendering = true
      local ok, result = pcall(definition.render, ctx)
      rendering = false
      if not ok then error(result, 0) end
      description = result
    end
    record.view = reconcile(record, record.view, description, record.host, ctx, paths, "root")
    record.children = {}
    child_instances(record.view, record.children)
    record.dependencies = {}
    for index, path in ipairs(paths) do record.dependencies[index] = VALUE.copy(path) end
    -- Snapshot снимается до hooks дочерних компонентов; изменения обнаружит следующий проход.
    snapshot.sources = paths.snapshots or {}
    record.cache = snapshot
    record.renders = record.renders + 1
    return true
  end

  --- Сброс root после ошибки отрисовки. Корневой элемент остаётся на месте
  --- — положение окна и drag-цель не трогаются; всё внутри уходит: экземпляры-
  --- потомки с их хуками и все нативные дети, включая неучтённые (созданные
  --- прерванным согласованием или самим модом). Следующий проход строит
  --- дерево заново; local state root сохраняется.
  local function reset_root(root)
    for _, id in ipairs(VALUE.keys(state.instances)) do
      local instance = state.instances[id]
      if instance and instance.root == root.id and id ~= root.id then destroy_instance(id) end
    end
    local view = root.view
    if view and view.kind == "element" and adapter.valid(view.element) then
      -- Backwards: the real API returns a copy, the table-double removes in place.
      local native = adapter.children(view.element)
      for index = #native, 1, -1 do adapter.destroy(native[index]) end
      view.children = {}
    else
      dispose_node(view)
      root.view = nil
    end
    root.children = {}
    root.cache = nil
  end

  function engine:refresh()
    if depth > 0 or refreshing then return end
    refreshing = true
    local failure
    local ok, message = pcall(function()
      for _ = 1, CONSTANTS.MAX_REFRESH_PASSES do
        local changed = false
        for _, id in ipairs(VALUE.keys(state.roots)) do
          local record = state.instances[id]
          if record then
            local passed, result = pcall(refresh_instance, record)
            if passed then
              changed = changed or result
            else
              -- One broken window must not freeze the others: it is reset
              -- here, rebuilt by the next pass, and its error still reaches
              -- the caller after every root had its turn.
              reset_root(record)
              failure = failure or result
            end
          end
        end
        if failure or not changed then return end
      end
      error("[gui-engine] component updates did not converge")
    end)
    refreshing = false
    if failure then error(failure, 0) end
    if not ok then error(message, 0) end
  end

  function engine:mount(host, name, options)
    options = options or {}
    assert(type(options.key) == "string", "[gui-engine] root key required")
    return transaction(function()
      for _, id in ipairs(VALUE.keys(state.roots)) do
        local record = get(id)
        if record.key == options.key and record.player_index == adapter.owner(host) then
          assert(record.type == name, "[gui-engine] destroy the old root before changing its type")
          assert(record.host == host, "[gui-engine] destroy the old root before changing its parent")
          record.props, record.host, record.open = BINDING.props(options.props), host, true
          if adapter.valid(element_of(record.view)) then adapter.visible(element_of(record.view), true) end
          return id
        end
      end
      local record = create_instance(name, nil, host, options.props, options.key)
      record.open = true
      state.roots[record.id] = true
      return record.id
    end)
  end

  function engine:close(id)
    writable()
    local root = get(get(id).root)
    root.open = false
    adapter.visible(element_of(root.view), false)
  end

  function engine:open(id)
    writable()
    local root = get(get(id).root)
    root.open = true
    self:refresh()
    adapter.visible(element_of(root.view), true)
  end

  function engine:destroy(id)
    assert(get(id).parent == nil, "[gui-engine] remove a child through its parent view")
    return transaction(function() destroy_instance(id) end)
  end

  function engine:set_props(id, props)
    return transaction(function() get(id).props = BINDING.props(props) end)
  end

  function engine:context(id)
    local record = get(id)
    return context(record, resolved_props(record, {}))
  end

  function engine:element(id) return element_of(get(id).view) end

  local function find_named_node(node, name)
    if not node or node.kind ~= "element" then return nil end
    if node.options.name == name then return node.element end
    for _, child in ipairs(node.children) do
      local found = find_named_node(child, name)
      if found then return found end
    end
    return nil
  end

  --- Per key lookup over mounted roots: the bookkeeping behind mod-side
  --- window managers. Window keys are unique per window.
  function engine:find_window(key)
    for _, id in ipairs(VALUE.keys(state.instances)) do
      local record = state.instances[id]
      if record.root == id and record.key == key then
        return id
      end
    end
    return nil
  end

  function engine:window_open(key)
    local id = self:find_window(key)
    return id ~= nil and state.instances[id].open == true
  end

  function engine:window_element(key)
    local id = self:find_window(key)
    return id and element_of(get(id).view) or nil
  end

  function engine:window_set_props(key, props)
    local id = self:find_window(key)
    if id then self:set_props(id, props) end
    return id
  end

  function engine:close_window(key)
    local id = self:find_window(key)
    if id then self:close(id) end
    return id
  end

  --- Mount-or-reopen a window and optionally center it and link a named
  --- drag widget to the root frame. The mod keeps the policy (which
  --- component, sizes, when); the engine keeps the bookkeeping.
  function engine:open_window(args)
    assert(type(args) == "table", "[gui-engine] open_window expects an args table")
    local id = self:mount(args.host, args.name, { key = args.key, props = args.props })
    local frame = element_of(get(id).view)
    if frame and frame.valid then
      if args.center then frame.force_auto_center() end
      if args.drag then
        local drag = find_named_node(get(id).view, args.drag)
        if drag and drag.valid then drag.drag_target = frame end
      end
    end
    return id
  end

  function engine:toggle_window(args)
    if self:window_open(args.key) then
      self:close_window(args.key)
      return nil
    end
    return self:open_window(args)
  end

  local saved_locations = {}

  --- Remember the current location of a window (mod-side shift policies).
  function engine:window_location_save(key)
    local id = self:find_window(key)
    if not id then return end
    local frame = element_of(get(id).view)
    if frame and frame.valid then
      local location = frame.location
      saved_locations[key] = { x = location.x, y = location.y }
    end
  end

  function engine:window_location_saved(key)
    return saved_locations[key] ~= nil
  end

  --- Restore the remembered location and clear the memory.
  function engine:window_location_restore(key)
    local saved = saved_locations[key]
    if not saved then return end
    saved_locations[key] = nil
    local id = self:find_window(key)
    local frame = id and element_of(get(id).view)
    if frame and frame.valid then
      frame.location = { x = saved.x, y = saved.y }
    end
  end

  local function action_node(node, element)
    if not node or node.kind == "component" then return nil end
    if node.element == element then return node end
    for _, child in ipairs(node.children) do
      local found = action_node(child, element)
      if found then return found end
    end
  end

  function engine:dispatch(name, event)
    event = event or {}
    return transaction(function()
      local handled = false
      local element = event.element
      if adapter.valid(element) then
        local tag = (element.tags or {})[CONSTANTS.TAG_NAME]
        local record = tag and state.instances[tag.id]
        if record and root_of(record).open and record.player_index == event.player_index then
          local node = action_node(record.view, element)
          local action = node and node.actions[name]
          if action then invoke(record, action, event); handled = true end
        end
      end
      for _, id in ipairs(subscriptions:subscribers(name)) do
        local record = state.instances[id]
        if record and not removing[id] and (event.player_index == nil or event.player_index == record.player_index) then
          local action = definitions[record.type].events[name]
          invoke(record, action, event)
          handled = true
        end
      end
      return handled
    end)
  end

  engine.store:subscribe({}, function() if depth == 0 then engine:refresh() end end)
  return engine
end

return component
