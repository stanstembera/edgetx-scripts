--	RESULT widget: times of the recorded flights, longest first.
--	The DLGF3K widget has to be placed on some screen of the same model.

local core = ...
local tr = core.tr

local function create()
	return { count = -1 }
end

local function wakeup(widget)
	local results = core.results
	if results ~= widget.results or #results ~= widget.count then
		widget.results = results
		widget.count = #results
		lcd.invalidate()
	end
end

local function paint(widget)
	local w, h = lcd.getWindowSize()
	local results = core.results
	local top = core.titleBar(w, tr("RESULTS"), tostring(#results), false) + 2

	lcd.color(core.textColor())
	lcd.font(FONT_L)
	local timeW, rowH = lcd.getTextSize("0000.0s")
	lcd.font(FONT_S)
	local numberW, numberH = lcd.getTextSize("00.")

	if #results == 0 then
		lcd.drawText(6, top + 4, tr("No flights yet"))
		return
	end

	local colW = numberW + timeW + 24
	local columns = math.max(1, math.floor(w / colW))
	local rows = math.max(1, math.floor((h - top) / rowH))
	colW = math.floor(w / columns)
	for i = 1, math.min(#results, rows * columns) do
		local x = math.floor((i-1) / rows) * colW
		local y = top + ((i-1) % rows) * rowH
		lcd.font(FONT_S)
		lcd.drawText(x + 6 + numberW, y + math.floor((rowH - numberH)*0.7), i..".", RIGHT)
		lcd.font(FONT_L)
		lcd.drawText(x + 14 + numberW, y, core.dec(results[i]).."s")
	end
end

return {
	key = "dlgres",
	name = function() return tr("DLG results") end,
	create = create,
	wakeup = wakeup,
	paint = paint,
	title = false
}
