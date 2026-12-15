return function(hub, name, quality, planet)
  local active, prepared = 0, 0
  local sections = hub.get_logistic_sections()
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    if section.is_manual then
      for _, slot in pairs(section.filters) do
        local value = slot.value
        if value and value.type == "item" and value.name == name and (value.quality or "normal") == quality
          and slot.import_from and slot.import_from.name == planet and slot.request_from ~= "platforms" then
          local minimum = (slot.min or 0) * section.multiplier
          prepared = prepared + minimum
          if section.active then active = active + minimum end
        end
      end
    end
  end
  return active, prepared
end
