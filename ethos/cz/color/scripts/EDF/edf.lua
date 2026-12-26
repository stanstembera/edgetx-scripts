--	EDF widget: the main value is the consumed battery capacity in mAh, with an
--	alarm at the reserve. The consumption comes from a mAh sensor. Without one it
--	is calculated from the current sensor.

local language = "cz"			-- texts: "en" or "cz"

--  ================================
--	  variables for user to adjust
--  ================================
local settings = {
	repeatTime = 10,	-- alarm repeats during the flight (s)
	holdTime = 5,		-- a value older than this is lost (s)
	logDir = "/logs"
}

--	Sensors are found by their unit, names depend on the language of the radio.
--	Sensors with these ids are preferred: FrSky ESC, FAS current sensor, redundancy bus.
local preferred = {
	mah = { 0x0B60, 0x0B30 },
	curr = { 0x0B50, 0x0200, 0x0B00 },
	volt = { 0x0B50, 0x0210, 0x0300, 0x0B00 }
}

--	Factors to mAh, A and V
local units = {
	mah = { [UNIT_MILLIAMPERE_HOUR] = 1, [UNIT_AMPERE_HOUR] = 1000 },
	curr = { [UNIT_AMPERE] = 1, [UNIT_MILLIAMPERE] = 0.001 },
	volt = { [UNIT_VOLT] = 1, [UNIT_MILLIVOLT] = 0.001 }
}

local floor = math.floor

--  ================================
--	  texts
--  ================================
local czech = {
	["Battery"] = "Baterie",
	["Battery in use"] = "Vybraná baterie",
	["Tap the new battery"] = "Klepni na novou baterii",
	["No change, used"] = "Beze změny, spotřeba",
	["New battery"] = "Nová baterie",
	["Bat."] = "Bat.",
	["Reserve"] = "Rezerva",
	["Announce every"] = "Hlásit po",
	["mAh or current sensor"] = "Senzor mAh nebo proudu",
	["Reset switch"] = "Přepínač nulování",
	["Motor switch"] = "Přepínač motoru",
	["Save CSV log"] = "Ukládat lety",
	["Sounds"] = "Zvuky",
	["Demo switch"] = "Demo přepínač",
	["FLIGHT"] = "LET",
	["NO LINK"] = "Bez spojení",
	["Flight"] = "Let",
	["Current"] = "Proud",
	["Voltage"] = "Napětí",
	["Max current"] = "Max proud",
	["Min voltage"] = "Min napětí",
	["Used mAh"] = "Spotřeba mAh",
	["Used mAh (from current)"] = "Spotřeba mAh (z proudu)",
	["No mAh or current sensor"] = "Chybí senzor mAh i proudu",
	["LOG NOT SAVED"] = "Let neuložen",
	["mAh SENSOR LOST"] = "Výpadek senzoru mAh",
	["RESERVE - LAND"] = "Rezerva - přistaň",
	["Left"] = "Zbývá",
	["Time to reserve about"] = "Do rezervy zbývá asi"
}

local function tr(text)
	return language == "cz" and czech[text] or text
end

local function dec(number)
	return string.format("%.1f", number)
end

local function minutes(seconds)
	seconds = floor(seconds)
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

--  ================================
--	  sensors
--  ================================
local function readSource(source, factors)		-- value (nil if lost or unknown)
	if source == nil or source:state() ~= true then return nil end
	local value = source:value()
	local age = source:age()
	if type(value) ~= "number" or (age and age > settings.holdTime * 1000) then return nil end
	return value * (factors[source:unit()] or 1)
end

local function appId(source)
	local ok, id = pcall(function() return source:appId() end)		-- only S.Port sensors have it
	return ok and id or nil
end

local function findSensor(list, kind, current)	-- live sensors first, then by preference
	local best, bestRank = current, 1000
	for _, source in ipairs(list) do
		if units[kind][source:unit()] then
			local id = appId(source)
			local rank = 50
			for i, first in ipairs(preferred[kind]) do
				if id and id >= first and id <= first + 15 then
					rank = i
					break
				end
			end
			if id and id >= 0xF100 then rank = 90 end					-- receiver voltage and similar
			if readSource(source, units[kind]) == nil then
				rank = rank + (current and 1000 or 100)					-- never replaces a known sensor by a silent one
			end
			if rank < bestRank then
				best, bestRank = source, rank
			end
		end
	end
	return best
end

local function telemetrySensors()
	local list = {}
	if system.getSources then									-- since Ethos 26.1
		local sources = system.getSources(CATEGORY_TELEMETRY_SENSOR) or {}
		for i = 1, #sources do list[i] = sources[i] end
	else
		for i = 0, 99 do
			local source = system.getSource({ category = CATEGORY_TELEMETRY_SENSOR, member = i })
			if source == nil then break end
			list[#list+1] = source
		end
	end
	return list
end

local function findSensors(p)
	local list = telemetrySensors()
	p.mah = findSensor(list, "mah", p.mah)
	p.curr = findSensor(list, "curr", p.curr)
	p.volt = findSensor(list, "volt", p.volt)
	p.searched = os.clock()
end

local function isOn(switch)
	return switch ~= nil and switch:state() == true
end

--  ================================
--	  battery and flight
--  ================================
--	One state for the whole radio, shared by every instance of the widget.
local pack = nil

--	The options are shared too: a change made in one instance is copied to the others.
local optionNames = { "battery1", "battery2", "battery3", "slot", "reserve", "say", "sensor", "reset", "motor", "saveLog", "sound", "demo" }
local instances = setmetatable({}, { __mode = "k" })

local function setOption(widget, key, value)
	for instance in pairs(instances) do
		instance[key] = value
	end
	widget[key] = value
end

--	Three batteries of the model, one of them is in use. They are chosen by touch.
local BATTERY_STEP, BATTERY_MIN, BATTERY_MAX = 100, 100, 30000

local function capacityOf(options)
	return options["battery"..options.slot]
end

local function modelKey()
	return model.path and model.path() or model.name()
end

local function newSession(key, options, demo)
	local p = {
		model = key,
		options = options,
		demo = demo,			-- time when the demo was started (s)
		used = 0,				-- consumed capacity shown (mAh)
		base = 0,				-- sensor value at zero consumption
		raw = 0,				-- last valid sensor value
		sum = 0,				-- capacity calculated from the current
		amps = 0, volts = 0,
		said = nil,				-- last announced step
		alarm = nil,			-- time of the last alarm
		flying = false,
		hasData = false,		-- no numbers before the first connection
		number = 0, duration = 0, maxCurr = 0, minVolt = 0, startUsed = 0
	}
	findSensors(p)
	return p
end

local function beep(length)
	if pack.options.sound then
		system.playTone(1500, length)
	end
end

local function clearAlarms(p)
	p.said = nil
	p.alarm = nil
end

local function readMah(p, raw)					-- consumption from a sensor
	if raw < p.raw then							-- the counter started again
		if p.flying then
			p.base = raw - p.used				-- ESC restart in the air: go on from the known consumption
		else
			p.base = 0							-- new battery
			clearAlarms(p)
		end
	end
	p.raw = raw
	p.used = math.max(raw - p.base, 0)
end

local function readSensors(p, now)
	local dt = p.lastTime and now - p.lastTime or 0
	p.lastTime = now

	local mahSource, currSource = p.mah, p.curr
	local chosen = p.options.sensor
	if chosen then
		if units.curr[chosen:unit()] then		-- current sensor chosen: calculate from it
			mahSource, currSource = nil, chosen
		else
			mahSource = chosen
		end
	end

	local mah = readSource(mahSource, units.mah)
	local amps = readSource(currSource, units.curr)
	local volts = readSource(p.volt, units.volt)

	if mah then
		p.mahSeen = true
	elseif not p.mahSeen and not chosen and amps then
		mahSource = nil							-- the mAh sensor has never worked, but there is the current
	end
	p.hasMah = mahSource ~= nil
	p.hasSensor = p.hasMah or currSource ~= nil
	p.link = mah ~= nil or amps ~= nil or volts ~= nil
	p.lost = p.hasMah and mah == nil and p.link and p.hasData
	p.amps = math.max(amps or 0, 0)
	p.volts = volts or 0

	if p.hasMah then
		if mah then
			readMah(p, mah)
			p.hasData = true
		end
	elseif amps then
		if dt > 0 and dt <= settings.holdTime then
			p.sum = p.sum + p.amps * dt / 3.6	-- A * s -> mAh
		end
		p.used = p.sum
		p.hasData = true
	end
end

local function readDemo(p, now)					-- the battery is used up in about 75 s
	local t = now - p.demo
	p.link, p.hasMah, p.hasSensor, p.hasData = true, true, true, true
	p.used = capacityOf(p.options) * math.min(t/75, 0.95)
	p.amps = 70 + 15*math.sin(t/4)
	p.volts = 25 - 3.5*math.min(t/75, 1)
	p.flying = true
	p.start = p.demo
	p.number = 1
end

local function writeLog(p)
	local t, l = p.takeOff, os.date("*t")
	local name = string.gsub(model.name(), '[/\\:*?"<>|]', "_")
	local path = settings.logDir.."/"..name.."-EDF-"..t.year.."-"..t.month.."-"..t.day..".csv"

	local file = io.open(path, "r")
	local newFile = file == nil
	if file then file:close() end

	file = io.open(path, "a")
	if file == nil and os.mkdir then			-- fresh storage without the logs folder
		os.mkdir(settings.logDir)
		file = io.open(path, "a")
	end
	if file == nil then return false end

	if newFile then
		file:write("Date,TakeOff,Land,FlightNo,Duration,FlightmAh,BatterymAh,MaxCurrent,MinVoltage\r\n")
	end
	local ok = file:write(string.format("%04d-%02d-%02d,%02d:%02d:%02d,%02d:%02d:%02d,%d,",
		t.year, t.month, t.day, t.hour, t.min, t.sec, l.hour, l.min, l.sec, p.number)
		..dec(p.duration)..","..floor(math.max(p.used - p.startUsed, 0) + 0.5)..","
		..floor(p.used + 0.5)..","..dec(p.maxCurr)..","..dec(p.minVolt).."\r\n")
	file:close()
	return ok ~= nil
end

local function reserveAt(options)				-- consumption at which the reserve begins (mAh)
	return capacityOf(options) * (100 - options.reserve) / 100
end

local function announce(p, now)
	local options = p.options
	if not p.link or not p.hasData then return end

	local step = options.say > 0 and floor(p.used / options.say) or 0
	if p.said == nil or step < p.said then
		p.said = step							-- silent after power up and with a new battery
	elseif step > p.said then
		p.said = step
		if options.sound then
			system.playNumber(step * options.say, UNIT_MILLIAMPERE_HOUR, 0)
		end
	end

	if p.used >= reserveAt(options) then		-- repeated only in flight
		if p.alarm == nil or (p.flying and now - p.alarm >= settings.repeatTime) then
			p.alarm = now
			beep(800)
			if options.sound then system.playHaptic(400) end
			if system.resetBacklightTimeout then system.resetBacklightTimeout() end
		end
	else
		p.alarm = nil
	end
end

local function startFromZero(p)
	p.base = p.raw
	p.sum = 0
	p.used = 0
	p.startUsed = 0
	clearAlarms(p)
	beep(100)
end

local function checkDemo(now)					-- the real battery is put aside and comes back unchanged
	local options = pack.options
	local on = isOn(options.demo)
	if pack.demo and not on then
		pack = pack.real
		pack.options = options
		pack.lastTime = nil
	elseif on and pack.demoWasOn == false and not pack.demo and not pack.flying then
		local real = pack
		pack = newSession(real.model, options, now)
		pack.real = real
	end
	pack.demoWasOn = on							-- starts only when flipped, not when already on after power up
end

local function tick()
	local now = os.clock()
	checkDemo(now)

	local p = pack
	local options = p.options

	if p.demo then
		readDemo(p, now)
	else
		if now - p.searched > 2 and (not p.flying or not p.hasData) then
			findSensors(p)						-- sensors may be discovered after the widget has started
		end
		readSensors(p, now)

		local reset = isOn(options.reset)
		if reset and p.resetOn == false then	-- only when flipped, not when already on after power up
			startFromZero(p)
		end
		p.resetOn = reset

		local motor = isOn(options.motor)
		if motor and not p.flying then
			p.flying = true
			p.start = now
			p.takeOff = os.date("*t")
			p.number = p.number + 1
			p.startUsed = p.used
			p.maxCurr = 0
			p.minVolt = 0
			p.logError = false
			beep(250)
		elseif p.flying and not motor then
			p.flying = false
			beep(500)
			if options.saveLog then
				p.logError = not writeLog(p)
			end
		end
	end

	if p.flying then
		p.duration = now - p.start
		p.maxCurr = math.max(p.maxCurr, p.amps)
		if p.volts > 0 and (p.minVolt == 0 or p.volts < p.minVolt) then
			p.minVolt = p.volts
		end
	end
	announce(p, now)
end

--  ================================
--	  drawing
--  ================================
local BLACK_COLOR, WHITE_COLOR = lcd.RGB(0, 0, 0), lcd.RGB(255, 255, 255)
local TITLE_COLOR = lcd.RGB(20, 48, 79)
local ACTIVE_COLOR = lcd.RGB(255, 170, 0)		-- title bar during the flight
local GRID_COLOR = lcd.RGB(130, 130, 130)
local OK_COLOR = lcd.RGB(85, 200, 100)
local WARN_COLOR = lcd.RGB(255, 235, 60)
local ALARM_COLOR = lcd.RGB(255, 110, 100)
local REST_COLOR = lcd.RGB(200, 0, 0)			-- battery bar below the reserve
local EMPTY_COLOR = lcd.RGB(235, 235, 235)

local big = system.getVersion().lcdWidth >= 640	-- 800x480 displays need larger fonts
local SMALL = big and FONT_S or FONT_XS
local TITLE = big and FONT_STD_BOLD or FONT_S_BOLD or FONT_S

local function fontList(...)					-- some radios do not have all fonts
	local list = {}
	for _, name in ipairs({ ... }) do
		if _G[name] then list[#list+1] = _G[name] end
	end
	return list
end

local MAIN_FONTS = fontList("FONT_XXL", "FONT_XL", "FONT_L_BOLD", "FONT_L", "FONT_STD_BOLD", "FONT_S")
local PANEL_FONTS = fontList("FONT_XL", "FONT_L_BOLD", "FONT_L", "FONT_STD_BOLD", "FONT_S_BOLD", "FONT_S")
local LINE_FONTS = fontList("FONT_L", "FONT_STD", "FONT_S", "FONT_XS")

local function fontHeight(font)
	lcd.font(font)
	local _, h = lcd.getTextSize("0")
	return h
end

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

--	The fonts of the radio are too small for the main value, so its digits are drawn
--	from seven segments:  1 top, 2 right top, 3 right bottom, 4 bottom, 5 left bottom,
--	6 left top, 7 middle
local digits = {
	["0"] = { 1, 2, 3, 4, 5, 6 }, ["1"] = { 2, 3 }, ["2"] = { 1, 2, 7, 5, 4 }, ["3"] = { 1, 2, 7, 3, 4 },
	["4"] = { 6, 7, 2, 3 }, ["5"] = { 1, 6, 7, 3, 4 }, ["6"] = { 1, 6, 5, 4, 3, 7 }, ["7"] = { 1, 2, 3 },
	["8"] = { 1, 2, 3, 4, 5, 6, 7 }, ["9"] = { 7, 6, 1, 2, 3, 4 }, ["-"] = { 7 }
}

local function drawDigits(text, x, y, w, h)		-- centered in the rectangle
	local count = math.max(#text, 4)			-- the size does not change up to 9999
	local dh = math.floor(math.min(h, w / (count*0.72 - 0.14)))
	local dw, gap, t = floor(dh*0.56), floor(dh*0.16), math.max(2, floor(dh*0.13))
	local half = floor((dh - t)/2)				-- top of the middle segment
	local segments = {
		{ 0, 0, dw, t }, { dw - t, 0, t, half + t }, { dw - t, half, t, dh - half }, { 0, dh - t, dw, t },
		{ 0, half, t, dh - half }, { 0, 0, t, half + t }, { 0, half, dw, t }
	}
	local _, ones = string.gsub(text, "1", "")	-- the digit 1 is as narrow as its segments
	x = x + floor((w - #text*(dw + gap) + gap + ones*(dw - t))/2)
	y = y + floor((h - dh)/2)
	for i = 1, #text do
		local digit = string.sub(text, i, i)
		if digit == "1" then x = x - (dw - t) end
		for _, n in ipairs(digits[digit] or {}) do
			local s = segments[n]
			lcd.drawFilledRectangle(x + s[1], y + s[2], s[3], s[4])
		end
		x = x + dw + gap
	end
end

local function drawPanel(rows, x, y, w, h, text)	-- label on the left, value below it on the right
	local labelH = fontHeight(SMALL)
	local rowH = floor(h / #rows)
	local longest = ""
	for _, row in ipairs(rows) do
		if #row[2] > #longest then longest = row[2] end
	end
	for i, row in ipairs(rows) do
		local ry = y + (i-1) * rowH
		if i > 1 then
			lcd.color(GRID_COLOR)
			lcd.drawLine(x, ry, x + w - 1, ry)
		end
		lcd.color(text)
		lcd.font(SMALL)
		local two = rowH >= 2*labelH			-- two lines, or label and value side by side
		lcd.drawText(x + 5, two and ry + 1 or ry + floor((rowH - labelH)/2), row[1])
		local top = two and labelH or 0
		local valueH = fitFont(longest, two and w - 12 or w*0.5, rowH - top, PANEL_FONTS)
		lcd.drawText(x + w - 6, ry + top + floor((rowH - top - valueH)/2), row[2], RIGHT)
	end
end

--  ================================
--	  choice of the battery
--  ================================
local function pickerButtons(w, h, top)
	local gap = big and 8 or 5
	top = top + gap
	local bw = floor((w - 4*gap) / 3)
	local bh = floor((h - top - 4*gap) * 0.2)	-- height of the small buttons
	local middle = h - top - 3*bh - 4*gap
	local buttons = {}
	for i = 1, 3 do
		local x = gap + (i-1) * (bw + gap)
		buttons[#buttons+1] = { x = x, y = top, w = bw, h = bh, slot = i, change = BATTERY_STEP }
		buttons[#buttons+1] = { x = x, y = top + bh + gap, w = bw, h = middle, slot = i }
		buttons[#buttons+1] = { x = x, y = top + bh + middle + 2*gap, w = bw, h = bh, slot = i, change = -BATTERY_STEP }
	end
	buttons[#buttons+1] = { x = gap, y = h - gap - bh, w = w - 2*gap, h = bh }		-- close without a change
	return buttons
end

local function press(widget, x, y)
	if not widget.buttons then					-- a tap on the widget opens the choice
		widget.picking = true
		widget.opened = os.clock()
		return
	end
	if os.clock() - widget.opened < 0.4 then return end	-- second tap of a double tap
	for _, b in ipairs(widget.buttons) do
		if x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h then
			if b.change then
				local key = "battery"..b.slot
				setOption(widget, key, math.max(BATTERY_MIN, math.min(widget[key] + b.change, BATTERY_MAX)))
				model.dirty()					-- save the model with the new options
			else
				if b.slot then
					setOption(widget, "slot", b.slot)
					model.dirty()
					startFromZero(pack)
					pack.changed = os.clock()
				end
				widget.picking = false
			end
			widget.painted = 0
			return
		end
	end
end

local function event(widget, category, value, x, y)
	if category ~= EVT_TOUCH or not widget.full then return false end
	if value == TOUCH_START then
		widget.touchX, widget.touchY = x, y
		return false							-- the radio needs it for a swipe to the next screen
	elseif value == TOUCH_END and widget.touchX then
		local sx, sy = widget.touchX, widget.touchY
		widget.touchX = nil
		if math.abs(x - sx) <= 20 and math.abs(y - sy) <= 20 then
			if not pack.flying then press(widget, sx, sy) end
			return true							-- no menu of the radio
		end
	elseif value == TOUCH_LONG then
		widget.touchX = nil
	end
	return false
end

local function drawPicker(widget, w, h)
	local barH = fontHeight(TITLE) + 6
	lcd.color(TITLE_COLOR)
	lcd.drawFilledRectangle(0, 0, w, barH)
	lcd.color(WHITE_COLOR)
	lcd.drawText(6, 3, tr("Tap the new battery"))
	widget.buttons = pickerButtons(w, h, barH)
	for _, b in ipairs(widget.buttons) do
		local text, fonts = tr("No change, used").." "..floor(pack.used + 0.5).." mAh", LINE_FONTS
		lcd.color(EMPTY_COLOR)
		if b.change then
			text = (b.change > 0 and "+" or "-")..BATTERY_STEP
		elseif b.slot then
			text, fonts = tostring(widget["battery"..b.slot]), MAIN_FONTS
			if b.slot == widget.slot then lcd.color(OK_COLOR) end
		end
		lcd.drawFilledRectangle(b.x, b.y, b.w, b.h)
		lcd.color(BLACK_COLOR)
		local textH = fitFont(text, b.w - 10, b.h - 4, fonts)
		lcd.drawText(b.x + floor(b.w/2), b.y + floor((b.h - textH)/2), text, CENTERED)
	end
end

local function paint(widget)
	local p = pack
	local options = p.options
	local w, h = lcd.getWindowSize()
	widget.full = w >= 300 and h >= 9*fontHeight(SMALL)
	if widget.picking and widget.full and not p.flying then
		drawPicker(widget, w, h)
		return
	end
	widget.picking, widget.buttons = false, nil

	local limit = reserveAt(options)
	local capacity = capacityOf(options)
	local left = math.max(capacity - p.used, 0)
	local percent = floor(left * 100 / capacity + 0.5)
	local used = p.hasData and tostring(floor(p.used + 0.5)) or "---"
	local alarm = p.hasData and p.used >= limit
	local smallH = fontHeight(SMALL)

	local text = lcd.themeColor(THEME_DEFAULT_COLOR)
	if alarm or (p.hasData and percent <= 2*options.reserve) then
		lcd.color(alarm and ALARM_COLOR or WARN_COLOR)
		lcd.drawFilledRectangle(0, 0, w, h)
		text = BLACK_COLOR
	end

	local state = (p.demo and "DEMO " or "")..tr(not p.link and "NO LINK" or p.flying and "FLIGHT" or "STOP")

	if h < 6.5*smallH or w < 150 then				-- tiny: consumption and percent left
		lcd.color(text)
		lcd.font(SMALL)
		lcd.drawText(5, 2, "mAh  "..(p.link and p.hasData and percent.." %" or state))
		fitFont(used, w - 10, h - smallH - 2, MAIN_FONTS)
		lcd.drawText(5, smallH + 2, used)
		return
	end

	-- title bar
	local full = widget.full
	local barH = fontHeight(TITLE) + 6
	lcd.color(p.flying and ACTIVE_COLOR or TITLE_COLOR)
	lcd.drawFilledRectangle(0, 0, w, barH)
	lcd.color(p.flying and BLACK_COLOR or WHITE_COLOR)
	lcd.drawText(6, 3, full and model.name() or state)
	lcd.drawText(w - 6, 3, full and state.."   #"..p.number or minutes(p.duration), RIGHT)

	local mainW = w
	if full then
		local panelW = math.max(110, floor(w * 0.27))
		mainW = w - panelW
		lcd.color(GRID_COLOR)
		lcd.drawLine(mainW, barH, mainW, h - 1)
		drawPanel({
			{ tr("Flight"), minutes(p.duration) },
			{ tr("Current"), dec(p.amps).."A" },
			{ tr("Voltage"), dec(p.volts).."V" },
			{ tr("Max current"), dec(p.maxCurr).."A" },
			{ tr("Min voltage"), dec(p.minVolt).."V" }
		}, mainW + 1, barH, panelW - 1, h - barH, text)
	end

	-- heights: label, main value, battery bar, rest of the battery, time to the reserve
	local labelH = fontHeight(TITLE)
	local room = h - barH - labelH - 8
	local bh = math.max(10, floor(room * 0.13))
	local restText = tr("Left").." "..percent.." %   "..floor(left + 0.5).." mAh"
	local restH = room >= 5*smallH and fitFont(restText, mainW - 20, floor(room * 0.2), LINE_FONTS) or 0
	local timeH = room >= 8*smallH and smallH + 2 or 0
	local mainH = room - bh - restH - timeH - 8

	-- main value
	local label = tr(not p.hasSensor and "No mAh or current sensor" or p.hasMah and "Used mAh" or "Used mAh (from current)")
	local notice = p.logError and "LOG NOT SAVED" or p.lost and "mAh SENSOR LOST" or alarm and "RESERVE - LAND"
	local changed = p.changed and os.clock() - p.changed < 3 and tr("New battery").." "..capacity.." mAh"
	lcd.color(text)
	lcd.font((notice or changed) and TITLE or SMALL)
	lcd.drawText(10, barH + 4, notice and tr(notice) or changed or label)
	if full then								-- battery in use
		lcd.font(SMALL)
		lcd.drawText(mainW - 10, barH + 4, tr("Bat.").." "..capacity, RIGHT)
	end
	local y = barH + labelH + 8
	drawDigits(used, 10, y + 2, mainW - 20, mainH - 8)
	y = y + mainH

	-- battery bar: green rest, a mark at the reserve
	local bw = mainW - 20
	lcd.color(BLACK_COLOR)
	lcd.drawFilledRectangle(10, y, bw, bh)
	lcd.color(EMPTY_COLOR)
	lcd.drawFilledRectangle(12, y + 2, bw - 4, bh - 4)
	local fill = p.hasData and floor((bw - 4) * left / capacity) or 0
	if fill > 0 then
		lcd.color(alarm and REST_COLOR or OK_COLOR)
		lcd.drawFilledRectangle(12, y + 2, fill, bh - 4)
	end
	lcd.color(BLACK_COLOR)
	lcd.drawFilledRectangle(12 + floor((bw - 4) * options.reserve / 100), y, 2, bh)
	y = y + bh + 4

	if not p.hasData then return end
	lcd.color(text)
	if restH > 0 then
		fitFont(restText, mainW - 20, restH, LINE_FONTS)
		lcd.drawText(10, y, restText)
	end
	local flown = p.used - p.startUsed
	if timeH > 0 and p.flying and p.duration > 15 and flown > 0 and not alarm then
		lcd.font(SMALL)
		lcd.drawText(10, y + restH, tr("Time to reserve about").." "..minutes((limit - p.used) * p.duration / flown))
	end
end

--  ================================
--	  widget interface
--  ================================
local function create()
	local widget = {
		battery1 = 3200, battery2 = 4000, battery3 = 5000,
		slot = 2,								-- battery in use
		reserve = 20,
		say = 500,								-- 0: no announcements
		sensor = nil,							-- nil: found automatically
		reset = nil,
		motor = system.getSource({ category = CATEGORY_SWITCH_POSITION, member = 8 }),	-- SC down
		saveLog = true,
		sound = true,
		demo = nil,
		painted = 0
	}
	local key = modelKey()
	if pack == nil or pack.model ~= key then
		pack = newSession(key, widget)
		instances = setmetatable({}, { __mode = "k" })
	else
		for _, name in ipairs(optionNames) do	-- one more widget: start with the current options
			widget[name] = pack.options[name]
		end
	end
	instances[widget] = true
	pack.options = widget
	return widget
end

local function wakeup(widget)
	tick()
	local now = os.clock()
	if now - widget.painted >= 0.2 and lcd.isVisible() then
		widget.painted = now
		lcd.invalidate()
	end
end

local function configure(widget)
	local function get(key) return function() return widget[key] end end
	local function set(key)
		return function(value) setOption(widget, key, value) end
	end
	local function number(label, key, low, high, step, suffix, index)
		local field = form.addNumberField(form.addLine(tr(label)..(index or "")), nil, low, high, get(key), set(key))
		field:step(step)
		field:suffix(suffix)
	end
	local function switch(label, key)
		form.addSwitchField(form.addLine(tr(label)), nil, get(key), set(key))
	end

	for i = 1, 3 do
		number("Battery", "battery"..i, BATTERY_MIN, BATTERY_MAX, 50, " mAh", " "..i)
	end
	form.addChoiceField(form.addLine(tr("Battery in use")), nil, { { "1", 1 }, { "2", 2 }, { "3", 3 } }, get("slot"), set("slot"))
	number("Reserve", "reserve", 5, 50, 1, " %")
	number("Announce every", "say", 0, 5000, 100, " mAh")
	form.addSensorField(form.addLine(tr("mAh or current sensor")), nil, get("sensor"), set("sensor"))
	switch("Reset switch", "reset")
	switch("Motor switch", "motor")
	form.addBooleanField(form.addLine(tr("Save CSV log")), nil, get("saveLog"), set("saveLog"))
	form.addBooleanField(form.addLine(tr("Sounds")), nil, get("sound"), set("sound"))
	switch("Demo switch", "demo")
end

--	Read in the order of optionNames, add new options at the end
local function read(widget)
	widget.battery1 = storage.read("battery1") or 3200
	widget.battery2 = storage.read("battery2") or 4000
	widget.battery3 = storage.read("battery3") or 5000
	widget.slot = storage.read("slot") or 2
	widget.reserve = storage.read("reserve") or 20
	widget.say = storage.read("say") or 500
	widget.sensor = storage.read("sensor")
	widget.reset = storage.read("reset")
	widget.motor = storage.read("motor")
	widget.saveLog = storage.read("saveLog") ~= false
	widget.sound = storage.read("sound") ~= false
	widget.demo = storage.read("demo")
end

local function write(widget)
	for _, name in ipairs(optionNames) do
		storage.write(name, widget[name])
	end
end

return {
	key = "edfmah",
	name = "EDF",
	create = create,
	wakeup = wakeup,
	event = event,
	paint = paint,
	configure = configure,
	read = read,
	write = write,
	title = false
}
