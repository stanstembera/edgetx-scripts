local toolName = "TNS|LogBook Viewer|TNE"
--[[

  =================================
  ===  L O G B O O K   V I E W  ===
  =================================

  Stanley J. Stembera

  Color display version. Browses the CSV logbooks written to the SD card by
  the DLGF3K and MOTOR scripts. Start it from the radio menu (Tools).
  Needs /WIDGETS/FLTLIB/lib.lua for the altitude graph.

  Pages:
    FILES    - list of /LOGS/<Model>-LogBook-<date>.csv files
    FLIGHTS  - list of the flights stored in the selected file
    DETAIL   - altitude graph and values of the selected flight

  Files are read in small chunks spread over several screen refreshes. Only
  the short value part of each line is kept, the altitude graph is read from
  the card again when a flight is opened.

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

local LIB_PATH = "/WIDGETS/FLTLIB/lib.lua"
local libChunk = loadScript(LIB_PATH)
local lib = libChunk and libChunk()

--  ================================
--	  display layout
--  ================================
local BAR_H		= 32				-- title bar, tap to go back
local FOOT_H	= 20				-- key help
local HEAD_H	= 20				-- column names of the flight list
local ROW_H		= 28

local display = {
	fileRows	= math.floor((LCD_H - BAR_H - FOOT_H) / ROW_H),
	flightRows	= math.floor((LCD_H - BAR_H - FOOT_H - HEAD_H) / ROW_H)
}

-- right edges of the flight list columns, in percent of the screen width
local columns = {
	{ "#",		4,	8 },			-- title, CSV field, position
	{ "Time",	2,	28 },
	{ "Max m",	6,	45 },
	{ "Launch",	5,	62 },
	{ "Lap s",	9,	79 },
	{ "Flight s", 8, 97 }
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
	lcd.clear(COLOR_THEME_SECONDARY3)
	lcd.drawFilledRectangle(0, 0, LCD_W, BAR_H, COLOR_THEME_SECONDARY1)
	lcd.drawText(10, 7, "<  "..left, BOLD + COLOR_THEME_PRIMARY2)
	if right ~= nil then
		lcd.drawText(LCD_W - 10, 7, right, RIGHT + COLOR_THEME_PRIMARY2)
	end
end

local drawFooter = function(text)
	lcd.drawText(10, LCD_H - FOOT_H + 2, text, SMLSIZE + COLOR_THEME_SECONDARY1)
end

local drawRow = function(y, selected)				-- returns the text color
	if selected then
		lcd.drawFilledRectangle(0, y, LCD_W, ROW_H, COLOR_THEME_FOCUS)
		return COLOR_THEME_PRIMARY2
	end
	lcd.drawLine(0, y + ROW_H - 1, LCD_W - 1, y + ROW_H - 1, SOLID, COLOR_THEME_SECONDARY2)
	return COLOR_THEME_PRIMARY1
end

local drawCentered = function(text)
	lcd.drawText(math.floor(LCD_W/2), math.floor(LCD_H/2) - 10, text, CENTER + COLOR_THEME_PRIMARY1)
end

local drawSearching = function()
	drawTitle("LOGBOOK", nil)
	drawCentered("Searching "..settings.logDir)
end

local drawLoading = function()
	drawTitle("LOGBOOK", nil)
	local text = "Reading "..math.floor(scan.bytes/1024).." kB"
	if loading == "flights" then
		text = text..", "..#flights.." flights"
	end
	drawCentered(text)
	drawFooter("[RTN] cancel")
end

local drawMessage = function()
	drawTitle("LOGBOOK", nil)
	drawCentered(message)
	drawFooter("[RTN] back")
end

local drawFiles = function()
	drawTitle("LOGBOOK", #files.." files")
	for i = 1, display.fileRows do
		local index = fileTop + i - 1
		if index > #files then break end
		local y = BAR_H + (i-1)*ROW_H
		local color = drawRow(y, index == fileIndex)
		lcd.drawText(10, y + 5, shorten(files[index].label, 48), color)
	end
	drawFooter("[wheel] select   [ENT] open   [RTN] quit")
end

local drawFlights = function()
	local count = #flights.." flights"
	if flightsTotal > #flights then
		count = #flights.." of "..flightsTotal						-- older flights did not fit in memory
	end
	drawTitle(files[fileIndex].label, count)

	for _, c in ipairs(columns) do
		lcd.drawText(math.floor(LCD_W*c[3]/100), BAR_H + 3, c[1], SMLSIZE + RIGHT + COLOR_THEME_SECONDARY1)
	end

	for i = 1, display.flightRows do
		local index = flightTop + i - 1
		if index > #flights then break end
		local y = BAR_H + HEAD_H + (i-1)*ROW_H
		local color = drawRow(y, index == flightIndex)
		local f = splitCsv(flights[index].info)
		for _, c in ipairs(columns) do
			lcd.drawText(math.floor(LCD_W*c[3]/100), y + 5, f[c[2]] or "-", RIGHT + color)
		end
	end
	drawFooter("[wheel] select   [ENT] graph   [RTN] back")
end

local drawDetail = function()
	local f = detail.fields
	local panelW = math.floor(LCD_W * 0.36)
	local graphH = LCD_H - BAR_H - FOOT_H

	drawTitle((f[1] or "").."  "..(f[2] or ""), flightIndex.."/"..#flights)

	if graph.count > 0 then
		graph.size = graph.count									-- stretch the samples over the graph width
		graph.xMax = math.max(1, tonumber(f[8]) or 1)				-- flight duration on the time scale
		graph.xScale = 5
		while graph.xMax/graph.xScale > 7 do
			graph.xScale = graph.xScale * 2
		end
		lib.drawGraph(graph, 0, BAR_H, LCD_W - panelW, graphH, tonumber(f[5]))
	else
		lcd.drawText(math.floor((LCD_W - panelW)/2), math.floor(LCD_H/2), "No graph data", CENTER + COLOR_THEME_PRIMARY1)
	end

	lib.drawPanel({
		{ "Flight",		"#"..(f[4] or "-") },
		{ "Max alt",	(f[6] or "-").."m" },
		{ "Launch",		(f[5] or "-").."m" },
		{ "Lap",		(f[9] or "-").."s" },
		{ "Duration",	(f[8] or "-").."s" },
		{ "Max km/h",	f[7] or "-" }
	}, LCD_W - panelW, BAR_H, panelW, graphH)

	drawFooter("[wheel] / swipe: other flight   [RTN] back")
end

--  ================================
--	  key and touch events
--  ================================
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

local limit = function(value, count)
	return math.max(1, math.min(value, count))
end

--	Translates keys and touch to: step (+-1), page (+-1), enter, exit, tapY
local readInput = function(event, touch)
	local input = { step = 0, page = 0 }
	if event == EVT_VIRTUAL_NEXT then
		input.step = 1
	elseif event == EVT_VIRTUAL_PREV then
		input.step = -1
	elseif event == EVT_VIRTUAL_ENTER then
		input.enter = true
	elseif event == EVT_VIRTUAL_EXIT then
		input.exit = true
	elseif touch then
		if event == EVT_TOUCH_TAP then
			if touch.y < BAR_H then
				input.exit = true
			else
				input.tapY = touch.y
			end
		elseif touch.swipeUp or touch.swipeLeft then
			input.page = 1
		elseif touch.swipeDown or touch.swipeRight then
			input.page = -1
		end
	end
	return input
end

--	Shared handling of both lists. Returns index, top, open
local browse = function(input, index, top, count, rows, listY)
	if input.step ~= 0 then
		index = moveSelection(index, count, input.step)
	elseif input.page ~= 0 then
		index = limit(index + input.page*rows, count)
	elseif input.tapY then
		local row = math.floor((input.tapY - listY) / ROW_H)
		local tapped = top + row
		if row >= 0 and row < rows and tapped <= count then
			return tapped, top, true
		end
	end
	return index, keepVisible(index, top, rows), input.enter and count > 0
end

--  =======
--	  run
--  =======
local function run(event, touch)

	if not lib then
		lcd.clear(COLOR_THEME_SECONDARY3)
		drawCentered("Missing "..LIB_PATH)
		return event == EVT_VIRTUAL_EXIT and 1 or 0
	end

	if not listed then													-- read the log directory on the first refresh
		listed = true
		collectFiles()
		drawSearching()
		return 0
	end

	if probe ~= nil then												-- probe a few file names per refresh
		if probeStep() then
			probe = nil
			finishFileList()
		end
		drawSearching()
		return 0
	end

	local input = readInput(event, touch)

	if loading ~= nil then												-- read a few kB per refresh
		if input.exit then
			scanClose()
			page = loading == "graph" and PAGE_FLIGHTS or PAGE_FILES
			loading = nil
			message = nil
			return 0
		end

		if scanPump() then
			if loading == "flights" then
				if message == nil and #flights == 0 then
					message = "No flights in this file"
				end
				flightIndex = math.max(1, #flights)						-- start on the newest flight
				flightTop = keepVisible(flightIndex, 1, display.flightRows)
			end
			loading = nil
		else
			drawLoading()
		end
		return 0
	end

	if message ~= nil then
		if input.exit or input.enter or input.tapY then					-- close the message, one page back
			message = nil
			if page == PAGE_DETAIL then
				page = PAGE_FLIGHTS
			elseif page == PAGE_FLIGHTS then
				page = PAGE_FILES
			elseif #files == 0 then
				return 1												-- nothing to browse, leave the script
			end
		else
			drawMessage()
		end
		return 0
	end

	local open

	if page == PAGE_FILES then
		if input.exit then
			return 1													-- leave the script
		end
		fileIndex, fileTop, open = browse(input, fileIndex, fileTop, #files, display.fileRows, BAR_H)
		if open then
			startFlightScan()
		else
			drawFiles()
		end

	elseif page == PAGE_FLIGHTS then
		if input.exit then
			page = PAGE_FILES
			return 0
		end
		flightIndex, flightTop, open = browse(input, flightIndex, flightTop, #flights, display.flightRows, BAR_H + HEAD_H)
		if open then
			startGraphScan()
		else
			drawFlights()
		end

	else
		if input.exit then
			page = PAGE_FLIGHTS
			return 0
		end
		local step = input.step + input.page
		if step ~= 0 then												-- previous / next flight
			flightIndex = moveSelection(flightIndex, #flights, step)
			flightTop = keepVisible(flightIndex, flightTop, display.flightRows)
			startGraphScan()
		else
			drawDetail()
		end
	end

	return 0
end

return { run = run }
