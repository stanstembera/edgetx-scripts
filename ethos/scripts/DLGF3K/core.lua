--	Shared code of the Ethos scripts. Returns the table "core".

local core = {
	SAMPLES = 160,				-- altitude samples per flight (also the length of AltGraph in the CSV)
	EMPTY = -10,				-- value of an unused sample
	logDir = "/logs",
	results = {}				-- times of the recorded flights, longest first
}

local floor = math.floor

--  ================================
--	  texts
--  ================================
local czech = {
	["Launch switch"] = "Startovací přepínač",
	["Flight ends by"] = "Konec letu určí",
	["Altimeter"] = "Výškoměr",
	["Switch"] = "Přepínač",
	["Altitude sensor"] = "Senzor výšky",
	["Save CSV log"] = "Ukládat lety",
	["Sounds"] = "Zvuky",
	["Demo switch"] = "Demo přepínač",
	["READY"] = "PŘIPRAVEN",
	["LAUNCH"] = "START",
	["GLIDE"] = "KLUZ",
	["Alt"] = "Výška",
	["Max alt"] = "Max výška",
	["Launch"] = "Vyhození",
	["Lap"] = "Kluz",
	["Flight"] = "Let",
	["Receiver"] = "Přijímač",
	["LOG NOT SAVED"] = "Let neuložen",
	["Choose the launch switch"] = "Zvol startovací přepínač",
	["No altitude sensor"] = "Chybí senzor výšky",
	["RESULTS"] = "Výsledky",
	["DLG results"] = "DLG výsledky",
	["No flights yet"] = "Zatím žádné lety",
	["Flight viewer"] = "Prohlížeč letů",
	["No logbook found in "] = "Žádné záznamy v ",
	["Not a logbook file"] = "Soubor není záznam letů",
	["No flights in this file"] = "V souboru nejsou lety",
	["Cannot open the file"] = "Soubor nejde otevřít",
	["Reading..."] = "Načítám...",
	["No graph data"] = "Graf není k dispozici",
	["Back"] = "Zpět",
	["Open"] = "Otevřít",
	["Older"] = "Starší",
	["Newer"] = "Novější",
	["Older flights"] = "Starší lety",
	["Newer flights"] = "Novější lety",
	["Older files"] = "Starší soubory",
	["Newer files"] = "Novější soubory",
	["Duration"] = "Délka letu"
}

core.tr = function(text)
	local locale = system.getLocale()
	if locale == "cs" or locale == "cz" then
		return czech[text] or text
	end
	return text
end

--  ================================
--	  helpers
--  ================================
core.dec = function(number)
	return string.format("%.1f", number)
end

core.modelKey = function()						-- identifies the active model
	return model.path and model.path() or model.name()
end

core.addResult = function(seconds)
	local results = core.results
	results[#results+1] = seconds
	table.sort(results, function(a, b) return a > b end)
end

--  ================================
--	  demo flight
--  ================================
core.demoGlider = function(t, number)			-- altitude (m) t seconds after the launch, 3 s climb and 45 s glide
	if t <= 0 then return 0 end
	local top = 45 + number * 7 % 16			-- every launch is a bit different
	if t < 3 then
		return top * (1 - (1 - t/3)^2)
	end
	local u = (t - 3) / 45
	if u >= 1 then return 0 end
	return (1 - u) * (top - 15 * math.sin(3 * math.pi * u))	-- sinks, a weak thermal in the middle
end

--  ================================
--	  altitude graph data
--  ================================
core.newGraph = function(xMax, yMax)
	return {
		alts = {},								-- altitude samples
		count = 0,								-- used samples
		size = core.SAMPLES,					-- samples across the graph width
		xMax = xMax,							-- X-axis max value (s)
		xScale = 5,								-- X-axis marker interval (s)
		yMax = yMax,							-- Y-axis max value (m)
		yScale = 10								-- Y-axis marker interval (m)
	}
end

core.fitY = function(g, altitude)				-- grow the Y-axis in 10 m steps
	if altitude > g.yMax then
		g.yMax = math.ceil(altitude/10) * 10
	end
	g.yScale = 10
	while g.yMax/g.yScale > 6 do
		g.yScale = g.yScale * 2
	end
end

local function rescaleX(g)						-- graph is full: drop every 4th sample, X-axis +33 %
	local j = 0
	for i = 1, g.count do
		if i % 4 ~= 0 then
			j = j + 1
			g.alts[j] = g.alts[i]
		end
	end
	for i = j + 1, g.count do
		g.alts[i] = nil
	end
	g.count = j
	g.xMax = g.xMax * 4/3
	g.xScale = 10
	while g.xMax/g.xScale > 7 do
		g.xScale = g.xScale + 10
	end
end

core.addSample = function(g, elapsed, altitude)	-- store the altitude when its time has come
	core.fitY(g, altitude)
	for _ = 1, 20 do							-- catches up after a pause
		if elapsed <= (g.count + 1) * g.xMax / g.size then break end
		if g.count >= g.size then
			rescaleX(g)
		else
			g.count = g.count + 1
			g.alts[g.count] = altitude
		end
	end
end

--  ================================
--	  CSV logbook, same format as the EdgeTX scripts
--  ================================
core.writeLog = function(flight)
	local dec = core.dec
	local t, l = flight.takeOff, flight.landing
	local name = string.gsub(model.name(), '[/\\:*?"<>|]', "_")
	local path = core.logDir.."/"..name..(flight.demo and "-DEMO" or "").."-LogBook-"..t.year.."-"..t.month.."-"..t.day..".csv"

	local file = io.open(path, "r")
	local newFile = file == nil
	if file then file:close() end

	file = io.open(path, "a")
	if file == nil and os.mkdir then			-- fresh storage without the logs folder
		os.mkdir(core.logDir)
		file = io.open(path, "a")
	end
	if file == nil then return false end

	if newFile then
		file:write("Date,TakeOff,Land,FlightNo,LaunchAltitude,MaxAltitude,MaxSpeed,Duration,Lap,AltGraph\r\n")
	end

	local samples = {}
	for i = 1, core.SAMPLES do
		samples[i] = string.format("%.1f", flight.graph.alts[i] or core.EMPTY)
	end
	local ok = file:write(string.format("%04d-%02d-%02d,%02d:%02d:%02d,%02d:%02d:%02d,%d,",
		t.year, t.month, t.day, t.hour, t.min, t.sec, l.hour, l.min, l.sec, flight.number)
		..dec(flight.launchAlt)..","..dec(flight.maxAlt)..","..dec(flight.maxSpeed)
		..","..dec(flight.duration)..","..dec(flight.lap)..","
		..table.concat(samples, "_").."\r\n")
	file:close()
	return ok ~= nil
end

--  ================================
--	  drawing
--  ================================
local big = system.getVersion().lcdWidth >= 640	-- 800x480 displays need larger fonts
local SMALL = big and FONT_S or FONT_XS
local S_BOLD = FONT_S_BOLD or FONT_S				-- some radios do not have all bold fonts
local SMALL_BOLD = big and S_BOLD or FONT_XS_BOLD or FONT_XS
local TITLE = big and FONT_STD_BOLD or S_BOLD

local VALUE_FONTS = {}							-- from the largest
for _, name in ipairs({ "FONT_XL", "FONT_L_BOLD", "FONT_L", "FONT_STD_BOLD", "FONT_S_BOLD", "FONT_S" }) do
	if _G[name] then VALUE_FONTS[#VALUE_FONTS+1] = _G[name] end
end

local LAUNCH_COLOR = lcd.RGB(255, 140, 0)
local ACTIVE_COLOR = lcd.RGB(255, 170, 0)		-- title bar while a flight is running
local TITLE_COLOR = lcd.RGB(20, 48, 79)
local WARNING_COLOR = lcd.RGB(230, 40, 40)
local BLACK_COLOR, WHITE_COLOR = lcd.RGB(0, 0, 0), lcd.RGB(255, 255, 255)
local GRID_COLOR = lcd.RGB(130, 130, 130)

--	Graph colors by vertical speed: red (sink) - yellow (level) - green (climb)
local VARIO_MAX = 3								-- climb / sink with the full color (m/s)
local VARIO_STEPS = 10							-- shades in each direction
local SINK, LEVEL, CLIMB = { 240, 95, 85 }, { 245, 220, 110 }, { 85, 200, 100 }

local varioColors = {}							-- [-VARIO_STEPS .. VARIO_STEPS]
for i = -VARIO_STEPS, VARIO_STEPS do
	local target = i < 0 and SINK or CLIMB
	local part = math.abs(i) / VARIO_STEPS
	local c = {}
	for j = 1, 3 do
		c[j] = floor(LEVEL[j] + (target[j] - LEVEL[j]) * part + 0.5)
	end
	varioColors[i] = lcd.RGB(c[1], c[2], c[3])
end

local function textColor()
	return lcd.themeColor(THEME_DEFAULT_COLOR)
end
core.textColor = textColor

local function fitFont(text, w, h, fonts)		-- sets the largest font that fits, returns the text height
	local textH
	for _, font in ipairs(fonts) do
		lcd.font(font)
		local tw
		tw, textH = lcd.getTextSize(text)
		if tw <= w and textH <= h then break end
	end
	return textH
end
core.fitFont = fitFont

core.titleBar = function(w, left, right, active)	-- returns the height
	lcd.font(TITLE)
	local _, textH = lcd.getTextSize("0")
	local h = textH + 6
	lcd.color(active and ACTIVE_COLOR or TITLE_COLOR)
	lcd.drawFilledRectangle(0, 0, w, h)
	lcd.color(active and BLACK_COLOR or WHITE_COLOR)
	lcd.drawText(6, 3, left)
	lcd.drawText(w - 6, 3, right, RIGHT)
	return h
end

core.drawGraph = function(g, x, y, w, h, launchAlt)
	lcd.font(SMALL)
	local gutter, textH = lcd.getTextSize("0000")	-- room for the altitude scale
	gutter = gutter + 6
	local foot = h >= 6*textH and textH + 4 or 3	-- room for the time scale
	local gx, gy = x + gutter, y + floor(textH/2)
	local gw, gh = w - gutter - 6, h - foot - floor(textH/2)
	local bottom = gy + gh
	local yRatio = gh / g.yMax
	local text = textColor()

	-- altitude trace filled by vertical speed, with an edge on the top
	local alts, count = g.alts, g.count
	local xRatio = gw / g.size
	local step = g.xMax / g.size				-- seconds per sample
	local span = math.max(1, floor(0.75/step + 0.5))	-- speed is averaged over about 1.5 s
	local shades = VARIO_STEPS / (VARIO_MAX * step)
	local rect, color = lcd.drawFilledRectangle, lcd.color
	local left = gx
	for i = 1, count do
		local right = gx + floor(i * xRatio)
		local height = math.min(floor(alts[i] * yRatio), gh)
		if height > 0 and right > left then
			local from, to = math.max(i - span, 1), math.min(i + span, count)
			local shade = 0
			if to > from then
				shade = floor((alts[to] - alts[from]) / (to - from) * shades + 0.5)
				shade = math.max(-VARIO_STEPS, math.min(shade, VARIO_STEPS))
			end
			color(varioColors[shade])
			rect(left, bottom - height, right - left, height)
			color(text)
			rect(left, bottom - height, right - left, 2)
		end
		left = right
	end

	-- altitude scale
	for i = g.yScale, g.yMax, g.yScale do
		local ly = bottom - floor(i * yRatio)
		lcd.color(GRID_COLOR)
		lcd.pen(DOTTED)
		lcd.drawLine(gx, ly, gx + gw, ly)
		lcd.pen(SOLID)
		lcd.color(text)
		lcd.drawText(gx - 4, ly - floor(textH/2), tostring(floor(i)), RIGHT)
	end

	-- time scale
	if foot > 3 then
		for i = g.xScale, g.xMax - 1, g.xScale do
			local lx = gx + floor(i * gw / g.xMax)
			lcd.drawLine(lx, bottom, lx, bottom + 3)
			if lx < gx + gw - gutter/2 then
				lcd.drawText(lx, bottom + 3, floor(i).."s", CENTERED)
			end
		end
	end

	-- launch altitude
	if launchAlt and launchAlt > 0 and launchAlt <= g.yMax then
		lcd.color(LAUNCH_COLOR)
		rect(gx, bottom - floor(launchAlt * yRatio), gw, 2)
	end

	lcd.color(text)
	lcd.drawLine(gx, gy, gx, bottom)
	lcd.drawLine(gx, bottom, gx + gw, bottom)
end

core.panelWidth = function(w)					-- info panel next to a graph
	return math.max(110, floor(w * 0.27))
end

--	Largest font usable for all values of the panel. A value may reach up beside its
--	label, but not over it. Returns the font and the text height.
local function panelFont(rows, w, room)
	local labelW = {}
	lcd.font(SMALL)
	for i, row in ipairs(rows) do
		labelW[i] = lcd.getTextSize(row[1])
	end
	for n, font in ipairs(VALUE_FONTS) do
		lcd.font(font)
		local fits, textH = true, nil
		for i, row in ipairs(rows) do
			local tw
			tw, textH = lcd.getTextSize(row[2])
			if tw > w - 12 or textH > room + 6 or (textH > room and labelW[i] + tw > w - 16) then
				fits = false
				break
			end
		end
		if fits or n == #VALUE_FONTS then return font, textH end
	end
end

--	rows: { { label, value, warning }, ... }
--	label in the top left corner of the row, value below it; one line in low rows
core.drawPanel = function(rows, x, y, w, h)
	local rowH = floor(h / #rows)
	local text = textColor()
	lcd.font(SMALL)
	local _, labelH = lcd.getTextSize("0")
	local room = rowH - labelH
	local valueFont, valueH = panelFont(rows, w, room)
	for i, row in ipairs(rows) do
		local ry = y + (i-1) * rowH
		if i > 1 then
			lcd.color(GRID_COLOR)
			lcd.drawLine(x, ry, x + w - 1, ry)
		end
		lcd.color(text)
		lcd.font(SMALL)
		if rowH >= 2.2*labelH then
			lcd.drawText(x + 5, ry + 1, row[1])
			lcd.color(row[3] and WARNING_COLOR or text)
			lcd.font(valueFont)
			lcd.drawText(x + w - 6, ry + labelH + floor((room - valueH)/2), row[2], RIGHT)
		else
			lcd.drawText(x + 5, ry + floor((rowH - labelH)/2), row[1])
			lcd.color(row[3] and WARNING_COLOR or text)
			local lowH = fitFont(row[2], w * 0.6, rowH, { S_BOLD, SMALL_BOLD })
			lcd.drawText(x + w - 6, ry + floor((rowH - lowH)/2), row[2], RIGHT)
		end
	end
end

--	view: title, state, active, number, rows, brief, graph, launchAlt, notice
--	rows[1] is the main value, brief is the one line summary of small widgets
core.drawFlight = function(w, h, view)
	local main = view.rows[1]
	lcd.font(SMALL)
	local _, smallH = lcd.getTextSize("0")

	if h < 6*smallH or w < 150 then				-- tiny: values only
		lcd.color(textColor())
		lcd.drawText(5, 2, view.state.."  #"..view.number)
		fitFont(main[2], w - 10, h - smallH - 2, VALUE_FONTS)
		lcd.drawText(5, smallH + 2, main[2])
		return
	end

	if w >= 300 and h >= 10*smallH then			-- full: graph and info panel
		local barH = core.titleBar(w, view.title, view.state.."   #"..view.number, view.active)
		local panelW = core.panelWidth(w)
		core.drawGraph(view.graph, 0, barH, w - panelW, h - barH, view.launchAlt)
		lcd.color(GRID_COLOR)
		lcd.drawLine(w - panelW, barH, w - panelW, h - 1)
		core.drawPanel(view.rows, w - panelW + 1, barH, panelW - 1, h - barH)
		if view.notice then
			lcd.font(FONT_STD_BOLD)
			lcd.color(WARNING_COLOR)
			lcd.drawText(floor((w - panelW)/2) + 15, barH + smallH, view.notice, CENTERED)
		end
	else										-- compact: graph and one line of values
		local barH = core.titleBar(w, view.state.."  "..main[2], "#"..view.number, view.active)
		core.drawGraph(view.graph, 0, barH, w, h - barH - smallH - 2, view.launchAlt)
		lcd.font(SMALL)
		lcd.color(view.notice and WARNING_COLOR or textColor())
		lcd.drawText(5, h - smallH - 1, view.notice or view.brief)
	end
end

return core
