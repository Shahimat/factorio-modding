local variants = require('logic.variants')

local created = variants.apply(data.raw)
if #created > 0 then
  data:extend(created)
end
