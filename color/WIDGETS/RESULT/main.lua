--[[

  ============================
  ===  R E S U L T S       ===
  ============================

  Color display widget listing the times of the recorded flights, longest
  first. Reads the global logBook filled by the DLGF3K / MOTOR widget, which
  has to be placed on some screen of the same model.

--]]

local options = {}

local function create(zone, opts)
	return { zone = zone }
end

local function refresh(widget)
	local w, h = widget.zone.w, widget.zone.h
	local results = logBook or {}
	local rowH = 28
	local rows = math.max(1, math.floor((h - 24) / rowH))
	local columns = math.max(1, math.floor(w / 150))
	local colW = math.floor(w / columns)

	lcd.drawFilledRectangle(0, 0, w, h, COLOR_THEME_SECONDARY3)
	lcd.drawFilledRectangle(0, 0, w, 24, COLOR_THEME_SECONDARY1)
	lcd.drawText(6, 3, "RESULTS", BOLD + COLOR_THEME_PRIMARY2)
	lcd.drawText(w - 6, 3, tostring(#results), BOLD + RIGHT + COLOR_THEME_PRIMARY2)

	if #results == 0 then
		lcd.drawText(6, 30, "No flights yet", COLOR_THEME_PRIMARY1)
		return
	end

	for i = 1, math.min(#results, rows * columns) do
		local x = math.floor((i-1) / rows) * colW
		local y = 26 + ((i-1) % rows) * rowH
		lcd.drawText(x + 30, y + 7, i..".", SMLSIZE + RIGHT + COLOR_THEME_SECONDARY1)
		lcd.drawText(x + 38, y, string.format("%.1f", results[i]).."s", MIDSIZE + COLOR_THEME_PRIMARY1)
	end
end

return { name = "RESULT", options = options, create = create, refresh = refresh }
