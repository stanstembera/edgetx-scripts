--[[

  Shared code of the color display scripts: altitude graph, CSV logbook,
  sensor helpers and widget layout. Loaded by the DLGF3K and MOTOR widgets
  and by the LOGVIEW tool, it does nothing on its own.

  Stanley J. Stembera

  Notes for editing:
    - a widget may use about 20 000 Lua instructions per refresh, then the
      firmware disables it ("CPU limit"), so keep the graph loop short
    - all coordinates are relative to the widget, nothing depends on LCD size

--]]

local lib = {}

lib.SAMPLES = 160				-- altitude samples per flight (also the length of AltGraph in the CSV)
lib.EMPTY = -10					-- value of an unused sample

local floor = math.floor

local LAUNCH_COLOR = lcd.RGB(255, 140, 0)

--  ================================
--	  helpers
--  ================================
local round = function(number, decimals)
	local mult = 10^(decimals or 0)
	return floor(number * mult + 0.5) / mult
end

lib.decimalZero = function(number)
	return string.format("%.1f", number)
end

lib.fieldId = function(name)
	local info = getFieldInfo(name)
	return info and info.id or 0
end

lib.number = function(id)						-- sensor value as a number, 0 if there is none
	if id == 0 then return 0 end
	local v = getValue(id)
	return type(v) == "number" and v or 0
end

lib.modelKey = function()						-- identifies the active model
	local info = model.getInfo()
	return info.filename or info.name
end

lib.resetBaro = function()
	for i = 0, (MAX_SENSORS or 32) - 1 do
		local sensor = model.getSensor(i)
		if sensor and string.lower(sensor.name) == "alt" then
			model.resetSensor(i)
			break
		end
	end
end

lib.beep = function(enabled, length)
	if enabled then
		playTone(1500, length, 0, PLAY_NOW)
	end
end

lib.addResult = function(seconds)				-- share flight results with the RESULT widget, longest first
	logBook = logBook or {}
	logBook[#logBook+1] = seconds
	table.sort(logBook, function(a, b) return a > b end)
end

--  ================================
--	  altitude graph data
--  ================================
lib.newGraph = function(xMax, yMax)
	return {
		alts = {},								-- altitude samples
		count = 0,								-- used samples
		size = lib.SAMPLES,						-- samples across the graph width
		xMax = xMax,							-- X-axis max value (s)
		xScale = 5,								-- X-axis marker interval (s)
		yMax = yMax,							-- Y-axis max value (m)
		yScale = 10								-- Y-axis marker interval (m)
	}
end

lib.fitY = function(g, altitude)				-- grow the Y-axis in 10 m steps
	if altitude > g.yMax then
		g.yMax = math.ceil(altitude/10) * 10
	end
	g.yScale = 10
	while g.yMax/g.yScale > 6 do
		g.yScale = g.yScale * 2
	end
end

local rescaleX = function(g)					-- graph is full: drop every 4th sample, X-axis +33 %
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

lib.addSample = function(g, elapsed, altitude)	-- store the altitude when its time has come
	lib.fitY(g, altitude)
	for _ = 1, 20 do							-- catches up after a pause, a few samples per refresh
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
--	  CSV logbook
--  ================================
--	flight: takeOff, landing (getDateTime tables), number, launchAlt, maxAlt,
--	maxSpeed, duration, lap, graph. Returns true when the line was written.
lib.writeLog = function(flight)
	local dec = lib.decimalZero
	local t, l = flight.takeOff, flight.landing
	local fileName = "/LOGS/"..model.getInfo().name.."-LogBook-"..t.year.."-"..t.mon.."-"..t.day..".csv"
	local newFile = true

	local file = io.open(fileName, "r")
	if file ~= nil then
		newFile = false
		io.close(file)
	end

	file = io.open(fileName, "a")
	if file == nil and mkdir then				-- fresh storage without the LOGS folder
		mkdir("/LOGS")
		file = io.open(fileName, "a")
	end
	if file == nil then return false end

	if newFile then
		io.write(file, "Date,TakeOff,Land,FlightNo,LaunchAltitude,MaxAltitude,MaxSpeed,Duration,Lap,AltGraph\r\n")
	end

	local g = flight.graph
	local samples = {}
	for i = 1, lib.SAMPLES do
		samples[i] = round(g.alts[i] or lib.EMPTY, 2)
	end

	io.write(file, string.format("%04d-%02d-%02d,%02d:%02d:%02d,%02d:%02d:%02d,",
		t.year, t.mon, t.day, t.hour, t.min, t.sec, l.hour, l.min, l.sec)
		..flight.number..","..dec(flight.launchAlt)..","..dec(flight.maxAlt)..","..dec(flight.maxSpeed)
		..","..dec(flight.duration)..","..dec(flight.lap)..",")
	io.write(file, table.concat(samples, "_").."\r\n")
	io.close(file)
	return true
end

--  ================================
--	  drawing
--  ================================
lib.drawGraph = function(g, x, y, w, h, launchAlt)
	local gutter = 30							-- room for the altitude scale
	local foot = h >= 110 and g.xMax and 18 or 2	-- room for the time scale
	local gx, gy = x + gutter, y + 4
	local gw, gh = w - gutter - 4, h - foot - 4
	local bottom = gy + gh
	local yRatio = gh / g.yMax

	-- filled altitude trace with a dark top edge
	local xRatio = gw / g.size
	local alts = g.alts
	local fill, edge = COLOR_THEME_FOCUS, COLOR_THEME_SECONDARY1
	local rect = lcd.drawFilledRectangle
	local left = gx
	for i = 1, g.count do
		local right = gx + floor(i * xRatio)
		local height = floor(alts[i] * yRatio)
		if height > gh then height = gh end
		if height > 0 and right > left then
			rect(left, bottom - height, right - left, height, fill)
			rect(left, bottom - height, right - left, 2, edge)
		end
		left = right
	end

	-- altitude scale
	for i = g.yScale, g.yMax, g.yScale do
		local ly = bottom - floor(i * yRatio)
		lcd.drawLine(gx, ly, gx + gw, ly, DOTTED, COLOR_THEME_SECONDARY1)
		lcd.drawText(gx - 4, math.max(ly - 7, y), tostring(floor(i)), SMLSIZE + RIGHT + COLOR_THEME_PRIMARY1)
	end

	-- time scale
	if foot > 2 then
		for i = g.xScale, g.xMax - 1, g.xScale do
			local lx = gx + floor(i * gw / g.xMax)
			lcd.drawLine(lx, bottom, lx, bottom + 3, SOLID, COLOR_THEME_SECONDARY1)
			if lx < gx + gw - 14 then
				lcd.drawText(lx, bottom + 2, floor(i).."s", SMLSIZE + CENTER + COLOR_THEME_PRIMARY1)
			end
		end
	end

	-- launch altitude
	if launchAlt and launchAlt > 0 and launchAlt <= g.yMax then
		local ly = bottom - floor(launchAlt * yRatio)
		rect(gx, ly, gw, 2, LAUNCH_COLOR)
	end

	lcd.drawLine(gx, gy, gx, bottom, SOLID, COLOR_THEME_SECONDARY1)
	lcd.drawLine(gx, bottom, gx + gw, bottom, SOLID, COLOR_THEME_SECONDARY1)
end

--	rows: { { label, value, warning }, ... }
lib.drawPanel = function(rows, x, y, w, h)
	local rowH = floor(h / #rows)
	local font, fontH = 0, 16
	if rowH >= 42 then
		font, fontH = DBLSIZE, 32
	elseif rowH >= 27 then
		font, fontH = MIDSIZE, 24
	end

	for i, row in ipairs(rows) do
		local ry = y + (i-1) * rowH
		local middle = ry + floor(rowH/2)
		if i > 1 then
			lcd.drawLine(x, ry, x + w - 1, ry, SOLID, COLOR_THEME_SECONDARY2)
		end
		lcd.drawText(x + 4, middle - 7, row[1], SMLSIZE + COLOR_THEME_SECONDARY1)
		lcd.drawText(x + w - 5, middle - floor(fontH/2), row[2],
			font + RIGHT + (row[3] and COLOR_THEME_WARNING + BLINK or COLOR_THEME_PRIMARY1))
	end
end

--	view: title, state, active, number, rows, brief, graph, launchAlt, notice
--	rows[1] is the main value, brief is the one line summary of small widgets
lib.drawFlight = function(zone, view)
	local w, h = zone.w, zone.h
	local main = view.rows[1]

	lcd.drawFilledRectangle(0, 0, w, h, COLOR_THEME_SECONDARY3)

	if h < 90 or w < 150 then					-- tiny: values only
		lcd.drawText(4, 2, view.state.."  #"..view.number, SMLSIZE + COLOR_THEME_SECONDARY1)
		lcd.drawText(4, 16, main[2], (h >= 50 and DBLSIZE or 0) + COLOR_THEME_PRIMARY1)
		if h >= 66 then
			lcd.drawText(4, 49, view.brief, SMLSIZE + COLOR_THEME_PRIMARY1)
		end
		return
	end

	-- title bar, highlighted while a flight is running
	local barH = 24
	lcd.drawFilledRectangle(0, 0, w, barH, view.active and COLOR_THEME_ACTIVE or COLOR_THEME_SECONDARY1)
	local barText = view.active and COLOR_THEME_PRIMARY1 or COLOR_THEME_PRIMARY2
	lcd.drawText(w - 6, 3, "#"..view.number, BOLD + RIGHT + barText)

	if w >= 300 and h >= 150 then				-- full: graph and info panel
		local panelW = floor(w * 0.36)
		lcd.drawText(6, 3, view.title, barText)
		lcd.drawText(w - panelW - 6, 3, view.state, BOLD + RIGHT + barText)
		lib.drawGraph(view.graph, 0, barH, w - panelW, h - barH, view.launchAlt)
		lcd.drawLine(w - panelW, barH, w - panelW, h - 1, SOLID, COLOR_THEME_SECONDARY2)
		lib.drawPanel(view.rows, w - panelW + 1, barH, panelW - 1, h - barH)
		if view.notice then
			lcd.drawText(36, barH + 6, view.notice, BOLD + COLOR_THEME_WARNING)
		end
	else										-- compact: graph and one line of values
		lcd.drawText(6, 3, view.state.."  "..main[2], BOLD + barText)
		lib.drawGraph(view.graph, 0, barH, w, h - barH - 16, view.launchAlt)
		lcd.drawText(4, h - 15, view.notice or view.brief, SMLSIZE + (view.notice and COLOR_THEME_WARNING or COLOR_THEME_PRIMARY1))
	end
end

return lib
