--[[

  ============================
  ===  D L G    T R A C E  ===
  ============================

  FrSky Ethos version: DLGF3K and RESULT widgets and the LOGVIEW tool.
  Based on DLGF3K.LUA (J.W.G. / filago, A.A. Costerus, Stanley J. Stembera).

  Copy the whole DLGF3K folder to /scripts on the radio. Texts follow the
  language of the radio: Czech or English.

    core.lua     altitude graph, CSV logbook, texts, drawing
    flight.lua   DLGF3K widget
    result.lua   RESULT widget
    logview.lua  LOGVIEW system tool, its icon is logview.png

--]]

local core = assert(loadfile("core.lua"))()
local flight = assert(loadfile("flight.lua"))(core)
local result = assert(loadfile("result.lua"))(core)
local logview = assert(loadfile("logview.lua"))(core)

local function init()
	system.registerWidget(flight)
	system.registerWidget(result)
	system.registerSystemTool(logview)
end

return { init = init }
