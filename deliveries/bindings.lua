-- Game code sites, resolved once at startup. tools/check_aobs.py checks that every
-- pattern is unique in Crusader and Extreme 1.41.

local PATTERNS = {
  -- Allies "Send Goods" / "Request Goods" action handler, cdecl (param)
  action = "A1 ? ? ? ? 55 8B 2C 85 ? ? ? ? 8B 44 24 08 83 F8 28",
  -- thumbs-up branch: request menu check
  modal = "83 3D ? ? ? ? 7B 0F 85 ? ? ? ? 83 C0 01 83 F8 0F",
  -- thumbs-up send branch: selected good, amount, local player, player stride, gold
  sendCheck = "8B 3D ? ? ? ? 83 C7 01 83 FF 08 8B DF 75 03 8D 5F FF 83 FF 0F 56 8B 35 ? ? ? ? 75 1B 8B 0D ? ? ? ? 8B D1 69 D2 ? ? ? ? 39 B2 ? ? ? ?",
  -- room left at the ally's storage, and the player stock table
  capacity = "53 55 B9 ? ? ? ? E8 ? ? ? ? 8B 0D ? ? ? ? 8B D1 69 D2 7D 0E 00 00 03 D3 39 34 95 ? ? ? ?",
  -- send-goods command 0x71 with its parameters
  queue = "89 0D ? ? ? ? 6A 71 B9 ? ? ? ? C7 05 ? ? ? ? 02 00 00 00 89 2D ? ? ? ? 89 3D ? ? ? ? 89 35 ? ? ? ? E8 ? ? ? ?",
  -- execution of a goods delivery, cdecl (receiver, good, amount, sender)
  executor = "53 8B 5C 24 0C 83 FB 0F 55 56 57 75 4C",
  -- removal of goods from the sender inside the executor
  remove = "6A 00 55 53 56 B9 ? ? ? ? E8 ? ? ? ? 55 53 57 B9",
  -- per-tick check of the month-changed flag
  month = "83 3D ? ? ? ? 00 74 0A B9 ? ? ? ? E8 ? ? ? ? B9 ? ? ? ? E8 ? ? ? ? 83 3D",
  -- Allies menu item render function, cdecl (param)
  alliesRender = "51 56 8B 74 24 0C 83 FE 64 0F 84",
  -- Allies modal render: starts with the call that rebuilds the ally list
  alliesModal = "E8 ? ? ? ? FF 15 ? ? ? ? 8B C8 2B 0D ? ? ? ? 81 F9 F4 01 00 00",
  alliesCount = "83 3D ? ? ? ? 01 7D 2E 6A 00 6A 00 6A 11",
  -- Send Goods menu item render function, cdecl (param)
  sendRender = "56 8B 74 24 08 83 FE 14 0F 8F",
  -- native menu hit test: item position minus the draw offset (y, then x)
  drawOffset = "2B 15 ? ? ? ? 8B C6 2B 05 ? ? ? ? 68 C8 00 00 00",
}

-- Sites skipped while a repeated delivery executes. Without them repeats keep the native lines.
local QUIET = {
  -- an AI receiver's spoken thanks: its 20-minute cooldown check, then the speech call
  thanks = "81 FA 80 4F 12 00 72 13 6A 0F 56 53 B9 ? ? ? ? A3 ? ? ? ? E8",
  -- the sender's chat lines inside the executor
  sentLines = "3B 35 ? ? ? ? 75 68 6A 02 68 FE 00 00 00 B9",
}

-- The Send Goods menu, for the 1 button in its amount row. Without it the row keeps the native buttons.
local AMOUNT_ROW = {
  -- registration of the Send Goods modal (0x7c): its menu, then its render function
  sendMenu = "68 ? ? ? ? 68 ? ? ? ? 50 68 00 02 00 00 68 98 01 00 00 68 58 02 00 00 6A FF 6A FF 6A 7C B9",
}

-- The "Choose Goods" line of the Send Goods and Request Goods menus: a MenuItem in .data
-- (type, x 24, y 288, width 1, height 96, the menu's handler, id 0x28), twice.
local CHOOSE_GOODS = "03 00 00 02 18 00 00 00 20 01 00 00 01 00 00 00 60 00 00 00 00 00 00 00 28 00 00 00"
local IMAGE = 0x400000

local function dataSection()
  local pe = IMAGE + core.readInteger(IMAGE + 0x3C)
  local count = (core.readInteger(pe + 4) >> 16) & 0xFFFF
  local first = pe + 24 + (core.readInteger(pe + 20) & 0xFFFF)
  for i = 0, count - 1 do
    local section = first + 40 * i
    if core.readInteger(section) == 0x7461642E then -- ".dat"
      local start = IMAGE + core.readInteger(section + 12)
      return start, start + core.readInteger(section + 16)
    end
  end
end

local function chooseGoodsItems()
  local start, stop = dataSection()
  if start == nil then return nil end
  local items = {}
  while #items < 3 do
    local ok, at = pcall(core.AOBScan, CHOOSE_GOODS, start, stop)
    if not ok or at == nil then break end
    items[#items + 1], start = at, at + 4
  end
  if #items == 2 then return items end
end

local function rel(callAddress)
  return (callAddress + 5 + core.readInteger(callAddress + 1)) & 0xFFFFFFFF
end

local function scan(patterns)
  local a = {}
  for name, pattern in pairs(patterns) do
    local ok, address = pcall(core.AOBScan, pattern)
    if not ok or address == nil then return nil, name end
    a[name] = address
  end
  return a
end

-- Target of the short conditional jump at jcc.
local function shortTarget(jcc) return jcc + 2 + core.readByte(jcc + 1) end

local function resolve()
  local a, missing = scan(PATTERNS)
  if a == nil then return nil, missing end
  local quiet, quietMissing = scan(QUIET)
  local row, rowMissing = scan(AMOUNT_ROW)

  local chooseGoods = chooseGoodsItems()
  if chooseGoods == nil then return nil, "chooseGoods" end

  local s, c, q, r = a.sendCheck, a.capacity, a.queue, a.remove
  return {
    action = a.action,
    pAllySlot = core.readInteger(a.action + 1),
    pAllyIds = core.readInteger(a.action + 9),
    pModal = core.readInteger(a.modal + 2),
    pSelectedGood = core.readInteger(s + 2),
    pAmount = core.readInteger(s + 25),
    pLocalPlayer = core.readInteger(s + 33),
    playerStride = core.readInteger(s + 41),
    pGold = core.readInteger(s + 47),
    capacityThis = core.readInteger(c + 3),
    capacity = rel(c + 7),
    pStock = core.readInteger(c + 31),
    pSender = core.readInteger(q + 2),
    queueThis = core.readInteger(q + 9),
    pType = core.readInteger(q + 15),
    pAlly = core.readInteger(q + 25),
    pGood = core.readInteger(q + 31),
    pCommandAmount = core.readInteger(q + 37),
    queue = rel(q + 41),
    executor = a.executor,
    removeThis = core.readInteger(r + 6),
    remove = rel(r + 10),
    month = a.month,
    pMonthChanged = core.readInteger(a.month + 2),
    alliesRender = a.alliesRender,
    recalculateAllies = rel(a.alliesModal),
    pAlliesCount = core.readInteger(a.alliesCount + 2),
    sendRender = a.sendRender,
    chooseGoods = chooseGoods,
    pDrawOffsetX = core.readInteger(a.drawOffset + 10),
    pDrawOffsetY = core.readInteger(a.drawOffset + 2),
    quiet = quiet and {
      thanks = quiet.thanks + 8,
      thanksEnd = shortTarget(quiet.thanks + 6),
      sentLines = quiet.sentLines,
      sentLinesEnd = shortTarget(quiet.sentLines + 6),
    },
    quietMissing = quietMissing,
    sendMenu = row and core.readInteger(row.sendMenu + 1),
    sendMenuMissing = rowMissing,
  }
end

return { resolve = resolve, PATTERNS = PATTERNS }
