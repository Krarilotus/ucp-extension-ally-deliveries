-- Repeated deliveries: player -> ally -> good -> {amount, period, elapsed}.
-- Periods are game months; elapsed counts months since the last delivery.

local PERIODS = { [1] = true, [3] = true, [12] = true }

local schedule = { entries = {} }

local function int(v) return type(v) == "number" and math.tointeger(v) or nil end
local function isPlayer(n) return n ~= nil and n >= 1 and n <= 8 end

function schedule.get(player, ally, good)
  local p = schedule.entries[player]
  return p and p[ally] and p[ally][good]
end

function schedule.set(player, ally, good, amount, period, elapsed)
  local p = schedule.entries[player] or {}
  schedule.entries[player] = p
  p[ally] = p[ally] or {}
  p[ally][good] = { amount = amount, period = period, elapsed = elapsed or 0 }
end

function schedule.remove(player, ally, good)
  local p = schedule.entries[player]
  if p and p[ally] then
    p[ally][good] = nil
    if next(p[ally]) == nil then p[ally] = nil end
  end
end

function schedule.goods(player, ally)
  local list = {}
  local p = schedule.entries[player]
  for good in pairs(p and p[ally] or {}) do list[#list + 1] = good end
  table.sort(list)
  return list
end

function schedule.allies(player)
  return schedule.entries[player] or {}
end

function schedule.reset()
  schedule.entries = {}
end

function schedule.serialize()
  local rows = {}
  for player, allies in pairs(schedule.entries) do
    for ally, goods in pairs(allies) do
      for good, e in pairs(goods) do
        rows[#rows + 1] = { player, ally, good, e.amount, e.period, e.elapsed }
      end
    end
  end
  return json:encode({ version = 1, deliveries = rows })
end

-- Unknown or malformed rows are skipped, so any save loads.
function schedule.restore(text)
  schedule.reset()
  local ok, data = pcall(json.decode, json, text)
  if not ok or type(data) ~= "table" or type(data.deliveries) ~= "table" then return false end
  for _, r in ipairs(data.deliveries) do
    if type(r) == "table" then
      local player, ally, good, amount, period, elapsed = int(r[1]), int(r[2]), int(r[3]), int(r[4]), int(r[5]), int(r[6])
      if isPlayer(player) and isPlayer(ally) and good and good > 0 and good < 25
        and amount and amount > 0 and PERIODS[period] and elapsed and elapsed >= 0 then
        schedule.set(player, ally, good, amount, period, elapsed)
      end
    end
  end
  return true
end

return schedule
