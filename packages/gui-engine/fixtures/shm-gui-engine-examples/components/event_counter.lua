local observer = {}

function observer.register(gui)
  gui.define("EventCounter", {
    state = {ticks = 0},
    on_create = function(ctx)
      local model = ctx:store()
      model:set({"observer_created"}, (model:get({"observer_created"}) or 0) + 1)
    end,
    on_destroy = function(ctx)
      local model = ctx:store()
      model:set({"observer_destroyed"}, (model:get({"observer_destroyed"}) or 0) + 1)
    end,
    events = {on_tick = "tick"},
    actions = {
      tick = function(ctx)
        ctx:set("ticks", ctx:get("ticks") + 1)
        local model = ctx:store()
        model:set({"observer_events"}, (model:get({"observer_events"}) or 0) + 1)
        if model:get({"closed"}) then model:set({"p1"}, model:get({"p1"}) + 1) end
      end,
    },
    view = {type = "label", caption = gui.bind("ticks", tostring)},
  })
end

return observer
