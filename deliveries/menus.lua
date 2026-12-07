-- The repeat drop-down in the Send Goods menu and the repeated goods under the ally portraits.
-- Drawing runs only inside the native item render functions of those two menus.

local schedule = require("deliveries.schedule")
local text = require("deliveries.text")

local REQUEST_MENU = 0x7b
local THUMBS_UP = 0x64
local SEND_PANEL = 0x28            -- the "Choose Goods" line
local PORTRAIT_FIRST, PORTRAIT_LAST = 1, 6
local GOODS_GM = 0x2e
local SMALL_GOOD_ICON = 0x244      -- small icon of good 2, as drawn beside the ally portraits
local FONT, COLOR = 0x12, 0xCCFAFF
local BLEND = 0x14
local ITEM_WIDTH = 12              -- MenuItem: type, x, y, width
local VK_LBUTTON = 0x01

local CHOICES = { 0, 1, 3, 12 }
local LABELS = { [0] = "none", [1] = "monthly", [3] = "quarterly", [12] = "yearly" }

-- In the "Choose Goods" line (96 high): the repeat symbol and the field left of the thumbs, the tax
-- and the used repeats in two lines below them. The open list hangs below the field, over the menu border.
local DX, DY, DW, ROW, ARROW, LIST_GAP = 304, 25, 110, 16, 16, 1
local SYMBOL_X, LINE_GAP, LINE = -16, 3, 13
-- The repeat symbol, a circular arrow, one row per string.
local SYMBOL = {
  "....####....",
  "..##....##.#",
  ".#........##",
  "#........###",
  "#...........",
  "#...........",
  "#...........",
  "#..........#",
  ".#........#.",
  "..##....##..",
  "....####....",
}
local MAX_GOODS = 3                -- repeated goods per ally
local ICON_STEP = 25

-- The Send Goods amount row: the native 5, 10, 25, 100 and 500 buttons, by their params. A copy of
-- the 5 button with its own param adds 1; the six buttons are spaced equally up to the 500.
local AMOUNT_ROW = { 0x35, 0x32, 0x33, 0x34, 0x36 }
local AMOUNT_ONE = 0x37
local ROW_LEFT, ROW_STEP = 100, 77
local ONE_X, ONE_Y, ONE_COLOR, ONE_FONT = 0x16, 0x10, 0xB8EEFB, 0x11 -- as the native amount numbers
local ITEM_SIZE, ITEM_X, ITEM_PARAM, LAST_ENTRY = 0x50, 4, 0x18, 0x66

local menus = {}

function menus.install(b, taxRate, ui)
  local R, input = ui.game.Rendering, ui.game.Input
  local readInteger = core.readInteger
  local choice, open, shownFor, atX, atY, wasDown, full = 0, false, nil, nil, nil, false, false
  -- The left mouse button: the game reports no click below its "Choose Goods" item, where the open
  -- list hangs, nor outside its menu items.
  pcall(ui.ffi.cdef, "short __stdcall GetAsyncKeyState(int vKey);")
  local user32 = ui.ffi.load("user32")
  local LIST = ROW + LIST_GAP      -- list top below the field
  -- The game delivers a click on the "Choose Goods" line only inside its item, which is 1 wide:
  -- widened over the field.
  for _, item in ipairs(b.chooseGoods) do core.writeInteger(item + ITEM_WIDTH, DX + DW) end

  -- The Send Goods items again with the 1 button before the 5, set up by the game's Menu constructor.
  local function addAmountOne(menu)
    local items = readInteger(menu)
    local count, row = 0, nil
    while readInteger(items + ITEM_SIZE * count) ~= LAST_ENTRY do
      if readInteger(items + ITEM_SIZE * count + ITEM_PARAM) == AMOUNT_ROW[1] then row = count end
      count = count + 1
    end
    for i, param in ipairs(AMOUNT_ROW) do
      if row == nil or readInteger(items + ITEM_SIZE * (row + i - 1) + ITEM_PARAM) ~= param then
        return log(ERROR, "Ally Deliveries: the Send Goods amount row is not the native one, no 1 button")
      end
    end
    local copy = core.allocate(ITEM_SIZE * (count + 2))
    core.copyMemory(copy, items, ITEM_SIZE * (row + 1))
    core.copyMemory(copy + ITEM_SIZE * (row + 1), items + ITEM_SIZE * row, ITEM_SIZE * (count + 1 - row))
    core.writeInteger(copy + ITEM_SIZE * row + ITEM_PARAM, AMOUNT_ONE)
    for i = 0, #AMOUNT_ROW do core.writeInteger(copy + ITEM_SIZE * (row + i) + ITEM_X, ROW_LEFT + ROW_STEP * i) end
    ui.game.UI.Menu(ui.ffi.cast("Menu *", menu), ui.ffi.cast("MenuItem *", copy))
  end
  if b.sendMenu then
    local ok, err = pcall(addAmountOne, b.sendMenu)
    if not ok then log(ERROR, "send menu: " .. tostring(err)) end
  end

  local function localPlayer() return readInteger(b.pLocalPlayer) end
  local function selectedAlly() return readInteger(b.pAllyIds + 4 * readInteger(b.pAllySlot)) end

  local function label(s, x, y) R.renderTextToScreenConst(R.textManager, s, x, y, 0, COLOR, FONT, false, 0) end
  local function frame(l, t, r, bottom) R.drawBorderBox(R.pencilRenderCore, l, t, r, bottom, R.Colors.pGreyishYellow[0]) end
  local function shade(l, t, r, bottom) R.drawBlendedBlackBox(R.pencilRenderCore, l, t, r, bottom, BLEND) end
  local symbolRuns = {}
  for row, line in ipairs(SYMBOL) do
    for from, to in line:gmatch("()#+()") do symbolRuns[#symbolRuns + 1] = { from - 1, row - 1, to - from } end
  end
  local function symbol(x, y)
    local color = R.Colors.pGreyishYellow[0]
    -- drawColorBox fills right and bottom inclusive
    for _, r in ipairs(symbolRuns) do R.drawColorBox(R.pencilRenderCore, x + r[1], y + r[2], x + r[1] + r[3] - 1, y + r[2], color) end
  end
  -- Menus draw shifted by the draw offset; the mouse is tested without it, as the game does.
  local function inside(x, y, w, h)
    x, y = x - readInteger(b.pDrawOffsetX), y - readInteger(b.pDrawOffsetY)
    return input.isMouseInsideBox(input.mouseState, x, y, w, h) == 1
  end

  local function setChoice(player, ally, good, period)
    choice = period
    local e = schedule.get(player, ally, good)
    if e == nil then return end
    if period == 0 then schedule.remove(player, ally, good) else e.period = period end
  end

  local function dropDown(x, y)
    local good = readInteger(b.pSelectedGood)
    if good < 0 then open, shownFor, atX = false, nil, nil return end
    good = good + 1
    local player, ally = localPlayer(), selectedAlly()
    local key = ally * 100 + good
    local e = schedule.get(player, ally, good)
    if key ~= shownFor then choice, open, shownFor = e and e.period or 0, false, key end
    full = e == nil and #schedule.goods(player, ally) >= MAX_GOODS

    local hx, hy = x + DX, y + DY
    atX, atY = hx, hy
    -- A press on a list row picks it; a press anywhere else but the field closes the list. A press
    -- on the field reaches panelClicked.
    local down = user32.GetAsyncKeyState(VK_LBUTTON) < 0
    if open and down and not wasDown and not inside(hx, hy, DW, ROW) then
      open = false
      for i, period in ipairs(CHOICES) do
        if inside(hx, hy + LIST + ROW * (i - 1), DW, ROW) then setChoice(player, ally, good, period) end
      end
    end
    wasDown = down

    -- The symbol and the field: the current choice, and the arrow cell that opens the list.
    symbol(hx + SYMBOL_X, hy + 3)
    shade(hx, hy, hx + DW, hy + ROW)
    frame(hx, hy, hx + DW, hy + ROW)
    label(text(LABELS[choice]), hx + 5, hy + 2)
    if not full then
      shade(hx + DW - ARROW, hy, hx + DW, hy + ROW)
      frame(hx + DW - ARROW, hy, hx + DW, hy + ROW)
      label(open and "^" or "v", hx + DW - ARROW + 5, hy + 2)
    end

    -- The lines below, while the list is closed: the tax and the used repeats of this ally.
    local lx, ly = hx + SYMBOL_X, hy + ROW + LINE_GAP
    if not open and taxRate > 0 then
      label(string.format(text("tax"), taxRate), lx, ly)
      ly = ly + LINE
    end
    if not open then label(string.format(text("used"), #schedule.goods(player, ally), MAX_GOODS), lx, ly) end

    if open then
      -- The list, over the menu border: one frame; the current choice on a darker
      -- band, the row under the mouse outlined.
      local top = hy + LIST
      shade(hx, top, hx + DW, top + ROW * #CHOICES)
      shade(hx, top, hx + DW, top + ROW * #CHOICES)
      shade(hx, top, hx + DW, top + ROW * #CHOICES)
      for i, period in ipairs(CHOICES) do
        local oy = top + ROW * (i - 1)
        if period == choice then shade(hx + 1, oy, hx + DW - 1, oy + ROW) end
        if inside(hx, oy, DW, ROW) then frame(hx + 2, oy + 1, hx + DW - 2, oy + ROW - 1) end
        label(text(LABELS[period]), hx + 8, oy + 2)
      end
      frame(hx, top, hx + DW, top + ROW * #CHOICES)
    end
  end

  -- A click on the field reaches the native action handler with SEND_PANEL and opens or closes the list.
  local function panelClicked()
    if atX == nil or full or not inside(atX, atY, DW, ROW) then return end
    open = not open
  end

  local sendRender
  sendRender = core.hookCode(function(param)
    if param == AMOUNT_ONE then
      local x, y = R.ButtonState.x, R.ButtonState.y
      local result = sendRender(param)
      R.renderNumber2(R.textManager, 1, x + ONE_X, y + ONE_Y, 0, ONE_COLOR, 0, ONE_FONT, false, 0)
      return result
    end
    if param ~= SEND_PANEL or readInteger(b.pModal) == REQUEST_MENU then return sendRender(param) end
    local result = sendRender(param)
    local ok, err = pcall(dropDown, R.ButtonState.x, R.ButtonState.y)
    if not ok then log(ERROR, "send menu: " .. tostring(err)) end
    return result
  end, b.sendRender, 1, CallingConvention.CDECL, 5)

  local function portraitGoods(slot)
    local ally = readInteger(b.pAllyIds + 4 * slot)
    local goods = schedule.goods(localPlayer(), ally)
    local x, y = R.ButtonState.x, R.ButtonState.y + R.ButtonState.height + 2
    for i, good in ipairs(goods) do
      R.renderGM(R.textureRenderCore, GOODS_GM, SMALL_GOOD_ICON + good - 2, x + ICON_STEP * (i - 1), y)
    end
  end

  local alliesRender
  alliesRender = core.hookCode(function(param)
    local result = alliesRender(param)
    if param >= PORTRAIT_FIRST and param <= PORTRAIT_LAST and param - 1 < readInteger(b.pAlliesCount) then
      local ok, err = pcall(portraitGoods, param - 1)
      if not ok then log(ERROR, "allies menu: " .. tostring(err)) end
    end
    return result
  end, b.alliesRender, 1, CallingConvention.CDECL, 6)

  -- Thumbs-up in Send Goods: the native send runs unchanged; the chosen repeat is stored with it.
  local action
  action = core.hookCode(function(param)
    -- The native amount buttons add their amount; the native code has no case for this one.
    if param == AMOUNT_ONE then
      core.writeInteger(b.pAmount, readInteger(b.pAmount) + 1)
      return 0
    end
    if param == SEND_PANEL and readInteger(b.pModal) ~= REQUEST_MENU then
      local ok, err = pcall(panelClicked)
      if not ok then log(ERROR, "send menu: " .. tostring(err)) end
    elseif param == THUMBS_UP and readInteger(b.pModal) ~= REQUEST_MENU then
      local good, amount = readInteger(b.pSelectedGood), readInteger(b.pAmount)
      if good > -1 and amount > 0 then
        local player, ally = localPlayer(), selectedAlly()
        if choice == 0 then schedule.remove(player, ally, good + 1)
        elseif not full then schedule.set(player, ally, good + 1, amount, choice) end
      end
    end
    return action(param)
  end, b.action, 1, CallingConvention.CDECL, 5)

  return function(good)
    local p = R.getTextStringInGroupAtOffset(R.textManager, 2, good)
    return ui.ffi.string(p)
  end
end

return menus
