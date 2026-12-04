-- In-game texts in the UCP game language, from locale/<code>.yml (keys "ingame.*").

local CODES = { english = "en", american = "en", german = "de", french = "fr", spanish = "es", russian = "ru" }

local function load(code)
  local f = io.open("ucp/modules/ally-deliveries/locale/" .. code .. ".yml", "r")
  if f == nil then return {} end
  local ok, data = pcall(yaml.parse, f:read("*all"))
  f:close()
  return ok and type(data) == "table" and data or {}
end

local texts

return function(key)
  if texts == nil then
    local fallback = load("en")
    local chosen = load(CODES[data.version.getGameLanguage() or "english"] or "en")
    texts = setmetatable(chosen, { __index = fallback })
  end
  return texts["ingame." .. key] or key
end
