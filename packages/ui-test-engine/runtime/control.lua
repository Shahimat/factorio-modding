local OPTIONS = require("run-options")

if OPTIONS.spec then require("spec-driver") else require("scenario-driver") end
