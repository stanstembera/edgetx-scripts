--[[

  ============================
  ===  M T R    T R A C E  ===
  ============================

  Widget pro barevná rádia s EdgeTX: graf výšky motorového modelu.
  Česká verze. Vychází z MOTOR.LUA (J.W.G. / filago, A.A. Costerus, Stanley J. Stembera).

  Potřebuje /WIDGETS/FLTLIB/lib.lua. Přepínač a poloha se volí v nastavení
  widgetu (podržet prst na widgetu).

--]]

--  ================================
--	  uživatelské nastavení
--  ================================
local settings = {
	yMaxInit = 40,		-- počáteční rozsah výšky v grafu (m)
	xMaxInit = 30,		-- počáteční rozsah času v grafu (s)
	lowRxBt = 5,		-- varování na nízké napětí přijímače (V)
	minSats = 6			-- při menším počtu družic rychlost z GPS bliká
}

local LIB_PATH = "/WIDGETS/FLTLIB/lib.lua"
local libChunk = loadScript(LIB_PATH)
local lib = libChunk and libChunk()

local UP, DOWN = 1, 2				-- values of the Position option

local switchInfo = getFieldInfo("sc")

local options = {
	{ "Switch",		SOURCE, switchInfo and switchInfo.id or 0 },
	{ "Position",	CHOICE, UP, { "NAHORU", "DOLŮ" } },
	{ "SaveLog",	BOOL, 1 },
	{ "Sound",		BOOL, 1 },
	{ "Demo",		SOURCE, 0 }			-- keep last, the radio stores options by position
}

local labels = {
	Switch		= "Motorový přepínač",
	Position	= "Poloha motor zapnut",
	SaveLog		= "Ukládat lety",
	Sound		= "Zvuky",
	Demo		= "Demo přepínač"
}

--	One flight state for the whole radio: every instance of the widget shows the
--	same flight, so placing it on two screens does not log the flight twice.
local flight = nil

local function resetFlight()
	flight.graph = lib.newGraph(settings.xMaxInit, settings.yMaxInit)
	flight.maxAlt = 0
	flight.duration = 0
	flight.maxSpeed = 0
	if not flight.demo then lib.resetBaro() end
end

local function findSensors()
	flight.altId = lib.fieldId("Alt")
	flight.vspdId = lib.fieldId("VSpd")
	flight.rxBtId = lib.fieldId("RxBt")
	flight.celsId = lib.fieldId("Cels")
	flight.gspdId = lib.fieldId("GSpd")
	flight.satsId = lib.fieldId("Sats")
	flight.searched = getTime()
end

local function newSession(key, demo)
	flight = {
		model = key,
		demo = demo,			-- simulated flight
		flying = false,
		number = 0,				-- flight counter
		start = 0,				-- time at start of flight (s)
		lap = 0,				-- not used by motor models, 0 in the CSV
		alt = 0, vSpd = 0, rxBt = 0, cels = 0, speed = 0, sats = 0,
		resetDone = false		-- prevents repeated reset
	}
	logBook = {}				-- shared with the RESULT widget
	findSensors()
	resetFlight()
end

local function startDemo()						-- real flights are put aside and come back unchanged
	local real, results = flight, logBook
	newSession(real.model, true)
	flight.options = real.options
	flight.real, flight.realResults = real, results
end

local function stopDemo()
	local options = flight.options
	logBook = flight.realResults
	flight = flight.real
	flight.options = options
end

local function beep(length)
	lib.beep(flight.options.Sound == 1, length)
end

local function readCels(id)						-- pack voltage: sum of the cells
	if id == 0 then return 0 end
	local cels = getValue(id)
	if type(cels) == "table" then
		local sum = 0
		for i = 1, #cels do sum = sum + cels[i] end
		return sum
	end
	return type(cels) == "number" and cels or 0
end

local function readDemo(f, now)					-- the model climbs as soon as the motor is switched on
	local t = f.flying and now - f.start or 0
	f.alt = lib.demoMotor(t)
	f.vSpd = t > 0 and (f.alt - lib.demoMotor(t - 0.5)) * 2 or 0
	f.rxBt = 5.1
	f.cels = 12.4 - math.min(t * 0.005, 2)
	f.speed = t > 0 and 45 + 15*math.sin(t/5) or 0
	f.sats = 10
end

local function tick()
	local demoOn, demoStarted = lib.demoSwitch(flight.options.Demo)
	if flight.demo and not demoOn then
		stopDemo()
	elseif demoStarted and not flight.demo and not flight.flying then	-- never interrupts a real flight
		startDemo()
	end

	local f = flight
	local opt = f.options
	local now = getTime()/100

	if not f.flying and getTime() - f.searched > 200 then
		findSensors()							-- sensors may be discovered after the widget has started
	end

	local switch = lib.number(opt.Switch)
	if f.demo then
		readDemo(f, now)
	else
		f.alt = lib.number(f.altId)
		f.vSpd = lib.number(f.vspdId)
		f.rxBt = lib.number(f.rxBtId)
		f.cels = readCels(f.celsId)
		f.speed = lib.number(f.gspdId)
		f.sats = lib.number(f.satsId)
	end

	if opt.Position == UP then switch = -switch end		-- EdgeTX: switch up is negative
	local motorOn = switch > 0
	local resetOn = switch < 0

	if not f.flying and motorOn then			-- motor switched on: take-off
		resetFlight()
		beep(250)
		f.logError = false
		f.start = now
		f.takeOff = getDateTime()
		f.number = f.number + 1
		f.flying = true

	elseif f.flying and not motorOn then		-- motor switched off: flight ended
		f.flying = false
		beep(500)
		if opt.SaveLog == 1 then
			f.landing = getDateTime()
			f.launchAlt = f.maxAlt
			f.logError = not lib.writeLog(f)
		end
		lib.addResult(f.duration)

	elseif not f.flying and resetOn and not f.resetDone then	-- opposite position resets once
		resetFlight()
		f.number = 0
		f.resetDone = true
		beep(100)
	end

	if not resetOn then
		f.resetDone = false
	end

	if f.flying then
		f.duration = now - f.start
		f.maxAlt = math.max(f.alt, f.maxAlt)
		f.maxSpeed = math.max(f.speed, f.maxSpeed)
		lib.addSample(f.graph, f.duration, f.alt)
	end
end

local function draw(widget)
	local f = flight
	local dec = lib.decimalZero

	local rows = {
		{ f.flying and "Výška" or "Max výška", dec(f.flying and f.alt or f.maxAlt).."m" },
		{ "Let", dec(f.duration).."s" }
	}
	local speed
	if f.gspdId ~= 0 then
		rows[#rows+1] = { "km/h", dec(f.speed), f.sats < settings.minSats }
		rows[#rows+1] = { "Max km/h", dec(f.maxSpeed) }
		speed = dec(f.speed).."km/h"
	else
		rows[#rows+1] = { "Vario", dec(f.vSpd).."m/s" }
		speed = dec(f.vSpd).."m/s"
	end
	if f.celsId ~= 0 then
		rows[#rows+1] = { "Baterie", dec(f.cels).."V" }
	end
	rows[#rows+1] = { "Přijímač", dec(f.rxBt).."V", f.rxBt < settings.lowRxBt }

	lib.drawFlight(widget.zone, {
		title = model.getInfo().name,
		state = (f.demo and "DEMO " or "")..(f.flying and "LET" or "STOP"),
		active = f.flying,
		number = f.number,
		rows = rows,
		brief = dec(f.duration).."s  "..speed.."  Rx "..dec(f.rxBt).."V",
		graph = f.graph,
		notice = f.logError and "LET NEULOŽEN" or nil
	})
end

--  ================================
--	  widget interface
--  ================================
local function update(widget, opts)
	widget.options = opts
	if flight then flight.options = opts end
end

local function create(zone, opts)
	local widget = { zone = zone }
	if lib then
		local key = lib.modelKey()
		if flight == nil or flight.model ~= key then
			newSession(key)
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
		lcd.drawText(4, 4, "Chybí "..LIB_PATH, SMLSIZE + COLOR_THEME_WARNING)
		return
	end
	tick()
	draw(widget)
end

return {
	name = "MOTOR",
	options = options,
	create = create,
	update = update,
	background = background,
	refresh = refresh,
	translate = function(name) return labels[name] end
}
