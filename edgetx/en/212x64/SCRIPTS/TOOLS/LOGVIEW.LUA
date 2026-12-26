-- LogBook Viewer
--[[

  =================================
  ===  L O G B O O K   V I E W  ===
  =================================

  Stanley J. Stembera

  Standalone LUA script for EdgeTX/OpenTX that browses the CSV logbooks
  written to the SD card by DLGF3K.LUA and MOTOR.LUA.

  Start it from the radio menu (Radio settings -> Tools) or directly from
  the SD card browser (long press on the file -> Execute).

  Pages:
    FILES    - list of /LOGS/<Model>-LogBook-<date>.csv files
    FLIGHTS  - list of the flights stored in the selected file
    DETAIL   - altitude graph and values of the selected flight

  Files are read in small chunks spread over several screen refreshes, so
  even a large logbook can be opened without running out of memory - only
  the short value part of each line is kept, the altitude graph is read
  from the card again when a flight is opened.

  212x64

--]]

--  ================================
--	  variables for user to adjust
--  ================================
local settings = {
	logDir		= "/LOGS",		-- directory scanned for logbook files
	maxFlights	= 200,			-- max number of flights kept in memory
	chunkSize	= 480,			-- bytes read from SD per io.read call
	chunkPerRun	= 16,			-- io.read calls per screen refresh
	probeDays	= 60			-- days searched back if dir() is unavailable
}

--  ================================
--	  display layout
--  ================================
local LCD_W = LCD_W or 212

local display = {
	gLeft		= 14,			-- starting column of graph
	gWidth		= 128,			-- width of graph data area
	gRight		= 142,			-- ending column of graph
	pSep		= 144,			-- vertical separator between graph and info panel
	pLabel		= 146,			-- x of info panel labels (SMLSIZE)
	pValue		= 163,			-- x of info panel values (MIDSIZE)
	fileRows	= 6,			-- visible rows of the file list
	flightRows	= 5				-- visible rows of the flight list
}

local col = {					-- columns of the flight list
	no		= 2,
	time	= 22,
	max		= 74,
	launch	= 110,
	lap		= 146,
	dur		= 180
}

--  ================================
--	  helpers
--  ================================
local splitCsv = function(line)
	local fields = {}
	local pos = 1
	while true do
		local comma = string.find(line, ",", pos, true)
		if not comma then
			fields[#fields+1] = string.sub(line, pos)
			break
		end
		fields[#fields+1] = string.sub(line, pos, comma-1)
		pos = comma + 1
	end
	return fields
end

local fieldsBefore = function(line, count)			-- keep only the first "count" fields
	local pos = 1
	for i = 1, count do
		local comma = string.find(line, ",", pos, true)
		if not comma then return line end
		pos = comma + 1
	end
	return string.sub(line, 1, pos - 2)
end

local fieldAt = function(line, index)				-- single field, without copying the whole line
	local pos = 1
	for i = 1, index - 1 do
		local comma = string.find(line, ",", pos, true)
		if not comma then return "" end
		pos = comma + 1
	end
	local comma = string.find(line, ",", pos, true)
	return comma and string.sub(line, pos, comma-1) or string.sub(line, pos)
end

local shorten = function(text, chars)
	if string.len(text) > chars then
		return string.sub(text, 1, chars)
	end
	return text
end

--  ================================
--	  program state
--  ================================
local PAGE_FILES, PAGE_FLIGHTS, PAGE_DETAIL = 1, 2, 3

local page		= PAGE_FILES
local message	= nil				-- error / info text shown instead of a list
local loading	= nil				-- "flights" or "graph" while a file is being read
local listed	= false				-- the log directory has been read
local probe		= nil				-- state of the file name search (fallback only)

local files		= {}				-- { name, path, label, key }
local fileIndex	= 1
local fileTop	= 1

local flights	= {}				-- { info = "date,takeoff,...,lap", line = csv line number }
local flightsTotal = 0				-- flights in the file, may be more than the ones kept
local flightIndex = 1
local flightTop	= 1

local detail	= { fields = {} }
local graph		= { alts = {}, count = 0, yMax = 40, yScale = 10, target = 0 }

--  ================================
--	  chunked file reader
--  ================================
local scan = { file = nil, buf = "", line = 0, bytes = 0, done = false, aborted = false, onLine = nil }

local scanClose = function()
	if scan.file ~= nil then
		io.close(scan.file)
		scan.file = nil
	end
	scan.buf = ""
end

local scanOpen = function(path, onLine)
	scanClose()
	scan.file = io.open(path, "r")
	if scan.file == nil then return false end
	scan.buf		= ""
	scan.line		= 0
	scan.bytes		= 0
	scan.done		= false
	scan.aborted	= false
	scan.onLine		= onLine
	return true
end

local scanPump = function()							-- returns true when the whole file is processed
	for _ = 1, settings.chunkPerRun do
		if scan.done then break end

		local data = io.read(scan.file, settings.chunkSize)

		if data == nil or data == "" then
			scan.done = true
		else
			scan.bytes = scan.bytes + string.len(data)
			scan.buf = scan.buf .. data

			local pos = 1
			while true do
				local nl = string.find(scan.buf, "\n", pos, true)
				if not nl then break end
				local line = string.gsub(string.sub(scan.buf, pos, nl-1), "\r", "")
				pos = nl + 1
				if string.len(line) > 0 then
					scan.line = scan.line + 1
					if scan.onLine(line, scan.line) == false then
						scan.done = true
						scan.aborted = true
						break
					end
				end
			end
			scan.buf = string.sub(scan.buf, pos)
		end
	end

	if scan.done then
		if not scan.aborted then						-- the last line may have no newline
			local line = string.gsub(scan.buf, "\r", "")
			if string.len(line) > 0 then
				scan.line = scan.line + 1
				scan.onLine(line, scan.line)
			end
		end
		scanClose()
		return true
	end
	return false
end

--  ================================
--	  file list
--  ================================
local parseFileName = function(name)
	local label = string.gsub(name, "%.[cC][sS][vV]$", "")
	local modelName, y, m, d = string.match(label, "^(.+)%-LogBook%-(%d+)%-(%d+)%-(%d+)$")
	if modelName then
		return modelName.."  "..y.."-"..m.."-"..d, tonumber(y)*10000 + tonumber(m)*100 + tonumber(d)
	end
	return label, -1
end

local addFile = function(name)
	local label, key = parseFileName(name)
	files[#files+1] = { name = name, path = settings.logDir.."/"..name, label = label, key = key }
end

local sortFiles = function()						-- newest logbook first
	for i = 2, #files do
		local item = files[i]
		local j = i - 1
		while j >= 1 and files[j].key < item.key do
			files[j+1] = files[j]
			j = j - 1
		end
		files[j+1] = item
	end
end

local listDir = function(path)
	if type(dir) ~= "function" then return nil end
	local names = nil
	local ok = pcall(function()
		local found = {}
		for name in dir(path) do
			if name ~= "." and name ~= ".." then
				found[#found+1] = name
			end
		end
		names = found
	end)
	if not ok then return nil end
	return names
end

local finishFileList = function()
	sortFiles()
	if #files == 0 then
		message = "No logbook found in "..settings.logDir
	end
end

--	fallback when dir() is not available: the file name of a logbook is known,
--	so the days behind us are simply probed one by one, a few per refresh
local probeStep = function()
	local monthDays = {31,28,31,30,31,30,31,31,30,31,30,31}
	local date = probe.date

	for _ = 1, 5 do
		if probe.left < 1 then return true end

		local name = probe.model.."-LogBook-"..date.year.."-"..date.mon.."-"..date.day..".csv"
		local file = io.open(settings.logDir.."/"..name, "r")
		if file ~= nil then
			io.close(file)
			addFile(name)
		end

		date.day = date.day - 1						-- step one day back
		if date.day < 1 then
			date.mon = date.mon - 1
			if date.mon < 1 then
				date.mon = 12
				date.year = date.year - 1
			end
			date.day = monthDays[date.mon]
			if date.mon == 2 and date.year % 4 == 0 and (date.year % 100 ~= 0 or date.year % 400 == 0) then
				date.day = 29
			end
		end

		probe.left = probe.left - 1
	end

	return probe.left < 1
end

local collectFiles = function()
	files = {}
	fileIndex = 1
	fileTop = 1

	local names = listDir(settings.logDir)

	if names == nil then							-- no dir() in this firmware
		probe = { date = getDateTime(), model = model.getInfo().name, left = settings.probeDays }
		return
	end

	for _, name in ipairs(names) do					-- logbook files first
		if string.match(name, "[lL]og[bB]ook") and string.match(name, "%.[cC][sS][vV]$") then
			addFile(name)
		end
	end
	if #files == 0 then								-- no match, offer every csv in the folder
		for _, name in ipairs(names) do
			if string.match(name, "%.[cC][sS][vV]$") then
				addFile(name)
			end
		end
	end

	finishFileList()
end

--  ================================
--	  reading a file
--  ================================
local onFlightLine = function(line, number)
	if number == 1 and string.sub(line, 1, 5) == "Date," then			-- header line
		if string.sub(line, 1, 13) ~= "Date,TakeOff," then				-- an EdgeTX telemetry log starts with "Date," too
			message = "Not a logbook file"
			return false
		end
		return
	end

	local info = fieldsBefore(line, 9)

	if #flights == 0 then												-- first data line decides if this is a logbook
		local _, commas = string.gsub(info, ",", ",")
		if commas < 8 or not string.match(line, "^%d+%-%d+%-%d+,") then
			message = "Not a logbook file"
			return false
		end
	end

	flightsTotal = flightsTotal + 1
	flights[#flights+1] = { info = info, line = number }
	if #flights > settings.maxFlights then
		table.remove(flights, 1)								-- out of memory budget, drop the oldest flight
	end
end

local startFlightScan = function()
	flights = {}
	flightsTotal = 0
	flightIndex = 1
	flightTop = 1
	message = nil
	if not scanOpen(files[fileIndex].path, onFlightLine) then
		message = "Cannot open "..files[fileIndex].name
		return
	end
	loading = "flights"
	page = PAGE_FLIGHTS
end

local rescaleGraph = function()
	local top = 0
	for i = 1, graph.count do
		if graph.alts[i] > top then top = graph.alts[i] end
	end
	graph.yMax = math.max(10, math.ceil(top/10) * 10)

	-- check the scale marker count, and adjust if needed
	graph.yScale = 10
	while graph.yMax/graph.yScale > 6 do
		graph.yScale = graph.yScale * 2
	end
end

local onGraphLine = function(line, number)
	if number ~= graph.target then return end

	graph.alts = {}
	graph.count = 0
	for token in string.gmatch(fieldAt(line, 10), "[^_]+") do
		local altitude = tonumber(token)
		if altitude == nil or altitude <= -10 then break end			-- -10 = unused sample
		graph.count = graph.count + 1
		graph.alts[graph.count] = altitude
	end
	rescaleGraph()
	return false														-- line found, stop reading
end

local startGraphScan = function()
	detail.fields = splitCsv(flights[flightIndex].info)
	graph.alts = {}
	graph.count = 0
	graph.target = flights[flightIndex].line
	if not scanOpen(files[fileIndex].path, onGraphLine) then
		message = "Cannot open "..files[fileIndex].name
		return
	end
	loading = "graph"
	page = PAGE_DETAIL
end

--  ================================
--	  drawing
--  ================================
local drawTitle = function(left, right)
	lcd.drawFilledRectangle(0, 0, LCD_W, 8, SOLID)
	lcd.drawText(2, 1, left, SMLSIZE+INVERS)
	if right ~= nil then
		lcd.drawText(LCD_W - 2 - string.len(right)*5, 1, right, SMLSIZE+INVERS)
	end
end

local drawFooter = function(text)
	lcd.drawText(2, 57, text, SMLSIZE)
end

local drawRow = function(y, selected)
	if selected then
		lcd.drawFilledRectangle(0, y, LCD_W, 8, SOLID)
		return SMLSIZE+INVERS
	end
	return SMLSIZE
end

local drawLoading = function()
	lcd.drawText(60, 26, "Reading "..math.floor(scan.bytes/1024).." kB", SMLSIZE)
	if loading == "flights" then
		lcd.drawText(60, 36, #flights.." flights", SMLSIZE)
	end
end

local drawFiles = function()
	drawTitle("LOGBOOK", #files.." files")

	for i = 1, display.fileRows do
		local index = fileTop + i - 1
		if index > #files then break end
		local y = i*8
		local style = drawRow(y, index == fileIndex)
		lcd.drawText(2, y+1, shorten(files[index].label, 40), style)
	end

	drawFooter("[ENT] open     [EXIT] quit")
end

local drawFlights = function()
	local count = #flights.." flights"
	if flightsTotal > #flights then
		count = #flights.." of "..flightsTotal								-- older flights did not fit in memory
	end
	drawTitle(files[fileIndex].label, count)

	lcd.drawText(col.no, 9, "#", SMLSIZE)
	lcd.drawText(col.time, 9, "Time", SMLSIZE)
	lcd.drawText(col.max, 9, "Max", SMLSIZE)
	lcd.drawText(col.launch, 9, "Lnch", SMLSIZE)
	lcd.drawText(col.lap, 9, "Lap", SMLSIZE)
	lcd.drawText(col.dur, 9, "Dur", SMLSIZE)

	for i = 1, display.flightRows do
		local index = flightTop + i - 1
		if index > #flights then break end
		local y = 8 + i*8
		local style = drawRow(y, index == flightIndex)
		local f = splitCsv(flights[index].info)
		lcd.drawText(col.no, y+1, f[4] or "-", style)
		lcd.drawText(col.time, y+1, f[2] or "-", style)
		lcd.drawText(col.max, y+1, f[6] or "-", style)
		lcd.drawText(col.launch, y+1, f[5] or "-", style)
		lcd.drawText(col.lap, y+1, f[9] or "-", style)
		lcd.drawText(col.dur, y+1, f[8] or "-", style)
	end

	drawFooter("[ENT] graph     [EXIT] back")
end

local drawDetail = function()
	local f = detail.fields

	for i = graph.yScale, graph.yMax, graph.yScale do					-- Y-axis scale
		local y = 64*(i-graph.yMax)/(0-graph.yMax)
		if y-3 > 2 then
			lcd.drawNumber(0, y-3, i, SMLSIZE)
		end
		if y > 2 then
			lcd.drawLine(display.gLeft+1, y, display.gRight, y, DOTTED, 0)
		end
	end

	if graph.count > 0 then												-- altitude trace, resampled to graph width
		for c = 1, display.gWidth do
			local i = 1
			if graph.count > 1 then
				i = math.floor((c-1)*(graph.count-1)/(display.gWidth-1) + 0.5) + 1
			end
			local y = 64*(graph.alts[i]-graph.yMax)/(0-graph.yMax)
			if y < 63 then
				lcd.drawLine(display.gLeft+c, y, display.gLeft+c, 62, SOLID, 0)
			end
		end
	else
		lcd.drawText(40, 26, "No graph data", SMLSIZE)
	end

	lcd.drawLine(display.pSep, 0, display.pSep, 63, SOLID, 0)			-- separate graph from info panel

	lcd.drawText(display.pLabel, 3, "Flt", SMLSIZE)
	lcd.drawText(display.pValue, 0, f[4] or "-", MIDSIZE+INVERS)

	lcd.drawText(display.pLabel, 16, "Alt", SMLSIZE)
	lcd.drawText(display.pValue, 13, (f[6] or "-").."m", MIDSIZE)

	lcd.drawText(display.pLabel, 29, "LnA", SMLSIZE)
	lcd.drawText(display.pValue, 26, (f[5] or "-").."m", MIDSIZE)

	lcd.drawText(display.pLabel, 42, "Lap", SMLSIZE)
	lcd.drawText(display.pValue, 39, (f[9] or "-").."s", MIDSIZE)

	lcd.drawText(display.pLabel, 55, "Spd", SMLSIZE)
	lcd.drawText(display.pValue, 52, f[7] or "-", MIDSIZE)

	-- status bar overlaid on the bottom of the graph, INVERS so it stays readable over filled bars
	lcd.drawText(15, 57, flightIndex.."/"..#flights, SMLSIZE+INVERS)
	lcd.drawText(40, 57, f[2] or "-", SMLSIZE+INVERS)
	lcd.drawText(85, 57, "Dur:"..(f[8] or "-").."s", SMLSIZE+INVERS)
end

local drawMessage = function()
	drawTitle("LOGBOOK", nil)
	lcd.drawText(20, 28, message, SMLSIZE)
	drawFooter("[EXIT] back")
end

--  ================================
--	  key events
--  ================================
-- one rotary detent / key press produces two events that are aliases of each
-- other (EVT_VIRTUAL_INC is EVT_KEY_FIRST(KEY_PLUS), followed by EVT_PLUS_BREAK),
-- so matching both would advance the selection twice. Match the portable
-- EVT_VIRTUAL_* constants only, and fall back to the legacy names just when the
-- virtual ones are missing (OpenTX before 2.3).
local EVT_INC		= EVT_VIRTUAL_INC or EVT_PLUS_BREAK
local EVT_INC_REPT	= EVT_VIRTUAL_INC_REPT or EVT_PLUS_REPT
local EVT_DEC		= EVT_VIRTUAL_DEC or EVT_MINUS_BREAK
local EVT_DEC_REPT	= EVT_VIRTUAL_DEC_REPT or EVT_MINUS_REPT
local EVT_ENT		= EVT_VIRTUAL_ENTER or EVT_ENTER_BREAK
local EVT_EXT		= EVT_VIRTUAL_EXIT or EVT_EXIT_BREAK

local isNext = function(event)
	return event == EVT_INC or event == EVT_INC_REPT
end

local isPrev = function(event)
	return event == EVT_DEC or event == EVT_DEC_REPT
end

local moveSelection = function(index, count, step)
	if count < 1 then return 1 end
	index = index + step
	if index > count then index = 1 end
	if index < 1 then index = count end
	return index
end

local keepVisible = function(index, top, rows)
	if index < top then top = index end
	if index > top + rows - 1 then top = index - rows + 1 end
	if top < 1 then top = 1 end
	return top
end

--  ==============
--	  initialize
--  ==============
local function init()
end

--  =======
--	  run
--  =======
local function run(event)

	if not listed then													-- read the log directory on the first refresh
		listed = true
		collectFiles()
		lcd.clear()
		drawTitle("LOGBOOK", nil)
		lcd.drawText(60, 26, "Searching "..settings.logDir, SMLSIZE)
		return 0
	end

	if probe ~= nil then												-- probe a few file names per refresh
		if probeStep() then
			probe = nil
			finishFileList()
		end
		lcd.clear()
		drawTitle("LOGBOOK", nil)
		lcd.drawText(60, 26, "Searching "..settings.logDir, SMLSIZE)
		return 0
	end

	if loading ~= nil then											-- read a few kB per refresh
		local finished = scanPump()

		lcd.clear()
		drawTitle("LOGBOOK", nil)
		drawLoading()
		drawFooter("[EXIT] cancel")

		if event == EVT_EXT then
			scanClose()
			loading = nil
			page = PAGE_FILES
			return 0
		end

		if finished then
			if loading == "flights" then
				if message == nil and #flights == 0 then
					message = "No flights in this file"
				end
				flightIndex = #flights									-- start on the newest flight
				if flightIndex < 1 then flightIndex = 1 end
				flightTop = keepVisible(flightIndex, 1, display.flightRows)
			end
			loading = nil
		end
		return 0
	end

	lcd.clear()

	if message ~= nil then
		if event ~= EVT_EXT and event ~= EVT_ENT then
			drawMessage()
			return 0
		end

		message = nil												-- ENT / EXIT closes the message
		if page == PAGE_DETAIL then
			page = PAGE_FLIGHTS
		elseif page == PAGE_FLIGHTS then
			page = PAGE_FILES
		elseif #files == 0 then
			return 1												-- nothing to browse, leave the script
		end
		event = 0													-- the key was used up by the message
	end

	if page == PAGE_FILES then
		if isNext(event) then
			fileIndex = moveSelection(fileIndex, #files, 1)
			fileTop = keepVisible(fileIndex, fileTop, display.fileRows)
		elseif isPrev(event) then
			fileIndex = moveSelection(fileIndex, #files, -1)
			fileTop = keepVisible(fileIndex, fileTop, display.fileRows)
		elseif event == EVT_ENT and #files > 0 then
			startFlightScan()
			return 0
		elseif event == EVT_EXT then
			scanClose()
			return 1												-- leave the script
		end
		drawFiles()

	elseif page == PAGE_FLIGHTS then
		if isNext(event) then
			flightIndex = moveSelection(flightIndex, #flights, 1)
			flightTop = keepVisible(flightIndex, flightTop, display.flightRows)
		elseif isPrev(event) then
			flightIndex = moveSelection(flightIndex, #flights, -1)
			flightTop = keepVisible(flightIndex, flightTop, display.flightRows)
		elseif event == EVT_ENT and #flights > 0 then
			startGraphScan()
			return 0
		elseif event == EVT_EXT then
			page = PAGE_FILES
			drawFiles()
			return 0
		end
		drawFlights()

	else
		if isNext(event) then										-- step to the next / previous flight
			flightIndex = moveSelection(flightIndex, #flights, 1)
			flightTop = keepVisible(flightIndex, flightTop, display.flightRows)
			startGraphScan()
			return 0
		elseif isPrev(event) then
			flightIndex = moveSelection(flightIndex, #flights, -1)
			flightTop = keepVisible(flightIndex, flightTop, display.flightRows)
			startGraphScan()
			return 0
		elseif event == EVT_EXT then
			page = PAGE_FLIGHTS
			drawFlights()
			return 0
		end
		drawDetail()
	end

	return 0
end

return { init=init, run=run }
