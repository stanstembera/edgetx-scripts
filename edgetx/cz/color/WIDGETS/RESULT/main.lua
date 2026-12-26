--[[

  ============================
  ===  R E S U L T S       ===
  ============================

  Widget pro barevná rádia: časy letů od nejdelšího. Česká verze.
  Na některé obrazovce stejného modelu musí být widget DLGF3K nebo MOTOR,
  od něj se časy přebírají.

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
	lcd.drawText(6, 3, "VÝSLEDKY", BOLD + COLOR_THEME_PRIMARY2)
	lcd.drawText(w - 6, 3, tostring(#results), BOLD + RIGHT + COLOR_THEME_PRIMARY2)

	if #results == 0 then
		lcd.drawText(6, 30, "Zatím žádné lety", COLOR_THEME_PRIMARY1)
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
