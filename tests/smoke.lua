-- Minimal WoW API mock: every widget method is a no-op returning sensible values.
unpack = unpack or table.unpack
FRAMES = {}
local function widget()
  local w = { scripts = {} }
  w.SetScript = function(self, name, fn) self.scripts[name] = fn end
  w.GetScript = function(self, name) return self.scripts[name] end
  return setmetatable(w, { __index = function(t, k)
    if k == "GetFont" then return function() return "Fonts\\FRIZQT__.TTF", 12 end end
    if k == "GetPoint" then return function() return "CENTER", nil, "CENTER", 0, 0 end end
    if k == "CreateFontString" then
      -- Like the game: text can't be set until the font string has a font
      -- (a template provides one; otherwise SetFont must be called first).
      return function(_, name, layer, template)
        local fs = widget()
        fs.hasFont = template ~= nil
        fs.SetFont = function(f) f.hasFont = true; return true end
        fs.SetText = function(f) if not f.hasFont then error("FontString:SetText(): Font not set") end end
        fs.SetFormattedText = function(f) if not f.hasFont then error("FontString:SetFormattedText(): Font not set") end end
        return fs
      end
    end
    if k == "CreateTexture" then
      return function(self) local tx = widget(); tx.GetParent = function() return self end; return tx end end
    if type(k) == "string" and k:match("^Create") then
      return function() return widget() end end
    if k == "GetStatusBarTexture" or k == "GetThumbTexture" then
      return function() return widget() end end
    if k == "GetValue" then return function() return 0 end end
    if k == "GetWidth" or k == "GetHeight" then return function() return 140 end end
    if k == "GetCenter" then return function() return 500, 500 end end
    if k == "GetEffectiveScale" then return function() return 1 end end
    if k == "IsShown" or k == "GetChecked" then return function() return false end end
    return function() end
  end })
end
CreateFrame = function(_, name, parent)
  local f = widget(); FRAMES[#FRAMES+1] = f
  f.GetParent = function() return parent end
  if name then rawset(_G, name, f) end
  return f
end
UIParent = widget(); UISpecialFrames = {}; ColorPickerFrame = widget(); Minimap = widget(); GameTooltip = widget(); GetCursorPosition = function() return 500, 600 end
issecretvalue = function() return false end
UnitExists = function(u) return u ~= "none" end
UnitCanAttack = function(_, u) return u == "focustarget" or u == "target" end
UnitName = function(u) return u end
UnitClass = function() return "Priest", "PRIEST" end
UnitIsUnit = function(a, b) return a == b end
UnitAffectingCombat = function() return true end
UnitDetailedThreatSituation = function(u) return u == "focus", (u == "focus") and 3 or 1, (u == "focus") and 100 or 55 end
IsInRaid = function() return false end
GetNumSubgroupMembers = function() return 4 end
GetTime = function() return 0 end
IsShiftKeyDown = function() return false end
C_Texture = { GetAtlasInfo = function() return true end }
RAID_CLASS_COLORS = { PRIEST = { r = 1, g = 1, b = 1 }, WARRIOR = { r = .78, g = .61, b = .43 } }
SlashCmdList = {}
strsplit = function(_, s) return s end
hooksecurefunc = function() end
tinsert = table.insert
print = print

FocusThreatDB = { width = 333, windows = { focus = { point = "TOP", relPoint = "TOP", x = 5, y = -5 } } }
-- Load files in .toc order (libraries first), like the game does.
do
  local dir = arg[1]:match("^(.*)/[^/]+$")
  local ns = {}
  for raw in io.lines(dir .. "/Sightline.toc") do
    local line = raw:gsub("\r$", "")
    if not line:match("^##") and line:match("%S") then
      local path = dir .. "/" .. line:gsub("\\", "/")
      local f = assert(loadfile(path))
      f("Sightline", ns)
    end
  end
end
local function fire(name, ...)
  for _, f in ipairs(FRAMES) do local fn = f.scripts[name]; if fn then fn(f, ...) end end
end
fire("OnEvent", "ADDON_LOADED", "Sightline")
assert(SightlineDB.width == 333 and SightlineDB.windows.focus.point == "TOP" and FocusThreatDB == nil, "migration failed")
print("migration OK")
fire("OnUpdate", 1)                       -- default rows
for _, w in pairs(SightlineDB.windows) do w.showGroup = true end
fire("OnUpdate", 1)                       -- whole group rows, sorted
SlashCmdList.SIGHTLINE("test")          -- test on (group samples)
SlashCmdList.SIGHTLINE("test")          -- test off
for _, w in pairs(SightlineDB.windows) do w.showGroup = false end
SightlineDB.height = 24
SlashCmdList.SIGHTLINE("reset")
fire("OnUpdate", 1)
UnitExists = function(u) return u == "player" end -- no focus/target: empty state
fire("OnUpdate", 1)
issecretvalue = function(v) return type(v) == "number" end -- hidden numbers
for _, w in pairs(SightlineDB.windows) do w.showGroup = true end
UnitExists = function() return true end
fire("OnUpdate", 1)
SightlineDB.windows.focus.maxRows = 2
for _, w in pairs(SightlineDB.windows) do w.showGroup = true end
issecretvalue = function() return false end
fire("OnUpdate", 1)
UnitExists = function(u) return u == "player" end
fire("OnUpdate", 1)
for _, w in pairs(SightlineDB.windows) do w.showGroup = false end
fire("OnUpdate", 1)
-- CLICKALL: press every button/checkbox once (dropdown fallbacks, color pickers, toggles)
for _, f in ipairs(FRAMES) do
  local fn = f.scripts["OnClick"]
  if fn then fn(f) end
end
-- run the color callbacks the picker would call
if rawget(ColorPickerFrame, "func") then ColorPickerFrame.func() end
fire("OnUpdate", 1)
print("SMOKE OK")
