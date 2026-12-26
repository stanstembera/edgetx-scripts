--[[

  ============================
  ===  D L G    T R A C E  ===
  ============================

  Widget pro barevná rádia s EdgeTX: graf výšky házedla, sám pozná vypuštění
  i přistání. Česká verze. Dotyková varianta widgetu DLGF3K, na kartě
  mohou být obě. Vychází z DLGF3K.LUA (J.W.G. / filago, A.A. Costerus, Stanley J. Stembera).

  Widget otevři na celou obrazovku, jinde mu rádio dotyky nepředá:
    přejetí nahoru  připraví start
    přejetí dolů    ukončí a uloží let, nebo zruší přípravu
  Ťuknutí nedělá nic. Přepínač lze použít také, ale není nutný.

  Potřebuje /WIDGETS/FLTLIB/lib.lua. Nastavení: podržet prst na widgetu.

--]]

--  ================================
--	  uživatelské nastavení
--  ================================
local settings = {
	yMaxInit = 40,		-- počáteční rozsah výšky v grafu (m)
	xMaxInit = 30,		-- počáteční rozsah času v grafu (s)
	tresholdAlt = 2,	-- výška, od které se let spustí a pod kterou skončí (m)
	lowRxBt = 5,		-- varování na nízké napětí přijímače (V)
	landTime = 3,		-- let připravený dotykem skončí po této době na zemi (s)
	swipe = 0.2			-- délka přejetí, díl výšky obrazovky
}

local LIB_PATH = "/WIDGETS/FLTLIB/lib.lua"
local libChunk = loadScript(LIB_PATH)
local lib = libChunk and libChunk()

local UP, DOWN = 1, 2				-- values of the Position option
local STOP_ALT, STOP_SW = 1, 2		-- values of the Stop option

local options = {
	{ "Switch",		SOURCE, 0 },
	{ "Position",	CHOICE, DOWN, { "NAHORU", "DOLŮ" } },
	{ "Stop",		CHOICE, STOP_ALT, { "Výškoměr", "Ručně" } },
	{ "SaveLog",	BOOL, 1 },
	{ "Sound",		BOOL, 1 },
	{ "Demo",		SOURCE, 0 }			-- keep last, the radio stores options by position
}

local labels = {
	Switch		= "Přepínač (nepovinný)",
	Position	= "Poloha pro start",
	Stop		= "Konec letu určí",
	SaveLog		= "Ukládat lety",
	Sound		= "Zvuky",
	Demo		= "Demo přepínač"
}

local STATE_STOP, STATE_READY, STATE_CLIMB, STATE_GLIDE = 0, 1, 2, 3
local stateNames = { [0] = "STOP", "PŘIPRAVEN", "START", "KLUZ" }

--	One flight state for the whole radio: every instance of the widget shows the
--	same flight, so placing it on two screens does not log the flight twice.
local flight = nil

local SWIPE_UP, SWIPE_DOWN = 1, 2
local swipe = nil					-- gesture waiting for the next tick
local swipeDone = false				-- one gesture per touch

local function resetFlight()
	flight.graph = lib.newGraph(settings.xMaxInit, settings.yMaxInit)
	flight.launchAlt = 0
	flight.maxAlt = 0
	flight.duration = 0
	flight.lap = 0
	flight.maxSpeed = 0
	if not flight.demo then lib.resetBaro() end
end

local function findSensors()
	flight.altId = lib.fieldId("Alt")
	flight.rxBtId = lib.fieldId("RxBt")
	flight.gspdId = lib.fieldId("GSpd")
	flight.searched = getTime()
end

local function newSession(key, demo)
	flight = {
		model = key,
		demo = demo,			-- simulated flight
		state = STATE_STOP,
		number = 0,				-- launch counter
		start = 0,				-- time at start of flight (s)
		hook = 0,				-- time from start to hook release (s)
		lever = 0,				-- last value of the switch
		byTouch = false,		-- launch armed by a swipe, not by the switch
		alt = 0, rxBt = 0, speed = 0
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

local function readDemo(f, now)					-- the glider starts 2 s after launch mode is armed
	if f.state == STATE_STOP then
		f.demoLaunch = nil
	elseif f.demoLaunch == nil then
		f.demoLaunch = now + 2
		f.demoNumber = f.number + 1
	end
	local t = f.demoLaunch and now - f.demoLaunch or 0
	f.alt = lib.demoGlider(t, f.demoNumber or 1)
	f.rxBt = 5.1
	f.speed = f.alt > 0 and (t < 3 and 90 - 20*t or 28 + 5*math.sin(t/3)) or 0
end

local function readSwipe(widget, event, touch)	-- one long, mostly vertical move of the finger
	if event == EVT_TOUCH_FIRST or event == EVT_TOUCH_BREAK then
		swipeDone = false
	elseif event == EVT_TOUCH_SLIDE and touch and touch.startY and not swipeDone then
		local dx, dy = touch.x - touch.startX, touch.y - touch.startY
		if math.abs(dy) >= widget.zone.h * settings.swipe and math.abs(dy) > 2*math.abs(dx) then
			swipe = dy < 0 and SWIPE_UP or SWIPE_DOWN
			swipeDone = true
		end
	end
end

local function onGround(f, now)					-- low for landTime, so a low pass does not end the flight
	if f.alt >= settings.tresholdAlt - 1 then
		f.lowSince = nil
		return false
	end
	f.lowSince = f.lowSince or now
	return now - f.lowSince >= settings.landTime
end

local function tick()
	local gesture = swipe
	swipe = nil

	local demoOn, demoStarted = lib.demoSwitch(flight.options.Demo)
	if flight.demo and not demoOn then
		stopDemo()
	elseif demoStarted and not flight.demo and flight.state <= STATE_READY then	-- never interrupts a real flight
		startDemo()
	end

	local f = flight
	local opt = f.options
	local now = getTime()/100

	if f.state == STATE_STOP and getTime() - f.searched > 200 then
		findSensors()							-- sensors may be discovered after the widget has started
	end

	local switch = lib.number(opt.Switch)
	if f.demo then
		readDemo(f, now)
	else
		f.alt = lib.number(f.altId)
		f.rxBt = lib.number(f.rxBtId)
		f.speed = lib.number(f.gspdId)
	end

	if opt.Position == UP then switch = -switch end		-- EdgeTX: switch up is negative
	local leverOn = switch > 0 and f.lever <= 0			-- the switch works by flipping, a swipe can overrule it
	f.lever = switch
	if leverOn then
		f.byTouch = false
	elseif gesture == SWIPE_UP and f.state == STATE_STOP then
		f.byTouch = true
	end
	local launchOn = leverOn or gesture == SWIPE_UP
	local stopNow = gesture == SWIPE_DOWN
	local launchOff = switch < 0 and not f.byTouch

	if f.state == STATE_STOP then
		if launchOn then
			resetFlight()
			beep(250)
			f.logError = false
			f.lowSince = nil
			f.state = STATE_READY
		end

	elseif f.state == STATE_READY then
		if launchOff or stopNow then			-- launch mode ended without a flight
			if stopNow then beep(100) end
			f.state = STATE_STOP
		elseif f.alt > settings.tresholdAlt then	-- launch detected
			f.start = now
			f.takeOff = getDateTime()
			f.number = f.number + 1
			f.state = STATE_CLIMB
			if not f.demo then
				model.setTimer(0, { mode = 1 })	-- unlock lap timer
			end
		end

	elseif not stopNow and f.state == STATE_CLIMB and f.alt < f.maxAlt and f.alt > 2*settings.tresholdAlt then
		f.hook = now - f.start					-- altitude decreases: top of launch
		f.launchAlt = f.maxAlt
		f.state = STATE_GLIDE
		beep(1000)

	elseif stopNow or launchOff and (opt.Stop == STOP_SW or f.alt < settings.tresholdAlt - 1)
			or f.byTouch and opt.Stop == STOP_ALT and onGround(f, now) then		-- landing
		if f.lowSince and not stopNow and f.byTouch then	-- the wait on the ground is not flight time
			f.duration = f.lowSince - f.start
			f.lap = f.state == STATE_GLIDE and math.max(f.duration - f.hook, 0) or 0
		end
		f.state = STATE_STOP
		beep(500)
		if opt.SaveLog == 1 then
			f.landing = getDateTime()
			f.logError = not lib.writeLog(f)
		end
		lib.addResult(f.lap)
	end

	if f.state >= STATE_CLIMB then
		f.duration = now - f.start
		f.maxAlt = math.max(f.alt, f.maxAlt)
		f.maxSpeed = math.max(f.speed, f.maxSpeed)
		if f.state == STATE_CLIMB then
			f.launchAlt = f.alt
		else
			f.lap = f.duration - f.hook
		end
		lib.addSample(f.graph, f.duration, f.alt)
	end
end

local function drawHint(widget, fullScreen)		-- what a swipe does now, in the top of the graph
	local zone, state = widget.zone, flight.state
	if zone.w < 300 or zone.h < 150 or state >= STATE_CLIMB or flight.logError then return end
	local text
	if fullScreen then
		text = state == STATE_STOP and "Přejeď nahoru: příprava startu" or "Házej! Přejetí dolů: zrušit"
	elseif flight.options.Switch == 0 then
		text = "Dotyk funguje na celé obrazovce"
	end
	if text then
		lcd.drawText(38, 30, text, BOLD + COLOR_THEME_PRIMARY1)
	end
end

local function draw(widget)
	local f = flight
	local dec = lib.decimalZero
	local flying = f.state >= STATE_CLIMB
	local lowRxBt = f.rxBt < settings.lowRxBt

	local rows = {
		{ flying and "Výška" or "Max výška", dec(flying and f.alt or f.maxAlt).."m" },
		{ "Vyhození", dec(f.launchAlt).."m" },
		{ "Kluz", dec(f.lap).."s" },
		{ "Let", dec(f.duration).."s" }
	}
	if f.gspdId ~= 0 then
		rows[#rows+1] = { "Max km/h", dec(f.maxSpeed) }
	end
	rows[#rows+1] = { "Přijímač", dec(f.rxBt).."V", lowRxBt }

	lib.drawFlight(widget.zone, {
		title = model.getInfo().name,
		state = (f.demo and "DEMO " or "")..stateNames[f.state],
		active = f.state ~= STATE_STOP,
		number = f.number,
		rows = rows,
		brief = "Kluz "..dec(f.lap).."s  Vyh "..dec(f.launchAlt).."m  Rx "..dec(f.rxBt).."V",
		graph = f.graph,
		launchAlt = f.state ~= STATE_CLIMB and f.launchAlt or nil,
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
	if event then readSwipe(widget, event, touchState) end	-- event is nil outside full screen
	tick()
	draw(widget)
	drawHint(widget, event ~= nil)
end

return {
	name = "DLGTOUCH",
	options = options,
	create = create,
	update = update,
	background = background,
	refresh = refresh,
	translate = function(name) return labels[name] end
}
