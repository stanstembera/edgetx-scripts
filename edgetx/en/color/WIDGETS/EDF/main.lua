--[[

  ============================
  ===  E D F   P O W E R   ===
  ============================

  Color display widget for EdgeTX for EDF jets: the main value is the consumed
  battery capacity in mAh, with an alarm at the reserve.
  Stanley J. Stembera

  The consumption comes from a mAh sensor (found automatically or chosen in the
  settings). Without one it is calculated from the current sensor.

  Needs /WIDGETS/FLTLIB/lib.lua. Settings: long press the widget.

--]]

--  ================================
--	  variables for user to adjust
--  ================================
local settings = {
	repeatTime = 10,	-- alarm repeats during the flight (s)
	holdTime = 5,		-- a missing current reading is bridged for this time (s)
	mahNames = { "Capa", "EscC", "RB1C", "mAh", "Cnsp" },	-- consumption sensors, first found is used
	currNames = { "Curr", "EscA", "RB1A" },							-- current sensors
	voltNames = { "VFAS", "EscV", "RB1V", "Cels", "RxBt" }			-- battery voltage sensors
}

local LIB_PATH = "/WIDGETS/FLTLIB/lib.lua"
local libChunk = loadScript(LIB_PATH)
local lib = libChunk and libChunk()

local UP, DOWN = 1, 2				-- values of the Position option

local switchInfo = getFieldInfo("sc")

local options = {
	{ "Capacity",	VALUE, 4000, 100, 30000 },
	{ "Reserve",	VALUE, 20, 5, 50 },
	{ "Say",		VALUE, 500, 0, 5000 },		-- 0: no announcements
	{ "Sensor",		SOURCE, 0 },				-- none: found by name
	{ "Reset",		SOURCE, 0 },
	{ "Switch",		SOURCE, switchInfo and switchInfo.id or 0 },
	{ "Position",	CHOICE, UP, { "UP", "DOWN" } },
	{ "SaveLog",	BOOL, 1 },
	{ "Sound",		BOOL, 1 },
	{ "Demo",		SOURCE, 0 }					-- the radio stores options by position, add new ones at the end
}

local labels = {
	Capacity	= "Battery capacity (mAh)",
	Reserve		= "Reserve (%)",
	Say			= "Announce every (mAh)",
	Sensor		= "mAh sensor",
	Reset		= "Reset switch",
	Switch		= "Motor switch",
	Position	= "Motor on position",
	SaveLog		= "Save CSV log",
	Sound		= "Sounds",
	Demo		= "Demo switch"
}

local OK_COLOR = lcd.RGB(120, 215, 130)
local WARN_COLOR = lcd.RGB(255, 180, 40)
local ALARM_COLOR = lcd.RGB(255, 110, 100)
local REST_COLOR = lcd.RGB(200, 0, 0)			-- battery bar below the reserve

local floor = math.floor

--	One state for the whole radio, shared by every instance of the widget.
local pack = nil

local function firstId(names)
	for _, name in ipairs(names) do
		local id = lib.fieldId(name)
		if id ~= 0 then return id end
	end
	return 0
end

--	Three batteries of the model, one of them is in use. They are chosen by touch in full
--	screen and kept in a small file, a widget can not change its own settings.
local batteries = nil
local BATTERY_STEP, BATTERY_MIN, BATTERY_MAX = 100, 100, 30000

local function batteryFile(key)
	return "/WIDGETS/EDF/"..string.gsub(key, "[^%w%-_]", "_")..".txt"
end

local function loadBatteries(key, capacity)
	batteries = nil
	local file = io.open(batteryFile(key), "r")
	if file then
		local a, b, c, slot = string.match(io.read(file, 40) or "", "^(%d+),(%d+),(%d+),([123])")
		io.close(file)
		if slot then
			batteries = { floor(tonumber(a)), floor(tonumber(b)), floor(tonumber(c)), slot = floor(tonumber(slot)) }
			for i = 1, 3 do
				batteries[i] = math.max(BATTERY_MIN, math.min(batteries[i], BATTERY_MAX))
			end
		end
	end
	if batteries == nil then					-- first use: capacity from the settings, a smaller and a larger one
		local small = math.max(floor(capacity * 0.8 / 100) * 100, BATTERY_MIN)
		local large = math.min(math.ceil(capacity * 1.25 / 100) * 100, BATTERY_MAX)
		batteries = { small, capacity, large, slot = 2 }
	end
	batteries.key = key
end

local function saveBatteries()
	local file = io.open(batteryFile(batteries.key), "w")
	if file == nil then return end				-- the choice is then kept until the radio is turned off
	io.write(file, table.concat(batteries, ",")..","..batteries.slot.."\n")
	io.close(file)
end

local function capacity()
	return batteries[batteries.slot]
end

local function findSensors()
	pack.mahId = firstId(settings.mahNames)
	pack.currId = firstId(settings.currNames)
	pack.voltId = firstId(settings.voltNames)
	pack.searched = getTime()
end

local function newSession(key, opts, demo)
	pack = {
		model = key,
		options = opts,
		demo = demo,			-- time when the demo was started (s)
		used = 0,				-- consumed capacity shown (mAh)
		base = 0,				-- sensor value at zero consumption
		raw = 0,				-- last valid sensor value
		sum = 0,				-- capacity calculated from the current
		curr = 0, volt = 0,
		said = nil,				-- last announced step
		alarm = nil,			-- time of the last alarm
		flying = false,
		number = 0, duration = 0, maxCurr = 0, minVolt = 0, startUsed = 0
	}
	findSensors()
end

local function beep(length)
	lib.beep(pack.options.Sound == 1, length)
end

local function clearAlarms(p)
	p.said = nil
	p.alarm = nil
end

local function readVolt(id)						-- a cell sensor returns a table
	if id == 0 then return 0 end
	local v = getValue(id)
	if type(v) == "table" then
		local sum = 0
		for i = 1, #v do sum = sum + v[i] end
		return sum
	end
	return type(v) == "number" and v or 0
end

local function readMah(p, id, now)				-- consumption from a sensor
	local raw = lib.number(id)
	p.lost = false
	if raw <= 0 and p.raw > 0 then				-- the radio returns 0 for a lost sensor: keep the last value
		p.zeroSince = p.zeroSince or now
		p.lost = p.flying
		if p.flying or now - p.zeroSince < settings.holdTime then return end
	end
	p.zeroSince = nil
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

local function addCurrent(p, dt)				-- consumption calculated from the current
	if dt > 0 and dt <= settings.holdTime then
		p.sum = p.sum + p.curr * dt / 3.6		-- A * s -> mAh
	end
	p.used = p.sum
end

local function readSensors(p, now)
	local opt = p.options
	p.link = getRSSI() > 0
	local dt = p.lastTime and now - p.lastTime or 0
	p.lastTime = now

	local id = opt.Sensor or 0
	if id == 0 then id = p.mahId end
	p.hasMah = id ~= 0
	p.hasSensor = p.hasMah or p.currId ~= 0

	if p.link then
		p.linkTime = now
		if p.hasMah then
			readMah(p, id, now)
		end
		p.curr = math.max(lib.number(p.currId), 0)
		p.volt = readVolt(p.voltId)
	end
	if not p.hasMah and p.linkTime and now - p.linkTime <= settings.holdTime then
		addCurrent(p, dt)						-- a short loss of link is bridged by the last current
	end
	p.hasData = p.hasSensor and p.linkTime ~= nil	-- no numbers before the first connection
end

local function readDemo(p, now)					-- the battery is used up in about 75 s
	local t = now - p.demo
	p.link, p.hasMah, p.hasSensor, p.hasData = true, true, true, true
	p.used = capacity() * math.min(t/75, 0.95)
	p.curr = 70 + 15*math.sin(t/4)
	p.volt = 25 - 3.5*math.min(t/75, 1)
end

local function writeLog(p)
	local dec = lib.decimalZero
	local t, l = p.takeOff, getDateTime()
	local fileName = "/LOGS/"..model.getInfo().name.."-EDF-"..t.year.."-"..t.mon.."-"..t.day..".csv"
	local file = io.open(fileName, "r")
	local newFile = file == nil
	if file then io.close(file) end

	file = io.open(fileName, "a")
	if file == nil and mkdir then				-- fresh storage without the LOGS folder
		mkdir("/LOGS")
		file = io.open(fileName, "a")
	end
	if file == nil then return false end
	if newFile then
		io.write(file, "Date,TakeOff,Land,FlightNo,Duration,FlightmAh,BatterymAh,MaxCurrent,MinVoltage\r\n")
	end
	io.write(file, string.format("%04d-%02d-%02d,%02d:%02d:%02d,%02d:%02d:%02d,",
		t.year, t.mon, t.day, t.hour, t.min, t.sec, l.hour, l.min, l.sec)
		..p.number..","..dec(p.duration)..","..floor(math.max(p.used - p.startUsed, 0) + 0.5)..","
		..floor(p.used + 0.5)..","..dec(p.maxCurr)..","..dec(p.minVolt).."\r\n")
	io.close(file)
	return true
end

local function reserveAt(opt)					-- consumption at which the reserve begins (mAh)
	return capacity() * (100 - opt.Reserve) / 100
end

local function announce(p, now)
	local opt = p.options
	if not p.link or not p.hasData then return end

	local step = opt.Say > 0 and floor(p.used / opt.Say) or 0
	if p.said == nil or step < p.said then
		p.said = step							-- silent after power up and with a new battery
	elseif step > p.said then
		p.said = step
		if opt.Sound == 1 then
			playNumber(step * opt.Say, UNIT_MAH, 0)
		end
	end

	if p.used >= reserveAt(opt) then			-- repeated only in flight
		if p.alarm == nil or p.flying and now - p.alarm >= settings.repeatTime then
			p.alarm = now
			beep(800)
			if opt.Sound == 1 and playHaptic then playHaptic(400, 0) end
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

local function tick()
	local demoOn, demoStarted = lib.demoSwitch(pack.options.Demo)
	if pack.demo and not demoOn then
		local opts = pack.options
		pack = pack.real
		pack.options = opts
		pack.lastTime = nil
	elseif demoStarted and not pack.demo and not pack.flying then	-- never interrupts a real flight
		local real = pack
		newSession(real.model, real.options, getTime()/100)
		pack.real = real
	end

	local p = pack
	local opt = p.options
	local now = getTime()/100

	if p.demo then
		readDemo(p, now)
		p.flying = true
		p.start = p.demo
		p.number = 1
	else
		if not p.flying and getTime() - p.searched > 200 then
			findSensors()						-- sensors may be discovered after the widget has started
		end
		readSensors(p, now)

		local reset = lib.number(opt.Reset) > 0
		if reset and p.resetOn == false then	-- only when flipped, not when already on after power up
			startFromZero(p)
		end
		p.resetOn = reset

		local switch = lib.number(opt.Switch)
		if opt.Position == UP then switch = -switch end		-- EdgeTX: switch up is negative
		if switch > 0 and not p.flying then
			p.flying = true
			p.start = now
			p.takeOff = getDateTime()
			p.number = p.number + 1
			p.startUsed = p.used
			p.maxCurr = 0
			p.minVolt = 0
			p.logError = false
			beep(250)
		elseif switch <= 0 and p.flying then
			p.flying = false
			beep(500)
			if opt.SaveLog == 1 then
				p.logError = not writeLog(p)
			end
			lib.addResult(p.duration)
		end
	end

	if p.flying then
		p.duration = now - p.start
		p.maxCurr = math.max(p.maxCurr, p.curr)
		if p.volt > 0 and (p.minVolt == 0 or p.volt < p.minVolt) then
			p.minVolt = p.volt
		end
	end
	announce(p, now)
end

--  ================================
--	  drawing
--  ================================
local function minutes(seconds)
	seconds = floor(seconds)
	return string.format("%d:%02d", floor(seconds/60), seconds % 60)
end

local function draw(w, h)
	local p = pack
	local opt = p.options
	local dec = lib.decimalZero
	local limit = reserveAt(opt)
	local full = capacity()
	local left = math.max(full - p.used, 0)
	local percent = floor(left * 100 / full + 0.5)
	local used = p.hasData and tostring(floor(p.used + 0.5)) or "---"

	local alarm = p.hasData and p.used >= limit
	local color = COLOR_THEME_SECONDARY3
	if alarm then
		color = ALARM_COLOR
	elseif p.hasData and percent <= 2*opt.Reserve then
		color = WARN_COLOR
	end
	lcd.drawFilledRectangle(0, 0, w, h, color)

	local state = (p.demo and "DEMO " or "")..(p.link and (p.flying and "FLIGHT" or "STOP") or "NO LINK")

	if h < 90 or w < 150 then					-- tiny: consumption and percent left
		lcd.drawText(4, 2, "mAh  "..(p.link and percent.." %" or state), SMLSIZE + COLOR_THEME_PRIMARY1)
		lcd.drawText(4, 14, used, (h >= 50 and DBLSIZE or 0) + COLOR_THEME_PRIMARY1)
		return
	end

	local barH = 24
	lcd.drawFilledRectangle(0, 0, w, barH, COLOR_THEME_SECONDARY1)

	local wide = w >= 300 and h >= 150
	local mainW = w
	if wide then
		local panelW = lib.panelWidth(w)
		mainW = w - panelW
		lcd.drawText(6, 3, model.getInfo().name, COLOR_THEME_PRIMARY2)
		lcd.drawText(w - 6, 3, "#"..p.number, BOLD + RIGHT + COLOR_THEME_PRIMARY2)
		lcd.drawText(mainW - 6, 3, state, BOLD + RIGHT + COLOR_THEME_PRIMARY2)
		lcd.drawFilledRectangle(mainW, barH, panelW, h - barH, COLOR_THEME_SECONDARY3)
		local rows = {
			{ "Flight", minutes(p.duration) },
			{ "Current", dec(p.curr).."A" },
			{ "Voltage", dec(p.volt).."V" }
		}
		if h >= 200 then
			rows[4] = { "Max current", dec(p.maxCurr).."A" }
			rows[5] = { "Min voltage", dec(p.minVolt).."V" }
		end
		lib.drawPanel(rows, mainW + 1, barH, panelW - 1, h - barH)
	else
		lcd.drawText(6, 3, state, BOLD + COLOR_THEME_PRIMARY2)
		lcd.drawText(w - 6, 3, minutes(p.duration), BOLD + RIGHT + COLOR_THEME_PRIMARY2)
	end

	-- main value
	local label = p.hasSensor and (p.hasMah and "USED mAh" or "USED mAh (from current)") or "No mAh or current sensor"
	local notice = p.logError and "LOG NOT SAVED" or p.lost and "mAh SENSOR LOST" or alarm and "RESERVE - LAND"
		or p.changed and getTime() - p.changed < 300 and "New battery "..full.." mAh"
	lcd.drawText(10, barH + 5, notice or label, (notice and BOLD or 0) + COLOR_THEME_PRIMARY1)
	if mainW >= 300 or mainW >= 200 and p.hasMah and not notice then	-- battery in use
		lcd.drawText(mainW - 10, barH + 5, "Bat. "..full, RIGHT + COLOR_THEME_PRIMARY1)
	end
	local big = h >= 170
	lcd.drawText(floor(mainW/2), barH + (big and 22 or 20), used, (big and XXLSIZE or DBLSIZE) + CENTER + COLOR_THEME_PRIMARY1)

	-- battery bar: green rest, a mark at the reserve
	local by = barH + (big and 112 or 60)
	local bh = big and 34 or 14
	if by + bh + 4 > h then return end
	local bw = mainW - 20
	lcd.drawFilledRectangle(10, by, bw, bh, COLOR_THEME_PRIMARY1)
	lcd.drawFilledRectangle(12, by + 2, bw - 4, bh - 4, COLOR_THEME_PRIMARY2)
	local fill = p.hasData and floor((bw - 4) * left / full) or 0
	if fill > 0 then
		lcd.drawFilledRectangle(12, by + 2, fill, bh - 4, alarm and REST_COLOR or OK_COLOR)
	end
	lcd.drawFilledRectangle(12 + floor((bw - 4) * opt.Reserve / 100), by, 2, bh, COLOR_THEME_PRIMARY1)

	-- rest of the battery, estimated time to the reserve
	local y = by + bh + 4
	if p.hasData and y + 22 <= h then
		lcd.drawText(10, y, "Left "..percent.." %   "..floor(left + 0.5).." mAh", (y + 34 <= h and big and mainW >= 300 and MIDSIZE or 0) + COLOR_THEME_PRIMARY1)
		local flown = p.used - p.startUsed
		if y + 62 <= h and p.flying and p.duration > 15 and flown > 0 and not alarm then
			lcd.drawText(10, y + 36, "Time to reserve about "..minutes((limit - p.used) * p.duration / flown), COLOR_THEME_PRIMARY1)
		end
	end
end

--  ================================
--	  choice of the battery
--  ================================
--	Shown in full screen on the ground, the radio sends touch only there.
local function pickerButtons(w, h)
	local gap, top = 8, 24 + 6
	local bw = floor((w - 4*gap) / 3)
	local bh = floor((h - top - 4*gap) * 0.18)	-- height of the small buttons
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
	if not widget.picking then
		widget.picking = true					-- a tap on the main screen opens the choice again
		widget.opened = getTime()
		return
	end
	if getTime() - widget.opened < 40 then return end	-- second tap of a double tap
	for _, b in ipairs(pickerButtons(LCD_W, LCD_H)) do
		if x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h then
			if b.change then
				local value = batteries[b.slot] + b.change
				batteries[b.slot] = math.max(BATTERY_MIN, math.min(value, BATTERY_MAX))
				saveBatteries()
			else
				if b.slot then
					batteries.slot = b.slot
					saveBatteries()
					startFromZero(pack)
					pack.changed = getTime()
				end
				widget.picking = false
			end
			return
		end
	end
end

local function readTouch(widget, event, touch)	-- press and release on one place
	if event == EVT_TOUCH_FIRST then
		widget.touch = touch and { x = touch.x, y = touch.y }
	elseif event == EVT_TOUCH_SLIDE then
		local start = widget.touch
		if start and touch and (math.abs(touch.x - start.x) > 20 or math.abs(touch.y - start.y) > 20) then
			widget.touch = nil
		end
	elseif event == EVT_TOUCH_TAP or event == EVT_TOUCH_BREAK then
		local start = widget.touch
		widget.touch = nil
		if start and not pack.flying then press(widget, start.x, start.y) end
	end
end

local function drawPicker(w, h)
	lcd.drawFilledRectangle(0, 0, w, h, COLOR_THEME_SECONDARY3)
	lcd.drawFilledRectangle(0, 0, w, 24, COLOR_THEME_SECONDARY1)
	lcd.drawText(6, 3, "Tap the new battery", BOLD + COLOR_THEME_PRIMARY2)
	for _, b in ipairs(pickerButtons(w, h)) do
		local cx, cy = b.x + floor(b.w/2), b.y + floor(b.h/2)
		local used = b.slot == batteries.slot
		local main = b.slot and not b.change
		lcd.drawFilledRectangle(b.x, b.y, b.w, b.h, COLOR_THEME_SECONDARY1)
		lcd.drawFilledRectangle(b.x + 2, b.y + 2, b.w - 4, b.h - 4, main and used and OK_COLOR or COLOR_THEME_PRIMARY2)
		if main then
			lcd.drawText(cx, cy - 32, tostring(batteries[b.slot]), DBLSIZE + CENTER + COLOR_THEME_PRIMARY1)
			lcd.drawText(cx, cy + 12, "mAh", CENTER + COLOR_THEME_PRIMARY1)
		elseif b.change then
			lcd.drawText(cx, cy - 11, (b.change > 0 and "+" or "-")..BATTERY_STEP, BOLD + CENTER + COLOR_THEME_PRIMARY1)
		else
			lcd.drawText(cx, cy - 11, "No change, used "..floor(pack.used + 0.5).." mAh", CENTER + COLOR_THEME_PRIMARY1)
		end
	end
end

--  ================================
--	  widget interface
--  ================================
local function update(widget, opts)
	if batteries and widget.capacity and widget.capacity ~= opts.Capacity then	-- changed in the settings
		batteries[batteries.slot] = opts.Capacity
		saveBatteries()
	end
	widget.capacity = opts.Capacity
	widget.options = opts
	if pack then pack.options = opts end
end

local function create(zone, opts)
	local widget = { zone = zone }
	if lib then
		local key = lib.modelKey()
		if pack == nil or pack.model ~= key then
			logBook = {}						-- shared with the RESULT widget
			loadBatteries(key, opts.Capacity)
			newSession(key, opts)
		end
	end
	update(widget, opts)
	return widget
end

local function background(widget)
	if lib then tick() end
end

local function refresh(widget, event, touchState)
	if not lib then
		lcd.drawText(4, 4, "Missing "..LIB_PATH, SMLSIZE + COLOR_THEME_WARNING)
		return
	end
	local fullScreen = event ~= nil				-- event is nil outside full screen
	if fullScreen and not widget.fullScreen then
		widget.picking = not pack.flying
		widget.opened = getTime()
		widget.touch = nil
	end
	widget.fullScreen = fullScreen
	if fullScreen then readTouch(widget, event, touchState) end
	tick()
	if pack.flying or not fullScreen then widget.picking = false end

	if widget.picking then
		drawPicker(LCD_W, LCD_H)
	elseif fullScreen then
		draw(LCD_W, LCD_H)
	else
		draw(widget.zone.w, widget.zone.h)
	end
end

return {
	name = "EDF",
	options = options,
	create = create,
	update = update,
	background = background,
	refresh = refresh,
	translate = function(name) return labels[name] end
}
