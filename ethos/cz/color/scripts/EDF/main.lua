--[[

  ============================
  ===  E D F   P O W E R   ===
  ============================

  FrSky Ethos version: EDF widget for EDF jets.
  Stanley J. Stembera

  Copy the whole EDF folder to /scripts on the radio. The English and the
  Czech version differ only in the variable "language" in edf.lua.

  Ethos keeps a compiled copy of this file (main.luac) and may run it even after
  main.lua is replaced, so leave everything that may change to edf.lua.

--]]

local edf = assert(loadfile("edf.lua"))()

local function init()
	system.registerWidget(edf)
end

return { init = init }
