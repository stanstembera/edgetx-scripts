--	LOGVIEW system tool: browses the CSV logbooks in /logs.
--	Pages: files - flights of a file - altitude graph of a flight.

local core = ...
local tr = core.tr

--  ================================
--	  variables for user to adjust
--  ================================
local settings = {
	pageRows = 25,			-- files or flights listed on one page
	chunkSize = 2048,		-- bytes read from the card at once
	chunksPerRun = 4		-- reads per wakeup
}

local PAGE_FILES, PAGE_FLIGHTS, PAGE_DETAIL = 1, 2, 3

local page, files, fileTop, fileIndex, flights, flightTop, flightIndex
local reader, graph, message, areaH

local showFiles, showFlights, showDetail		-- pages

--  ================================
--	  helpers
--  ================================
local function splitCsv(line)
	local fields = {}
	for field in string.gmatch(line..",", "([^,]*),") do
		fields[#fields+1] = field
	end
	return fields
end

local function button(line, rect, text, press)
	return form.addButton(line, rect, { text = text, press = press })
end

local function closeReader()
	if reader then
		reader.file:close()
		reader = nil
	end
end

local function listFiles()
	files = {}
	for _, name in ipairs(system.listFiles(core.logDir) or {}) do
		local modelName, y, m, d = string.match(name, "^(.+)%-LogBook%-(%d+)%-(%d+)%-(%d+)%.[cC][sS][vV]$")
		if modelName then
			files[#files+1] = {
				path = core.logDir.."/"..name,
				label = modelName.."  "..y.."-"..m.."-"..d,
				key = string.format("%04d%02d%02d", tonumber(y), tonumber(m), tonumber(d))
			}
		end
	end
	table.sort(files, function(a, b)			-- newest first
		if a.key ~= b.key then return a.key > b.key end
		return a.label < b.label
	end)
end

--  ================================
--	  reading a file, a few kB per wakeup
--  ================================
local function onLine(line, offset)				-- returns false when the file is not a logbook
	if offset == 0 and string.sub(line, 1, 5) == "Date," then
		return string.sub(line, 1, 13) == "Date,TakeOff,"	-- a telemetry log of the radio starts with "Date," too
	end
	local info = string.match(line, "^(%d+%-%d+%-%d+,[^,]*,[^,]*,[^,]*,[^,]*,[^,]*,[^,]*,[^,]*,[^,]*)")
	if info then
		flights[#flights+1] = { info = info, offset = offset }		-- the graph is read again when opened
	elseif #flights == 0 then
		return false
	end
	return true
end

local function startReading(index)
	closeReader()
	fileIndex = index
	flights = {}
	flightTop = 1
	message = nil
	local file = io.open(files[index].path, "r")
	if file then
		reader = { file = file, buffer = "", offset = 0 }
	else
		message = tr("Cannot open the file")
	end
	showFlights()
end

local function finishReading()
	closeReader()
	if message == nil and #flights == 0 then
		message = tr("No flights in this file")
	end
	for i = 1, #flights // 2 do					-- newest first
		flights[i], flights[#flights + 1 - i] = flights[#flights + 1 - i], flights[i]
	end
	showFlights()
end

local function readChunk()						-- returns true at the end of the file
	local data = reader.file:read(settings.chunkSize)
	local last = data == nil or data == ""
	local buffer = reader.buffer..(last and "\n" or data)
	local pos = 1
	while true do
		local newLine = string.find(buffer, "\n", pos, true)
		if not newLine then break end
		local line = string.gsub(string.sub(buffer, pos, newLine - 1), "\r", "")
		if line ~= "" and not onLine(line, reader.offset + pos - 1) then
			message = tr("Not a logbook file")
			return true
		end
		pos = newLine + 1
	end
	reader.buffer = string.sub(buffer, pos)
	reader.offset = reader.offset + pos - 1
	return last
end

local function readGraph(flight)
	graph = core.newGraph(1, 10)
	local file = io.open(files[fileIndex].path, "r")
	if not file then return end
	file:seek("set", flight.offset)
	local line = ""
	for _ = 1, 8 do
		local data = file:read(settings.chunkSize)
		if data == nil or data == "" then break end
		line = line..data
		local newLine = string.find(line, "\n", 1, true)
		if newLine then
			line = string.sub(line, 1, newLine - 1)
			break
		end
	end
	file:close()

	local fields = splitCsv(line)
	local top = 0
	for token in string.gmatch(fields[10] or "", "[^_\r]+") do
		local altitude = tonumber(token)
		if altitude == nil or altitude <= core.EMPTY then break end		-- unused sample
		graph.count = graph.count + 1
		graph.alts[graph.count] = altitude
		top = math.max(top, altitude)
	end
	core.fitY(graph, top)
	graph.size = math.max(graph.count, 1)		-- stretch the samples over the graph width
	graph.xMax = math.max(1, tonumber(fields[8]) or 1)
	while graph.xMax/graph.xScale > 7 do
		graph.xScale = graph.xScale * 2
	end
end

--  ================================
--	  pages
--  ================================
local function addPaging(top, count, newerText, olderText, open)
	if top > 1 then
		button(form.addLine(""), nil, tr(newerText), function() open(math.max(1, top - settings.pageRows)) end)
	end
	return function()
		if top + settings.pageRows <= count then
			button(form.addLine(""), nil, tr(olderText), function() open(top + settings.pageRows) end)
		end
	end
end

showFiles = function(top)
	page = PAGE_FILES
	fileTop = top or fileTop or 1
	form.clear()
	if #files == 0 then
		form.addLine(tr("No logbook found in ")..core.logDir)
		return
	end
	local addOlder = addPaging(fileTop, #files, "Newer files", "Older files", showFiles)
	for i = fileTop, math.min(fileTop + settings.pageRows - 1, #files) do
		button(form.addLine(files[i].label), nil, tr("Open"), function() startReading(i) end)
	end
	addOlder()
end

showFlights = function(top)
	page = PAGE_FLIGHTS
	flightTop = top or flightTop or 1
	form.clear()
	button(form.addLine(files[fileIndex].label), nil, tr("Back"), function() closeReader() showFiles() end)
	if reader or message then
		form.addLine(message or tr("Reading..."))
		return
	end
	local addOlder = addPaging(flightTop, #flights, "Newer flights", "Older flights", showFlights)
	for i = flightTop, math.min(flightTop + settings.pageRows - 1, #flights) do
		local f = splitCsv(flights[i].info)
		button(form.addLine("#"..f[4].."   "..f[2]), nil, f[6].." m   "..f[8].." s", function() showDetail(i) end)
	end
	addOlder()
end

showDetail = function(index)
	page = PAGE_DETAIL
	flightIndex = index
	readGraph(flights[index])
	form.clear()
	local w, h = lcd.getWindowSize()
	lcd.font(FONT_STD)
	local _, textH = lcd.getTextSize("0")
	local buttonH = textH + 14
	areaH = h - buttonH - 8
	local buttonW = (w - 32) // 3
	local y = areaH + 4
	local function step(to)
		if flights[to] then showDetail(to) end
	end
	button(nil, { x = 8, y = y, w = buttonW, h = buttonH }, tr("Older"), function() step(flightIndex + 1) end)
	button(nil, { x = 16 + buttonW, y = y, w = buttonW, h = buttonH }, tr("Back"), function() showFlights() end)
	button(nil, { x = 24 + 2*buttonW, y = y, w = buttonW, h = buttonH }, tr("Newer"), function() step(flightIndex - 1) end)
	lcd.invalidate()
end

--  ================================
--	  tool interface
--  ================================
local function create()
	message = nil
	listFiles()
	showFiles(1)
	return {}
end

local function wakeup()
	if reader then
		for _ = 1, settings.chunksPerRun do
			if readChunk() then
				finishReading()
				break
			end
		end
	end
end

local function paint()
	if page ~= PAGE_DETAIL then return end
	local w = lcd.getWindowSize()
	local f = splitCsv(flights[flightIndex].info)
	local panelW = core.panelWidth(w)
	local top = core.titleBar(w, f[1].."  "..f[2], (#flights + 1 - flightIndex).."/"..#flights, false)

	if graph.count > 0 then
		core.drawGraph(graph, 0, top, w - panelW, areaH - top, tonumber(f[5]))
	else
		lcd.color(core.textColor())
		lcd.font(FONT_STD)
		lcd.drawText((w - panelW) // 2, areaH // 2, tr("No graph data"), CENTERED)
	end
	core.drawPanel({
		{ tr("Flight"), "#"..f[4] },
		{ tr("Max alt"), f[6].."m" },
		{ tr("Launch"), f[5].."m" },
		{ tr("Lap"), f[9].."s" },
		{ tr("Duration"), f[8].."s" },
		{ "Max km/h", f[7] }
	}, w - panelW, top, panelW, areaH - top)
end

local function goBack()							-- returns false on the first page
	if page == PAGE_DETAIL then
		showFlights()
	elseif page == PAGE_FLIGHTS then
		closeReader()
		showFiles()
	else
		return false
	end
	return true
end

local function event(widget, category, value)
	if EVT_CLOSE and category == EVT_CLOSE then		-- back arrow or RTN: one page back
		return goBack()
	end
	return false
end

local function close()
	closeReader()
	files, flights, graph = nil, nil, nil
end

return {
	name = function() return tr("Flight viewer") end,
	icon = lcd.loadMask("logview.png"),
	create = create,
	wakeup = wakeup,
	paint = paint,
	event = event,
	close = close
}
