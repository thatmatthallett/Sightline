local function fire(name, ...)
  for _, f in ipairs(FRAMES) do local fn = f.scripts[name]; if fn then fn(f, ...) end end
end
fire("OnEvent", "ADDON_LOADED", "Sightline")
local icon = LibStub("LibDBIcon-1.0")
assert(icon:IsRegistered("Sightline"), "not registered with LibDBIcon")
local btn = icon:GetMinimapButton("Sightline")
assert(btn, "LibDBIcon made no button")
print("registered with LibDBIcon:", tostring(icon:IsRegistered("Sightline")), "| button:", btn and "yes")
print("default showMinimap:", tostring(SightlineDB.showMinimap), "| hide flag:", tostring(SightlineDB.minimapIcon.hide))
assert(SightlineDB.minimapIcon.hide == not SightlineDB.showMinimap)

-- clicks go through the data object
local obj = LibStub("LibDataBroker-1.1"):GetDataObjectByName("Sightline")
local shift = false
IsShiftKeyDown = function() return shift end
local lockedBefore = SightlineDB.locked
obj.OnClick(btn, "RightButton")
assert(SightlineDB.locked == not lockedBefore, "right-click should toggle lock")
obj.OnClick(btn, "RightButton")
assert(SightlineDB.locked == lockedBefore, "second right-click should toggle back")
local optionsShown
SightlineOptions.SetShown = function(_, v) optionsShown = v end
SightlineOptions.IsShown = function() return optionsShown end
obj.OnClick(btn, "LeftButton")
assert(optionsShown == true, "left-click should open options")
shift = true
obj.OnClick(btn, "LeftButton")   -- shift + left: test mode on
local tt = { lines = {}, AddLine = function(self, t) self.lines[#self.lines + 1] = t end }
obj.OnTooltipShow(tt)
assert(#tt.lines == 4, "tooltip should have 4 lines")
assert(tt.lines[3]:find("test mode") and tt.lines[3]:find("%(on%)"), "tooltip should show test mode on")
assert(optionsShown == true, "shift-click should not touch the options window")
obj.OnClick(btn, "LeftButton")   -- shift + left: test mode off
tt.lines = {}; obj.OnTooltipShow(tt)
assert(tt.lines[3]:find("%(off%)"), "tooltip should show test mode off")
for _, l in ipairs(tt.lines) do print("  tooltip: " .. l:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
shift = false
-- Addon Compartment uses the same handler
local lk = SightlineDB.locked
Sightline_OnAddonCompartmentClick("Sightline", "RightButton")
assert(SightlineDB.locked == not lk, "compartment right-click should toggle lock")
Sightline_OnAddonCompartmentClick("Sightline", "RightButton")

-- option toggles the icon
local hidden, shown = 0, 0
local origHide, origShow = icon.Hide, icon.Show
icon.Hide = function(self, n) hidden = hidden + 1; return origHide(self, n) end
icon.Show = function(self, n) shown = shown + 1; return origShow(self, n) end
SightlineDB.showMinimap = true;  SlashCmdList.SIGHTLINE("lock")   -- any command triggers an update path
SightlineDB.showMinimap = false
-- call through the options checkbox path: find frames with OnClick and click them all
for _, f in ipairs(FRAMES) do if f.scripts.OnClick and f ~= btn then pcall(f.scripts.OnClick, f, "LeftButton") end end
print("Show calls:", shown, "| Hide calls:", hidden)
assert(shown + hidden > 0, "icon visibility never updated")

-- /stm reset creates a fresh settings table; icon must follow it
SlashCmdList.SIGHTLINE("reset")
assert(type(SightlineDB.minimapIcon) == "table", "icon settings missing after reset")
print("MINIMAP (LibDBIcon) OK")
