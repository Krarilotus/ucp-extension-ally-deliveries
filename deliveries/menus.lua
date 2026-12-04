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
local VK_LBUTTON = 0x01

local CHOICES = { 0, 1, 3, 12 }
local LABELS = { [0] = "none", [1] = "monthly", [3] = "quarterly", [12] = "yearly" }

-- Drop-down position inside the "Choose Goods" line, beside the native good and amount.
local DX, DY, DW, ROW = 210, 10, 200, 14
local ICON_STEP, ICONS_SHOWN = 25, 4

local menus = {}

function menus.install(b, taxRate, ui)
  local R, input = ui.game.Rendering, ui.game.Input
  local readInteger = core.readInteger
  local choice, open, shownFor, wasDown = 0, false, nil, false
  -- The left mouse button, read directly: the game has no click target where the drop-down is drawn.
  pcall(ui.ffi.cdef, "short __stdcall GetAsyncKeyState(int vKey);")
  local user32 = ui.ffi.load("user32")

  local function localPlayer() return readInteger(b.pLocalPlayer) end
  local function selectedAlly() return readInteger(b.pAllyIds + 4 * readInteger(b.pAllySlot)) end

  local function label(s, x, y) R.renderTextToScreenConst(R.textManager, s, x, y, 0, COLOR, FONT, false, 0) end
  local function box(l, t, r, bottom)
    R.drawBlendedBlackBox(R.pencilRenderCore, l, t, r, bottom, BLEND)
    R.drawBorderBox(R.pencilRenderCore, l, t, r, bottom, R.Colors.pGreyishYellow[0])
  end
  local function inside(x, y, w, h) return input.isMouseInsideBox(input.mouseState, x, y, w, h) == 1 end

  local function setChoice(player, ally, good, period)
    choice = period
    local e = schedule.get(player, ally, good)
    if e == nil then return end
    if period == 0 then schedule.remove(player, ally, good) else e.period = period end
  end

  local function dropDown(x, y)
    local down = user32.GetAsyncKeyState(VK_LBUTTON) < 0
    local click = down and not wasDown
    wasDown = down
    local good = readInteger(b.pSelectedGood)
    if good < 0 then open, shownFor = false, nil return end
    good = good + 1
    local player, ally = localPlayer(), selectedAlly()
    local key = ally * 100 + good
    if key ~= shownFor then
      local e = schedule.get(player, ally, good)
      choice, open, shownFor = e and e.period or 0, false, key
    end

    local hx, hy = x + DX, y + DY
    box(hx, hy, hx + DW, hy + ROW)
    label(text("repeat") .. ": " .. text(LABELS[choice]) .. " v", hx + 4, hy + 2)
    if open then
      for i, period in ipairs(CHOICES) do
        local oy = hy + ROW * i
        box(hx, oy, hx + DW, oy + ROW)
        if inside(hx, oy, DW, ROW) then R.drawBorderBox(R.pencilRenderCore, hx + 1, oy + 1, hx + DW - 1, oy + ROW - 1, R.Colors.pGreyishYellow[0]) end
        label(text(LABELS[period]), hx + 4, oy + 2)
        if click and inside(hx, oy, DW, ROW) then setChoice(player, ally, good, period) end
      end
      if click then open = false end
    else
      if taxRate > 0 then label(string.format(text("tax"), taxRate), hx + 4, hy + ROW + 3) end
      if click and inside(hx, hy, DW, ROW) then open = true end
    end
  end

  local sendRender
  sendRender = core.hookCode(function(param)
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
      if i > ICONS_SHOWN then
        label("+" .. (#goods - ICONS_SHOWN), x + ICON_STEP * ICONS_SHOWN, y + 4)
        break
      end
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
    if param == THUMBS_UP and readInteger(b.pModal) ~= REQUEST_MENU then
      local good, amount = readInteger(b.pSelectedGood), readInteger(b.pAmount)
      if good > -1 and amount > 0 then
        local player, ally = localPlayer(), selectedAlly()
        if choice == 0 then schedule.remove(player, ally, good + 1)
        else schedule.set(player, ally, good + 1, amount, choice) end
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
