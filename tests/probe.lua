local function fire(name, ...)
  for _, f in ipairs(FRAMES) do local fn = f.scripts[name]; if fn then fn(f, ...) end end
end
fire("OnEvent", "ADDON_LOADED", "Sightline")

local SECRET = setmetatable({}, { __tostring = function() error("tostring on a secret value!") end })
local OUT = {}
print = function(s) OUT[#OUT + 1] = (tostring(s):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

UnitExists = function(u) return u ~= "none" end
UnitCanAttack = function(_, u) return u == "focustarget" or u == "targettarget" or u == "target" or u:match("^nameplate") ~= nil end
UnitGroupRolesAssigned = function() return "HEALER" end

local function scenario(title, hideSecondhand, plateMode)
  issecretvalue = function(v) return v == SECRET end
  local function hidden(mob) return hideSecondhand and (mob == "focustarget" or mob == "targettarget" or mob:match("targettarget$") or mob:match("^focustarget")) end
  UnitDetailedThreatSituation = function(u, mob)
    if hidden(mob) then return SECRET, SECRET, SECRET end
    return false, 1, 42
  end
  UnitIsUnit = function(a, b) if hidden(a) or hidden(b) then return SECRET end return a == b end
  UnitName = function(u) if hidden(u) then return SECRET end return u end
  C_NamePlate = {
    GetNamePlateForUnit = function(unit)
      if plateMode == "hidden" then return SECRET end
      if plateMode == "none" then return nil end
      if plateMode == "error" then error("Invalid unit token") end
      return { namePlateUnitToken = (unit == "focustarget") and "nameplate4" or "nameplate7" }
    end,
    GetNamePlates = function()
      return { { namePlateUnitToken = "nameplate4" }, { UnitFrame = { unit = "nameplate7" } } }
    end,
  }
  UnitGroupRolesAssigned = function(u) if hideSecondhand and u ~= "player" then return SECRET end return u == "party1" and "TANK" or "HEALER" end
  IsInRaid = function() return false end
  GetNumSubgroupMembers = function() return 2 end
  OUT = {}
  SlashCmdList.SIGHTLINE("probe")
  io.write("\n=== " .. title .. " ===\n")
  for _, l in ipairs(OUT) do io.write(l, "\n") end
end

scenario("Open world: nothing hidden", false, "found")
scenario("Dungeon theory: secondhand hidden, nameplate works", true, "found")
scenario("Worst case: secondhand hidden, nameplate lookup hidden", true, "hidden")
scenario("Your dungeon: secondhand hidden, lookup errors", true, "error")
io.write("\nPROBE OK\n")
