local bindings = require("deliveries.bindings")
local schedule = require("deliveries.schedule")
local menus = require("deliveries.menus")
local send = require("deliveries.send")

local SAVE_FILE = "deliveries.json"

local exports = {}

local function taxRate(config)
  local tax = config.tax
  if type(tax) ~= "number" or tax ~= math.floor(tax) then
    log(ERROR, "Ally Deliveries: the delivery tax must be a whole number from 0 to 100; using 0")
    return 0
  end
  if tax < 0 or tax > 100 then
    log(WARNING, "Ally Deliveries: delivery tax " .. tax .. " is outside 0-100; using the nearest limit")
    return math.max(0, math.min(100, tax))
  end
  return math.tointeger(tax)
end

function exports:enable(config)
  config = config or {}
  if config.enabled == false then return end
  local tax = config.tax == nil and 0 or taxRate(config)

  local b, missing = bindings.resolve()
  if b == nil then
    log(ERROR, "Ally Deliveries: repeated deliveries are off, game code not found: " .. missing)
    return
  end
  if b.quiet == nil then
    log(ERROR, "Ally Deliveries: repeats keep the native voice and chat lines, game code not found: " .. b.quietMissing)
  end
  if b.sendMenu == nil then
    log(ERROR, "Ally Deliveries: Send Goods has no 1 button, game code not found: " .. b.sendMenuMissing)
  end

  modules["map-extensions"]:registerSection("ally-deliveries", {
    initialize = function() schedule.reset() end,
    serialize = function(_, handle) handle:put(SAVE_FILE, schedule.serialize()) end,
    deserialize = function(_, handle)
      if not (handle:exists(SAVE_FILE) and schedule.restore(handle:get(SAVE_FILE))) then schedule.reset() end
    end,
  })

  hooks.registerHookCallback("afterInit", function()
    local ui = modules.ui:access()
    local goodName = menus.install(b, tax, { game = ui.game, ffi = modules.cffi:cffi() })
    send.install(b, tax, goodName)
  end)
end

function exports:disable() end

return exports
