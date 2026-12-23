--[[

  ============================
  ===  R E S U L T S       ===
  ============================

  Doplňková stránka telemetrie s časy letů, které zaznamenal skript
  DLGF3K nebo MOTOR.

  212x64 - dva sloupce, nejvýš 10 letů.

--]]

local MAX_ROWS = 5				-- rows per column
local MAX_ENTRIES = MAX_ROWS * 2		-- two columns
local COL_X = { 1, 107 }			-- x of each column

local function init()
end

local function run(event)
    lcd.clear()

    local i = 0
    for _,v in pairs(logBook) do
        local col = math.floor(i / MAX_ROWS) + 1
        local row = i % MAX_ROWS
        lcd.drawText(COL_X[col], row*13, (i+1)..". "..decimalZero(v).."s", MIDSIZE)
        i = i + 1
        if i == MAX_ENTRIES then
            break
        end
    end

    if i == 0 then
        lcd.drawText(56, 28, "Zatim zadne lety", SMLSIZE)
    elseif i > MAX_ROWS then
        lcd.drawLine(104, 0, 104, 63, DOTTED, 0)
    end
end

return {init=init, run=run}
