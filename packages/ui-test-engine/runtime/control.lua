local OPTIONS = require("run-options")

-- Оба entry загружаются только здесь, до событий; legacy-профили не меняют протокол.
if OPTIONS.spec then require("spec-driver") else require("scenario-driver") end
