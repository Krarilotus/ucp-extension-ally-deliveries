-- Monthly sending of repeated deliveries through the game's send-goods command (0x71, type 2),
-- and the delivery tax applied where that command executes.
-- Every repeat carries (rate + 1) in bits 24-30 of the command's amount, so every peer and
-- every replay applies the sender's own rate and tells repeats from manual sends.
-- A repeat skips the AI receiver's spoken thanks and the sender's native chat lines; the sender
-- gets one chat line per ally and month instead.

local schedule = require("deliveries.schedule")
local text = require("deliveries.text")

local GOLD = 15
local PITCH, PITCH_SENT = 7, 8
local SEND_GOODS_COMMAND, SEND_TYPE = 0x71, 2
local TAX_SHIFT, AMOUNT_MASK = 24, 0xFFFFFF

local function signed(v) return v >= 0x80000000 and v - 0x100000000 or v end

local send = {}

function send.install(b, taxRate, goodName)
  local readInteger = function(a) return signed(core.readInteger(a)) end
  local queue = core.exposeCode(b.queue, 2, CallingConvention.THISCALL)
  local capacity = core.exposeCode(b.capacity, 3, CallingConvention.THISCALL)
  local removeGoods = core.exposeCode(b.remove, 5, CallingConvention.THISCALL)
  local recalculateAllies = core.exposeCode(b.recalculateAllies, 0, CallingConvention.CDECL)

  local function stockOf(player, good) return readInteger(b.pStock + player * b.playerStride + 4 * good) end
  local function goldAddress(player) return b.pGold + player * b.playerStride end

  local function notify(ally, good, key)
    modules.chat:fireChatEvent(string.format(text(key), goodName(good)), ally, 0)
  end

  -- Nonzero while the executor runs a repeat; the QUIET sites jump past their code then.
  local repeating = core.allocate(4, true)
  local quiet = b.quiet
  if quiet then
    local function skipWhileRepeating(at, size, to)
      core.insertCode(at, size, {
        0x83, 0x3D, repeating, 0x00, -- cmp dword [repeating], 0
        0x74, 0x05,                  -- je to the native code
        core.jmpTo(to),
      }, nil, "after")
    end
    skipWhileRepeating(quiet.thanks, 9, quiet.thanksEnd)
    skipWhileRepeating(quiet.sentLines, 6, quiet.sentLinesEnd)
  end

  -- What the sender has of a good now.
  local function available(player, good)
    if good == GOLD then return readInteger(goldAddress(player)) end
    return stockOf(player, good == PITCH_SENT and PITCH or good)
  end

  -- The checks of the native thumbs-up, then the same command it queues. Sends at most what the
  -- sender has left after this month's earlier sends (queued counts them per good) and the ally
  -- has room for; returns the amount sent.
  local function deliver(player, ally, good, amount, queued)
    local have = available(player, good) - (queued[good] or 0)
    if have <= 0 then return notify(ally, good, "failed_stock") end
    amount = math.min(amount, have)
    if good ~= GOLD then
      local room = signed(capacity(b.capacityThis, ally, good == PITCH_SENT and PITCH or good))
      if room <= 0 then return notify(ally, good, "failed_room") end
      amount = math.min(amount, room)
    end
    core.writeInteger(b.pType, SEND_TYPE)
    core.writeInteger(b.pAlly, ally)
    core.writeInteger(b.pGood, good)
    core.writeInteger(b.pCommandAmount, amount | ((taxRate + 1) << TAX_SHIFT))
    core.writeInteger(b.pSender, player)
    queue(b.queueThis, SEND_GOODS_COMMAND)
    queued[good] = (queued[good] or 0) + amount
    return amount
  end

  local function onMonth()
    local player = readInteger(b.pLocalPlayer)
    local allies = schedule.allies(player)
    if next(allies) == nil then return end
    recalculateAllies()
    local current = {}
    for i = 0, readInteger(b.pAlliesCount) - 1 do current[readInteger(b.pAllyIds + 4 * i)] = true end
    -- The native list holds the team members still in the game with a living lord: the repeats to
    -- a defeated or departed ally end.
    for ally, goods in pairs(allies) do
      if not current[ally] then
        for good in pairs(goods) do notify(ally, good, "ended_ally") end
        allies[ally] = nil
      end
    end
    local queued = {}
    for ally, goods in pairs(allies) do
      local sent = {}
      for good, e in pairs(goods) do
        e.elapsed = e.elapsed + 1
        if e.elapsed >= e.period then
          e.elapsed = 0
          local amount = deliver(player, ally, good, e.amount, queued)
          if amount then sent[#sent + 1] = amount .. " " .. goodName(good) end
        end
      end
      if quiet and #sent > 0 then
        modules.chat:fireChatEvent(string.format(text("sent"), table.concat(sent, ", ")), ally, 0)
      end
    end
  end

  local wrapper = utils.createLuaFunctionWrapper(function(registers)
    local ok, err = pcall(onMonth)
    if not ok then log(ERROR, "monthly deliveries: " .. tostring(err)) end
    return registers
  end)
  -- Calls onMonth only on ticks with the month-changed flag set.
  core.insertCode(b.month, 7, {
    0x83, 0x3D, b.pMonthChanged, 0x00, -- cmp dword [monthChanged], 0
    0x74, 0x09,                        -- je past the call
    0x60, 0x9C,                        -- pushad, pushfd
    core.callTo(wrapper),
    0x9D, 0x61,                        -- popfd, popad
  }, nil, "after")

  local executor
  executor = core.hookCode(function(receiver, good, amount, sender)
    local rate = amount > 0 and (amount >> TAX_SHIFT) & 0x7F or 0
    if rate == 0 then return executor(receiver, good, amount, sender) end
    -- the sender's stock can shrink between queueing and execution: send and tax only what is there
    amount = math.min(amount & AMOUNT_MASK, math.max(0, available(sender, good)))
    if amount == 0 then return 0 end
    local tax = math.min(amount, (amount * (rate - 1) + 99) // 100)
    core.writeInteger(repeating, 1)
    local result = executor(receiver, good, amount - tax, sender)
    core.writeInteger(repeating, 0)
    if tax > 0 then
      if good == GOLD then
        local address = goldAddress(sender)
        local gold = readInteger(address)
        core.writeInteger(address, gold - math.max(0, math.min(tax, gold)))
      else
        removeGoods(b.removeThis, sender, good == PITCH_SENT and PITCH or good, tax, 0)
      end
    end
    return result
  end, b.executor, 4, CallingConvention.CDECL, 5)
end

return send
