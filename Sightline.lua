-- Sightline Threat Meters ("Sightline"): healer view with two windows.
-- Both windows follow the same rule:
--   Hostile unit  -> threat on that unit itself.
--   Friendly unit -> threat on whatever that unit is targeting.
--   Focus window:  uses your focus ("focus" or "focustarget").
--   Target window: enemy targeted -> threat on it (focus + you).
--                  friend targeted -> threat on what they're fighting.
-- Built for WoW: Forever (Midnight-based client). Threat values can come
-- back as "secret values" in restricted content, so every read is guarded:
-- secret numbers are only handed straight to UI widgets, never compared.
-- Fonts and bar textures from LibSharedMedia show up in the options if
-- another addon provides it; it is not required.

local ADDON = ...
local UPDATE_INTERVAL = 0.2
local WHITE = "Interface\\Buttons\\WHITE8x8"

----------------------------------------------------------------------
-- Defaults
----------------------------------------------------------------------
local lookDefaults = {
    width = 220,
    height = 18,            -- bar height
    headerHeight = 20,
    borderSize = 1,
    font = "Fonts\\FRIZQT__.TTF",
    titleSize = 12,
    textSize = 11,
    outline = "OUTLINE",    -- "", "OUTLINE", "THICKOUTLINE"
    shadowColor = { 0, 0, 0, 0 },
    titleColor = { 0xDC / 255, 0xA7 / 255, 0x7F / 255, 1 },    -- #DCA77F
    bgColor = { 0.06, 0.06, 0.06, 0.85 },
    titleBarColor = { 0x1B / 255, 0x1B / 255, 0x1B / 255, 1 }, -- #1B1B1B
    trackColor = { 0, 0, 0, 0.35 },
    borderColor = { 0, 0, 0, 1 },
    textColor = { 1, 1, 1, 1 },
    -- Threat status colors: 0 not tanking, 1 about to pull,
    -- 2 tanking (insecure), 3 tanking (secure).
    threat0 = { 0.69, 0.69, 0.69, 1 },
    threat1 = { 1, 1, 0.47, 1 },
    threat2 = { 1, 0.6, 0, 1 },
    threat3 = { 0xBF / 255, 0, 0x11 / 255, 1 },              -- #BF0011
    barTexture = WHITE,
    aggroMarker = "icon",   -- "icon", "text" or "off"
    aggroIconSize = 22,
}

local defaults = {
    locked = false,
    hideOutOfCombat = false,
    showIcons = true,
    barColor = "class", -- "class" or "threat"
    windows = {
        focus  = { point = "CENTER", relPoint = "CENTER", x = 0, y = -180, enabled = true, maxRows = 5, showGroup = false },
        target = { point = "CENTER", relPoint = "CENTER", x = 0, y = -260, enabled = true, maxRows = 5, showGroup = false },
    },
}
for k, v in pairs(lookDefaults) do defaults[k] = v end

local db

-- Newer UI pieces that not every WoW version has.
local HAS_MODERN_MENU = MenuUtil ~= nil and Menu ~= nil

local function isSecret(v)
    return issecretvalue ~= nil and issecretvalue(v)
end

local function copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = copy(x) end
    return t
end

local function titleColor()
    local c = db and db.titleColor or lookDefaults.titleColor
    return c[1], c[2], c[3]
end

----------------------------------------------------------------------
-- Media lists (built-in, plus LibSharedMedia if another addon loads it)
----------------------------------------------------------------------
local builtinFonts = {
    { "Friz Quadrata", "Fonts\\FRIZQT__.TTF" },
    { "Arial Narrow",  "Fonts\\ARIALN.TTF" },
    { "Morpheus",      "Fonts\\MORPHEUS.TTF" },
    { "Skurri",        "Fonts\\SKURRI.TTF" },
}

local builtinTextures = {
    { "Flat",       WHITE },
    { "Blizzard",   "Interface\\TargetingFrame\\UI-StatusBar" },
    { "Raid",       "Interface\\RaidFrame\\Raid-Bar-Hp-Fill" },
}

local function mediaList(kind, builtin)
    local list, seen = {}, {}
    for _, e in ipairs(builtin) do
        list[#list + 1] = e
        seen[e[2]] = true
    end
    local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
    if LSM then
        for _, name in ipairs(LSM:List(kind)) do
            local path = LSM:Fetch(kind, name)
            if path and not seen[path] then
                list[#list + 1] = { name, path }
                seen[path] = true
            end
        end
    end
    return list
end

----------------------------------------------------------------------
-- Class helpers
----------------------------------------------------------------------
local function getClass(unit)
    local ok, _, classFile = pcall(UnitClass, unit)
    if ok and not isSecret(classFile) and type(classFile) == "string" then
        return classFile
    end
end

local function setClassIcon(tex, classFile)
    if classFile then
        local atlas = "classicon-" .. classFile:lower()
        if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
            tex:SetAtlas(atlas)
            return
        end
        local coords = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[classFile]
        if coords then
            tex:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
            tex:SetTexCoord(unpack(coords))
            return
        end
    end
    tex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
end

-- Pure priest white is glaring on a full bar; use a soft grey instead.
local classOverrides = { PRIEST = { 0.8, 0.8, 0.8 } }

local function classColor(classFile)
    local o = classFile and classOverrides[classFile]
    if o then return o[1], o[2], o[3] end
    local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if c then return c.r, c.g, c.b end
    return 0.6, 0.6, 0.6
end

----------------------------------------------------------------------
-- Display helpers (pcall-wrapped for secret safety)
----------------------------------------------------------------------
local function threatColorTo(setter, obj, status, fr, fg, fb)
    local ok = pcall(function()
        local c = db["threat" .. (status or 0)]
        local r, g, b = c[1], c[2], c[3]
        setter(obj, r, g, b)
    end)
    if not ok then setter(obj, fr, fg, fb) end
end

local function setBarColor(bar, r, g, b)
    bar:SetStatusBarColor(r, g, b)
    local tex = bar:GetStatusBarTexture()
    if tex then tex:SetVertexColor(r, g, b) end
end

local function safeSetText(fs, value, fallback)
    if not pcall(fs.SetText, fs, value) then fs:SetText(fallback) end
end

----------------------------------------------------------------------
-- Window factory
----------------------------------------------------------------------
local windows = {}

local function createRow(parent)
    local row = CreateFrame("Frame", nil, parent)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetPoint("TOPLEFT")
    row.icon:SetPoint("BOTTOMLEFT")

    local bar = CreateFrame("StatusBar", nil, row)
    bar:SetStatusBarTexture(WHITE)
    bar:SetMinMaxValues(0, 100)
    bar:SetValue(0)
    row.bar = bar

    bar.bg = bar:CreateTexture(nil, "BACKGROUND")
    bar.bg:SetAllPoints()

    row.pct = bar:CreateFontString(nil, "OVERLAY")
    row.pct:SetPoint("RIGHT", -4, 0)
    row.pct:SetJustifyH("RIGHT")

    -- Aggro marker: crossed swords (the game's combat icon).
    row.aggroSlot = bar:CreateTexture(nil, "BACKGROUND")
    row.aggroSlot:SetPoint("RIGHT", row.pct, "LEFT", -3, 0)
    row.aggroSlot:SetHeight(1)
    row.aggroSlot:SetWidth(0.001)

    row.aggro = bar:CreateTexture(nil, "OVERLAY")
    row.aggro:SetTexture("Interface\\CharacterFrame\\UI-StateIcon")
    row.aggro:SetTexCoord(0.5, 1, 0, 0.484)
    row.aggro:SetPoint("CENTER", row.aggroSlot, "CENTER")
    row.aggro:Hide()

    row.aggroText = bar:CreateFontString(nil, "OVERLAY")
    row.aggroText:SetPoint("RIGHT", row.aggroSlot, "RIGHT")
    row.aggroText:Hide()

    row.name = bar:CreateFontString(nil, "OVERLAY")
    row.name:SetPoint("LEFT", 4, 0)
    row.name:SetPoint("RIGHT", row.aggroSlot, "LEFT", -3, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    return row
end

-- key: saved-variable key. mob: unit whose threat table we read.
-- owner: the friendly unit whose target that mob is.
-- fallbackName: title label shown in parentheses.
-- resolve (optional): called each update to pick mob/owner dynamically.
local function createWindow(key, mob, owner, ownerFallback, fallbackName, resolve)
    local frame = CreateFrame("Frame", "Sightline_" .. key, UIParent, "BackdropTemplate")
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:Hide()

    local titleBar = CreateFrame("Frame", nil, frame)
    titleBar.bg = titleBar:CreateTexture(nil, "BACKGROUND")
    titleBar.bg:SetAllPoints()

    local gear = CreateFrame("Button", nil, titleBar)
    gear:SetSize(14, 14)
    gear:SetPoint("RIGHT", -5, 0)
    gear.icon = gear:CreateTexture(nil, "ARTWORK")
    gear.icon:SetAllPoints()
    gear.icon:SetTexture("Interface\\WorldMap\\Gear_64Grey")
    gear.icon:SetVertexColor(0.6, 0.6, 0.6)
    gear:SetScript("OnEnter", function(self) self.icon:SetVertexColor(1, 1, 1) end)
    gear:SetScript("OnLeave", function(self) self.icon:SetVertexColor(0.6, 0.6, 0.6) end)
    gear:SetScript("OnClick", function()
        local o = SightlineOptions
        if o then o:SetShown(not o:IsShown()) end
    end)

    local header = titleBar:CreateFontString(nil, "OVERLAY")
    header:SetPoint("LEFT", 6, 0)
    header:SetPoint("RIGHT", gear, "LEFT", -4, 0)
    header:SetJustifyH("LEFT")
    header:SetWordWrap(false)

    local win = {
        key = key, mob = mob, owner = owner,
        fallbackName = fallbackName, resolve = resolve,
        frame = frame, titleBar = titleBar, header = header,
        ownerFallback = ownerFallback,
        pool = {},      -- row widgets, created as needed
        rowCount = 2,
    }

    frame:SetScript("OnDragStart", function(self)
        if not db.locked then self:StartMoving() end
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local saved = db.windows[key]
        local point, _, relPoint, x, y = self:GetPoint()
        saved.point, saved.relPoint, saved.x, saved.y = point, relPoint, x, y
    end)

    windows[#windows + 1] = win
    return win
end

-- Focus window picks its mob each update:
--   Hostile focus  -> threat on your focus.
--   Friendly focus -> threat on what they're fighting (focustarget).
local function resolveFocusWindow()
    local ok, hostile = pcall(UnitCanAttack, "player", "focus")
    if ok and not isSecret(hostile) and hostile then
        return "focus", "focustarget", "Its target", "Your focus"
    end
    return "focustarget", "focus", "Focus", "Focus target"
end

createWindow("focus", "focustarget", "focus", "Focus", "Focus target", resolveFocusWindow)

-- Target window picks its mob each update:
--   Hostile target  -> threat on your target. Top bar is your focus,
--                      or whoever the mob is attacking if you have no focus.
--   Friendly target -> threat on what they're fighting (targettarget).
local function resolveTargetWindow()
    local ok, hostile = pcall(UnitCanAttack, "player", "target")
    if ok and not isSecret(hostile) and hostile then
        if UnitExists("focus") then
            return "target", "focus", "Focus", "Your target"
        end
        return "target", "targettarget", "Its target", "Your target"
    end
    return "targettarget", "target", "Target", "Target's target"
end

createWindow("target", "targettarget", "target", "Target", "Target's target", resolveTargetWindow)

----------------------------------------------------------------------
-- Layout and look
----------------------------------------------------------------------
local function setFont(fs, size)
    if not pcall(fs.SetFont, fs, db.font, size, db.outline) then
        fs:SetFont(lookDefaults.font, size, db.outline)
    end
    local s = db.shadowColor
    fs:SetShadowColor(s[1], s[2], s[3], s[4])
    fs:SetShadowOffset(1, -1)
end

local function styleRow(row)
    local h = db.height
    row:SetHeight(h)
    row.icon:SetWidth(h)
    row.icon:SetShown(db.showIcons)
    row.bar:ClearAllPoints()
    row.bar:SetPoint("TOPRIGHT")
    row.bar:SetPoint("BOTTOMRIGHT")
    if db.showIcons then
        row.bar:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 1, 0)
    else
        row.bar:SetPoint("TOPLEFT")
    end
    row.bar:SetStatusBarTexture(db.barTexture)
    row.bar.bg:SetColorTexture(unpack(db.trackColor))
    setFont(row.name, db.textSize)
    row.name:SetTextColor(unpack(db.textColor))
    setFont(row.pct, db.textSize)
    row.aggro:SetSize(db.aggroIconSize, db.aggroIconSize)
    setFont(row.aggroText, db.textSize)
    row.aggroText:SetText("AGGRO") -- only after a font is set
    row.aggroText:SetTextColor(db.threat3[1], db.threat3[2], db.threat3[3])
end

local function getRowUI(win, i)
    local row = win.pool[i]
    if not row then
        row = createRow(win.frame)
        win.pool[i] = row
        styleRow(row)
    end
    return row
end

-- Row slots a window is sized for: its max rows in whole-group mode,
-- otherwise 2 (the person with aggro, and you).
local function rowSlots(win)
    if db.windows[win.key].showGroup then return db.windows[win.key].maxRows end
    return 2
end

-- Size the window for its row slots (a fixed height), then show the
-- first n rows; unused slots stay empty.
local function layoutRows(win, n)
    local slots = rowSlots(win)
    n = math.min(n, slots)
    local layoutKey = n .. ":" .. slots
    if win.layoutN == layoutKey then return end
    win.layoutN = layoutKey
    local h, hh, bs = db.height, db.headerHeight, db.borderSize
    win.frame:SetSize(db.width, bs + hh + 1 + slots * (h + 1) - 1 + bs)
    for i = 1, n do
        local row = getRowUI(win, i)
        local y = -(bs + hh + 1 + (i - 1) * (h + 1))
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", bs, y)
        row:SetPoint("TOPRIGHT", -bs, y)
        row:Show()
    end
    for i = n + 1, #win.pool do win.pool[i]:Hide() end
end

local function applyLayout()
    local hh, bs = db.headerHeight, db.borderSize
    for _, win in ipairs(windows) do
        local saved = db.windows[win.key]
        local frame = win.frame
        frame:ClearAllPoints()
        frame:SetPoint(saved.point, UIParent, saved.relPoint, saved.x, saved.y)
        frame:EnableMouse(not db.locked)

        -- Window background and border
        frame:SetBackdrop({
            bgFile = WHITE,
            edgeFile = bs > 0 and WHITE or nil,
            edgeSize = bs,
        })
        frame:SetBackdropColor(unpack(db.bgColor))
        if bs > 0 then frame:SetBackdropBorderColor(unpack(db.borderColor)) end

        -- Title bar
        win.titleBar:ClearAllPoints()
        win.titleBar:SetPoint("TOPLEFT", bs, -bs)
        win.titleBar:SetPoint("TOPRIGHT", -bs, -bs)
        win.titleBar:SetHeight(hh)
        win.titleBar.bg:SetColorTexture(unpack(db.titleBarColor))
        setFont(win.header, db.titleSize)

        -- Rows
        for _, row in ipairs(win.pool) do styleRow(row) end
        win.layoutN = nil
        layoutRows(win, win.rowCount)
    end
end

----------------------------------------------------------------------
-- Update
----------------------------------------------------------------------
local function setTitle(win)
    local r, g, b = titleColor()
    if not win.hasData then
        win.header:SetFormattedText("|cff%02x%02x%02x%s|r",
            r * 255, g * 255, b * 255, win.key == "focus" and "No Focus" or "No Target")
        return
    end
    local mobName = UnitName(win.mob)
    local ok = pcall(win.header.SetFormattedText, win.header,
        "|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, mobName)
    if not ok then
        win.header:SetFormattedText("|cff%02x%02x%02x%s|r",
            r * 255, g * 255, b * 255, win.fallbackName)
    end
end

-- Is this unit the one the mob is attacking? Uses who the mob is
-- targeting, so it works even when threat numbers are hidden.
local function holdsAggro(unit, mob, isTanking)
    if not isSecret(isTanking) and isTanking then return true end
    local ok, same = pcall(UnitIsUnit, unit, mob .. "target")
    return ok and not isSecret(same) and same == true
end

-- Shows the aggro marker (icon or text). Returns the text tag to
-- append to the %, or "" when the icon is used or there's no aggro.
-- The icon or "AGGRO" text sits in the same slot, left of the %.
-- The slot collapses when nothing shows so names get the full width.
local function setAggroMarker(row, on)
    local mode = db.aggroMarker
    local showIcon = on and mode == "icon"
    local showText = on and mode == "text"
    row.aggro:SetShown(showIcon)
    row.aggroText:SetShown(showText)
    local w = 0.001
    if showIcon then
        w = db.aggroIconSize
    elseif showText then
        w = row.aggroText:GetStringWidth() or 40
    end
    row.aggroSlot:SetWidth(w)
    return ""
end

local function updateRow(r, row, mob)
    local bar = row.bar
    local classFile = getClass(r.unit)

    local name = r.label
    if not name then
        local ok, n = pcall(UnitName, r.unit)
        if ok and (isSecret(n) or n ~= nil) then name = n else name = r.fallback end
    end
    safeSetText(row.name, name, r.label or r.fallback)
    if db.showIcons then setClassIcon(row.icon, classFile) end

    local ok, isTanking, status, scaledPct = pcall(UnitDetailedThreatSituation, r.unit, mob)
    local hasThreat = ok and (isSecret(scaledPct) or scaledPct ~= nil)

    -- Bar color: class color, or threat color if chosen in options.
    if db.barColor == "threat" and hasThreat then
        threatColorTo(setBarColor, bar, status, 0.5, 0.5, 0.5)
    else
        setBarColor(bar, classColor(classFile))
    end

    if not hasThreat then
        setAggroMarker(row, false)
        bar:SetValue(0)
        row.pct:SetText("--")
        row.pct:SetTextColor(0.7, 0.7, 0.7)
        return
    end

    -- In class-color mode the % text carries the threat color.
    if db.barColor == "class" then
        threatColorTo(row.pct.SetTextColor, row.pct, status, 1, 1, 1)
    else
        row.pct:SetTextColor(unpack(db.textColor))
    end

    local tag = setAggroMarker(row, holdsAggro(r.unit, mob, isTanking))

    if isSecret(scaledPct) then
        -- Restricted content: hand the secret straight to widgets.
        pcall(bar.SetValue, bar, scaledPct)
        if not pcall(row.pct.SetFormattedText, row.pct, "%.0f%%%s", scaledPct, tag) then
            row.pct:SetText("?" .. tag)
        end
    else
        bar:SetValue(scaledPct)
        row.pct:SetFormattedText("%.0f%%%s", scaledPct, tag)
    end
end

-- Windows stay on screen unless turned off or hidden out of combat.
local function isVisible(win)
    if not db.windows[win.key].enabled then return false end
    if db.hideOutOfCombat and not UnitAffectingCombat("player") then return false end
    return true
end

-- True when there's a friendly owner fighting a hostile mob to read.
local function hasData(win)
    if not UnitExists(win.mob) then return false end
    if UnitExists(win.owner) then
        local ok1, ownerHostile = pcall(UnitCanAttack, "player", win.owner)
        if ok1 and not isSecret(ownerHostile) and ownerHostile then return false end
    end
    local ok2, mobHostile = pcall(UnitCanAttack, "player", win.mob)
    if ok2 and not isSecret(mobHostile) and not mobHostile then return false end
    return true
end

-- Always a plain true/false: a hidden or missing answer counts as false.
-- (The game can return nothing here, and a mix of nil and false broke
-- the party sort.)
local function unitIs(a, b)
    local ok, same = pcall(UnitIsUnit, a, b)
    if not ok or isSecret(same) then return false end
    return same == true
end

local function groupUnits()
    local list = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do list[#list + 1] = "raid" .. i end
    else
        list[1] = "player"
        for i = 1, GetNumSubgroupMembers() do list[#list + 1] = "party" .. i end
    end
    return list
end

-- Role order used when threat numbers are hidden.
local ROLE_ORDER = { TANK = 1, HEALER = 2, DAMAGER = 3 }
local function roleRank(unit)
    if not UnitGroupRolesAssigned then return 4 end
    local ok, role = pcall(UnitGroupRolesAssigned, unit)
    if not ok or isSecret(role) then return 4 end
    return ROLE_ORDER[role] or 4
end

-- Whole-group mode: everyone on the mob's threat list, highest first.
-- (If the game hides the numbers they can't be compared, so the list
-- stays in group order.)
local function groupRows(win)
    local entries, anySecret = {}, false
    local holder = win.mob .. "target"
    for i, u in ipairs(groupUnits()) do
        if UnitExists(u) then
            local ok, _, _, pct = pcall(UnitDetailedThreatSituation, u, win.mob)
            if ok and (isSecret(pct) or pct ~= nil) then
                if isSecret(pct) then anySecret = true end
                entries[#entries + 1] = {
                    unit = u, pct = pct, fallback = "?", index = i,
                    label = unitIs(u, "player") and "You" or nil,
                    aggro = unitIs(u, holder),
                    role = roleRank(u),
                }
            end
        end
    end
    if not anySecret then
        table.sort(entries, function(a, b) return a.pct > b.pct end)
    else
        -- Numbers hidden: aggro holder first, then tanks, healers, damage,
        -- then anyone without a role; group order within each.
        table.sort(entries, function(a, b)
            if a.aggro ~= b.aggro then return a.aggro end
            if a.role ~= b.role then return a.role < b.role end
            return a.index < b.index
        end)
    end
    local maxRows = db.windows[win.key].maxRows
    while #entries > maxRows do table.remove(entries) end
    return entries
end

-- Default: whoever has aggro (the mob's target) plus you.
local function aggroRows(win)
    local rows = {}
    local holder = win.mob .. "target"
    if not UnitExists(holder) then
        rows[1] = { unit = win.owner, fallback = win.ownerFallback }
    elseif not unitIs(holder, "player") then
        rows[1] = { unit = holder, fallback = "Aggro" }
    end
    rows[#rows + 1] = { unit = "player", label = "You" }
    return rows
end

local function buildRows(win)
    if not win.hasData then
        return {
            { unit = win.owner, fallback = win.ownerFallback },
            { unit = "player", label = "You" },
        }
    end
    if db.windows[win.key].showGroup then
        local rows = groupRows(win)
        if #rows > 0 then return rows end
    end
    return aggroRows(win)
end

local function updateWindow(win)
    if win.resolve then
        local mob, owner, ownerFallback, fallbackName = win.resolve()
        win.mob, win.owner, win.fallbackName = mob, owner, fallbackName
        win.ownerFallback = ownerFallback
    end
    if not isVisible(win) then
        win.frame:Hide()
        return
    end
    win.hasData = hasData(win)
    setTitle(win)
    -- With no data, rows still draw: names and icons, "--" for threat.
    local rows = buildRows(win)
    local n = math.min(#rows, rowSlots(win))
    win.rowCount = n
    layoutRows(win, n)
    for i = 1, n do updateRow(rows[i], getRowUI(win, i), win.mob) end
    win.frame:Show()
end

local testing = false

local function update()
    if not db or testing then return end
    for _, win in ipairs(windows) do updateWindow(win) end
end

local function showTest()
    local _, myClass = UnitClass("player")
    local r, g, b = titleColor()
    for _, win in ipairs(windows) do
        win.header:SetFormattedText("|cff%02x%02x%02xSample Mob|r", r * 255, g * 255, b * 255)
        local samples
        if db.windows[win.key].showGroup then
            samples = {
                { "Focus", "WARRIOR", 100, 3, " AGGRO" },
                { "Mage", "MAGE", 92, 1, "" },
                { "Rogue", "ROGUE", 75, 0, "" },
                { "You", myClass, 60, 0, "" },
                { "Hunter", "HUNTER", 40, 0, "" },
            }
            while #samples > db.windows[win.key].maxRows do table.remove(samples) end
        else
            samples = {
                { "Focus", "WARRIOR", 100, 3, " AGGRO" },
                { "You", myClass, 60, 0, "" },
            }
        end
        win.rowCount = #samples
        layoutRows(win, #samples)
        for i, s in ipairs(samples) do
            local row = getRowUI(win, i)
            row.name:SetText(s[1])
            if db.showIcons then setClassIcon(row.icon, s[2]) end
            row.bar:SetValue(s[3])
            local tc = db["threat" .. s[4]]
            local tr, tg, tb = tc[1], tc[2], tc[3]
            if db.barColor == "threat" then
                setBarColor(row.bar, tr, tg, tb)
                row.pct:SetTextColor(unpack(db.textColor))
            else
                setBarColor(row.bar, classColor(s[2]))
                row.pct:SetTextColor(tr, tg, tb)
            end
            local tag = setAggroMarker(row, s[5] ~= "")
            row.pct:SetFormattedText("%d%%%s", s[3], tag)
        end
        win.frame:Show()
    end
    testing = true
end

local testButton -- set when the options window is built

local function setTesting(on)
    if on then
        showTest()
    else
        testing = false
        update()
    end
    if testButton then testButton:SetText(on and "Stop test" or "Test windows") end
end

local function toggleTest()
    setTesting(not testing)
end

-- Re-apply look; keeps test samples up if test mode is on.
local function refreshLook()
    applyLayout()
    if testing then showTest() else update() end
end

----------------------------------------------------------------------
-- Settings load
----------------------------------------------------------------------
local function loadSettings()
    -- Carry settings over from the addon's old name (FocusThreat).
    if SightlineDB == nil and FocusThreatDB ~= nil then
        SightlineDB = FocusThreatDB
    end
    FocusThreatDB = nil
    SightlineDB = SightlineDB or {}
    local saved = SightlineDB

    -- Migrate the old single-window position into the focus window.
    if saved.point and not saved.windows then
        saved.windows = { focus = {
            point = saved.point, relPoint = saved.relPoint, x = saved.x, y = saved.y,
        } }
        saved.point, saved.relPoint, saved.x, saved.y = nil, nil, nil, nil
    end

    for k, v in pairs(defaults) do
        if saved[k] == nil and k ~= "windows" then saved[k] = copy(v) end
    end
    saved.windows = saved.windows or {}
    for key, winDefaults in pairs(defaults.windows) do
        saved.windows[key] = saved.windows[key] or {}
        for k, v in pairs(winDefaults) do
            if saved.windows[key][k] == nil then saved.windows[key][k] = v end
        end
    end
    if saved.showGroup ~= nil then
        for _, w in pairs(saved.windows) do w.showGroup = saved.showGroup end
        saved.showGroup = nil
    end
    for _, w in pairs(saved.windows) do
        if type(w.maxRows) == "number" and w.maxRows < 2 then w.maxRows = 2 end
    end
    -- Only one minimap entry by default: clients with the Addon Compartment
    -- (retail, Forever) use that; other clients get the minimap button.
    -- Applied once, then the player's choice in the options sticks.
    if not saved.minimapDefaultSet then
        saved.showMinimap = (AddonCompartmentFrame == nil)
        saved.minimapDefaultSet = true
    end
    db = saved
end

----------------------------------------------------------------------
-- Options window (two columns)
----------------------------------------------------------------------
local COL_W = 260
local options = CreateFrame("Frame", "SightlineOptions", UIParent, "BackdropTemplate")
options:SetSize(COL_W * 2 + 40, 756)
options:SetPoint("CENTER")
options:SetFrameStrata("DIALOG")
options:SetClampedToScreen(true)
options:SetMovable(true)
options:EnableMouse(true)
options:RegisterForDrag("LeftButton")
options:SetScript("OnDragStart", options.StartMoving)
options:SetScript("OnDragStop", options.StopMovingOrSizing)
options:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
options:SetBackdropColor(0.06, 0.06, 0.06, 0.95)
options:SetBackdropBorderColor(0, 0, 0, 1)
options:Hide()
tinsert(UISpecialFrames, "SightlineOptions") -- Escape closes it

options.title = options:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
options.title:SetPoint("TOPLEFT", 14, -12)
options.title:SetText("Sightline Threat Meters")

options.close = CreateFrame("Button", nil, options, "UIPanelCloseButton")
options.close:SetPoint("TOPRIGHT", -2, -2)

local refreshers = {}
local updateMinimapButton -- defined with the minimap button further down
local onAccentChanged -- set once applyOptionAccent exists
local accentTargets = { fonts = { options.title }, thumbs = {} }

-- Each column tracks its own x and next y.
local cols = {
    { x = 14,          y = -46 },
    { x = 14 + COL_W + 12, y = -46 },
}

local function place(col, frame, dx)
    frame:SetPoint("TOPLEFT", options, "TOPLEFT", col.x + (dx or 0), col.y)
end

local function sectionLabel(col, text)
    local fs = options:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    place(col, fs)
    fs:SetText(text)
    accentTargets.fonts[#accentTargets.fonts + 1] = fs
    col.y = col.y - 20
end

local function addCheck(col, label, get, set)
    local cb = CreateFrame("CheckButton", nil, options, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    place(col, cb, -2)
    local fs = options:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    fs:SetText(label)
    cb:SetScript("OnClick", function(self)
        set(self:GetChecked() and true or false)
        refreshLook()
        for _, fn in ipairs(refreshers) do fn() end
    end)
    refreshers[#refreshers + 1] = function() cb:SetChecked(get()) end
    col.y = col.y - 26
end

local function addSlider(col, label, minV, maxV, get, set, isEnabled)
    local fs = options:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    place(col, fs, 2)
    col.y = col.y - 18

    local s = CreateFrame("Slider", nil, options, "BackdropTemplate")
    s:SetOrientation("HORIZONTAL")
    place(col, s, 2)
    s:SetSize(COL_W - 12, 12)
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(1)
    s:SetObeyStepOnDrag(true)
    s:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    s:SetBackdropColor(1, 1, 1, 0.08)
    s:SetBackdropBorderColor(0, 0, 0, 1)
    s:SetThumbTexture(WHITE)
    s:GetThumbTexture():SetSize(8, 12)
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(self, delta)
        if self:IsEnabled() then self:SetValue(self:GetValue() + delta) end
    end)
    s:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v + 0.5)
        fs:SetFormattedText("%s: |cffffffff%d|r", label, v)
        if v ~= get() then
            set(v)
            refreshLook()
        end
    end)
    refreshers[#refreshers + 1] = function()
        s:SetValue(get())
        fs:SetFormattedText("%s: |cffffffff%d|r", label, get())
        local on = isEnabled == nil or isEnabled()
        if on then s:Enable() else s:Disable() end
        s:SetAlpha(on and 1 or 0.35)
        fs:SetAlpha(on and 1 or 0.35)
    end
    accentTargets.thumbs[#accentTargets.thumbs + 1] = s
    col.y = col.y - 24
end

-- items: list of { label, value }
local function addDropdown(col, label, itemsFn, get, set)
    local fs = options:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    place(col, fs, 2)
    fs:SetText(label)
    col.y = col.y - 16

    if not HAS_MODERN_MENU then
        -- Older clients: a button that cycles through the choices.
        local b = CreateFrame("Button", nil, options, "UIPanelButtonTemplate")
        place(col, b, 2)
        b:SetSize(COL_W - 12, 22)
        local function current()
            local items = itemsFn()
            for i, item in ipairs(items) do
                if db and get() == item[2] then return i, items end
            end
            return 0, items
        end
        local function paint()
            local i, items = current()
            b:SetText((items[i] and items[i][1] or "Custom") .. "  >")
        end
        b:SetScript("OnClick", function()
            local i, items = current()
            local nextItem = items[i % #items + 1]
            set(nextItem[2])
            paint()
            refreshLook()
        end)
        refreshers[#refreshers + 1] = paint
        col.y = col.y - 32
        return
    end

    local dd = CreateFrame("DropdownButton", nil, options, "WowStyle1DropdownTemplate")
    place(col, dd, 2)
    dd:SetWidth(COL_W - 12)
    dd:SetupMenu(function(_, root)
        for _, item in ipairs(itemsFn()) do
            root:CreateRadio(item[1],
                function() return db ~= nil and get() == item[2] end,
                function()
                    set(item[2])
                    refreshLook()
                end)
        end
    end)
    refreshers[#refreshers + 1] = function() dd:GenerateMenu() end
    col.y = col.y - 32
end

-- Opens the game's color picker, using the newer API where the client
-- has it and the older field-based one otherwise. onChange(r, g, b, a).
local function openColorPicker(c, hasAlpha, onChange)
    local cp = ColorPickerFrame
    if cp.SetupColorPickerAndShow then
        cp:SetupColorPickerAndShow({
            r = c[1], g = c[2], b = c[3],
            opacity = c[4],
            hasOpacity = hasAlpha,
            swatchFunc = function()
                local r, g, b = cp:GetColorRGB()
                onChange(r, g, b, hasAlpha and cp:GetColorAlpha() or 1)
            end,
            opacityFunc = function()
                local r, g, b = cp:GetColorRGB()
                onChange(r, g, b, cp:GetColorAlpha())
            end,
            cancelFunc = function() onChange(c[1], c[2], c[3], c[4]) end,
        })
        return
    end
    -- Older clients: the slider stores transparency, so alpha = 1 - value.
    local function readAlpha()
        if hasAlpha and OpacitySliderFrame then return 1 - OpacitySliderFrame:GetValue() end
        return 1
    end
    cp:Hide()
    cp.hasOpacity = hasAlpha
    cp.opacity = 1 - c[4]
    cp.previousValues = { c[1], c[2], c[3], c[4] }
    cp.func = function()
        local r, g, b = cp:GetColorRGB()
        onChange(r, g, b, readAlpha())
    end
    cp.opacityFunc = cp.func
    cp.cancelFunc = function() onChange(c[1], c[2], c[3], c[4]) end
    cp:SetColorRGB(c[1], c[2], c[3])
    ShowUIPanel(cp)
end

-- Color swatch that opens the game's color picker.
local function addColor(col, label, key, hasAlpha)
    local sw = CreateFrame("Button", nil, options, "BackdropTemplate")
    sw:SetSize(18, 18)
    place(col, sw, 2)
    sw:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    sw:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)

    local fs = options:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("LEFT", sw, "RIGHT", 8, 0)
    fs:SetText(label)

    local function paint()
        local c = db[key]
        sw:SetBackdropColor(c[1], c[2], c[3], hasAlpha and math.max(c[4], 0.15) or 1)
        if hasAlpha then
            fs:SetFormattedText("%s |cff999999(%d%%)|r", label, math.floor(c[4] * 100 + 0.5))
        end
    end

    local function store(r, g, b, a)
        db[key] = { r, g, b, hasAlpha and a or 1 }
        paint()
        refreshLook()
        if key == "titleColor" and onAccentChanged then onAccentChanged() end
    end

    sw:SetScript("OnClick", function()
        local c = db[key]
        openColorPicker(c, hasAlpha, store)
    end)

    refreshers[#refreshers + 1] = paint
    col.y = col.y - 24
end

local function addButton(label, x, onClick)
    local b = CreateFrame("Button", nil, options, "UIPanelButtonTemplate")
    b:SetSize(140, 24)
    b:SetPoint("BOTTOMLEFT", x, 14)
    b:SetText(label)
    b:SetScript("OnClick", onClick)
    return b
end

local L, R = cols[1], cols[2]

-- Left column: windows and sizes
sectionLabel(L, "Windows")
addCheck(L, "Show focus window",
    function() return db.windows.focus.enabled end,
    function(v) db.windows.focus.enabled = v end)
addCheck(L, "Show target window",
    function() return db.windows.target.enabled end,
    function(v) db.windows.target.enabled = v end)
addCheck(L, "Show minimap button",
    function() return db.showMinimap end,
    function(v) db.showMinimap = v; updateMinimapButton() end)
addCheck(L, "Lock windows",
    function() return db.locked end,
    function(v) db.locked = v end)
addCheck(L, "Hide out of combat",
    function() return db.hideOutOfCombat end,
    function(v) db.hideOutOfCombat = v end)
addCheck(L, "Show class icons",
    function() return db.showIcons end,
    function(v) db.showIcons = v end)
addCheck(L, "Color bars by threat instead of class",
    function() return db.barColor == "threat" end,
    function(v) db.barColor = v and "threat" or "class" end)
addCheck(L, "Focus window: whole party/raid",
    function() return db.windows.focus.showGroup end,
    function(v) db.windows.focus.showGroup = v end)
addCheck(L, "Target window: whole party/raid",
    function() return db.windows.target.showGroup end,
    function(v) db.windows.target.showGroup = v end)

L.y = L.y - 6
sectionLabel(L, "Size")
addSlider(L, "Width", 120, 500,
    function() return db.width end, function(v) db.width = v end)
addSlider(L, "Bar height", 10, 40,
    function() return db.height end, function(v) db.height = v end)
addSlider(L, "Header height", 12, 40,
    function() return db.headerHeight end, function(v) db.headerHeight = v end)
addSlider(L, "Border size", 0, 6,
    function() return db.borderSize end, function(v) db.borderSize = v end)
addSlider(L, "Aggro icon size", 8, 40,
    function() return db.aggroIconSize end, function(v) db.aggroIconSize = v end)
addSlider(L, "Focus window rows (party/raid mode)", 2, 40,
    function() return db.windows.focus.maxRows end, function(v) db.windows.focus.maxRows = v end,
    function() return db.windows.focus.showGroup end)
addSlider(L, "Target window rows (party/raid mode)", 2, 40,
    function() return db.windows.target.maxRows end, function(v) db.windows.target.maxRows = v end,
    function() return db.windows.target.showGroup end)
addDropdown(L, "Bar texture",
    function() return mediaList("statusbar", builtinTextures) end,
    function() return db.barTexture end, function(v) db.barTexture = v end)


-- Right column: text, then every color setting
sectionLabel(R, "Text")
addDropdown(R, "Font",
    function() return mediaList("font", builtinFonts) end,
    function() return db.font end, function(v) db.font = v end)
addSlider(R, "Title font size", 8, 24,
    function() return db.titleSize end, function(v) db.titleSize = v end)
addSlider(R, "Bar font size", 8, 24,
    function() return db.textSize end, function(v) db.textSize = v end)
addDropdown(R, "Font outline",
    function() return { { "None", "" }, { "Outline", "OUTLINE" }, { "Thick outline", "THICKOUTLINE" } } end,
    function() return db.outline end, function(v) db.outline = v end)
addDropdown(R, "Aggro marker",
    function() return { { "Icon", "icon" }, { "Text (AGGRO)", "text" }, { "Off", "off" } } end,
    function() return db.aggroMarker end, function(v) db.aggroMarker = v end)

R.y = R.y - 6
sectionLabel(R, "Colors")
addColor(R, "Title text", "titleColor", false)
addColor(R, "Row text", "textColor", false)
addColor(R, "Text shadow", "shadowColor", true)
addColor(R, "Background", "bgColor", true)
addColor(R, "Title bar", "titleBarColor", true)
addColor(R, "Bar track (empty part)", "trackColor", true)
addColor(R, "Border", "borderColor", true)

R.y = R.y - 6
sectionLabel(R, "Threat colors")
addColor(R, "Not tanking", "threat0", false)
addColor(R, "About to pull aggro", "threat1", false)
addColor(R, "Tanking, insecure", "threat2", false)
addColor(R, "Tanking, secure", "threat3", false)

-- Bottom buttons
testButton = addButton("Test windows", 14, toggleTest)
addButton("Reset positions", 14 + 150, function()
    for key, winDefaults in pairs(defaults.windows) do
        local w = db.windows[key]
        w.point, w.relPoint, w.x, w.y = winDefaults.point, winDefaults.relPoint, winDefaults.x, winDefaults.y
    end
    refreshLook()
end)
addButton("Reset look", 14 + 300, function()
    for k, v in pairs(lookDefaults) do db[k] = copy(v) end
    for _, fn in ipairs(refreshers) do fn() end
    if onAccentChanged then onAccentChanged() end
    refreshLook()
end)

local function applyOptionAccent()
    local r, g, b = titleColor()
    for _, fs in ipairs(accentTargets.fonts) do fs:SetTextColor(r, g, b) end
    for _, s in ipairs(accentTargets.thumbs) do s:GetThumbTexture():SetVertexColor(r, g, b) end
end

options:SetScript("OnShow", function()
    for _, fn in ipairs(refreshers) do fn() end
    applyOptionAccent()
end)

onAccentChanged = applyOptionAccent

local function toggleOptions()
    options:SetShown(not options:IsShown())
end

----------------------------------------------------------------------
-- Minimap button (all versions) and Addon Compartment (retail/Forever)
----------------------------------------------------------------------
local MEDIA = "Interface\\AddOns\\Sightline\\Media\\"
-- One click handler for the minimap button and the Addon Compartment.
local function toggleLock()
    db.locked = not db.locked
    applyLayout()
    for _, fn in ipairs(refreshers) do fn() end -- keep the options checkbox in sync
    print("|cff33ff99Sightline|r: " .. (db.locked and "windows locked" or "windows unlocked, drag to move"))
end

local function handleIconClick(button)
    if button == "RightButton" then
        toggleLock()
    elseif IsShiftKeyDown() then
        toggleTest()
    else
        toggleOptions()
    end
end

-- Hover menu: what each click does, with the current state.
local function addTooltipLines(tt)
    local on, off = "|cff66ff66", "|cff999999"
    tt:AddLine("Sightline Threat Meters")
    tt:AddLine("|cffffffffLeft-click:|r open options", 0.8, 0.8, 0.8)
    tt:AddLine("|cffffffffShift + left-click:|r toggle test mode "
        .. (testing and on .. "(on)|r" or off .. "(off)|r"), 0.8, 0.8, 0.8)
    tt:AddLine("|cffffffffRight-click:|r lock or unlock windows "
        .. (db and db.locked and on .. "(locked)|r" or off .. "(unlocked)|r"), 0.8, 0.8, 0.8)
end

local function showHelpTooltip(owner)
    GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
    addTooltipLines(GameTooltip)
    GameTooltip:Show()
end

-- The minimap button comes from LibDBIcon (bundled in Libs), the library
-- most addons use, so minimap button collectors (like EllesmereUI's)
-- can pick it up. Its position is saved in db.minimapIcon.
local LDBIcon, iconDb

local function ensureMinimapIcon()
    local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
    local icon = LibStub and LibStub("LibDBIcon-1.0", true)
    if not (LDB and icon) then return end

    -- New settings table (first load, or after /stm reset)
    if type(db.minimapIcon) ~= "table" then
        db.minimapIcon = { minimapPos = db.minimapAngle or 225 }
    end
    db.minimapAngle = nil -- older builds kept the angle here
    db.minimapIcon.hide = not db.showMinimap

    if not LDBIcon then
        local obj = LDB:GetDataObjectByName("Sightline") or LDB:NewDataObject("Sightline", {
            type = "launcher",
            text = "Sightline",
            icon = MEDIA .. "Minimap",
            OnClick = function(_, button)
                handleIconClick(button)
            end,
            OnTooltipShow = function(tt) addTooltipLines(tt) end,
        })
        icon:Register("Sightline", obj, db.minimapIcon)
        LDBIcon, iconDb = icon, db.minimapIcon
    elseif iconDb ~= db.minimapIcon then
        icon:Refresh("Sightline", db.minimapIcon)
        iconDb = db.minimapIcon
    end
end

function updateMinimapButton() -- assigns the local declared above
    if not db then return end
    ensureMinimapIcon()
    if not LDBIcon then return end
    db.minimapIcon.hide = not db.showMinimap
    if db.showMinimap then LDBIcon:Show("Sightline") else LDBIcon:Hide("Sightline") end
end

-- Addon Compartment (the addon menu on the minimap in retail and Forever).
-- The .toc points at these globals.
function Sightline_OnAddonCompartmentClick(_, button)
    handleIconClick(button)
end
function Sightline_OnAddonCompartmentEnter(_, menuButton)
    showHelpTooltip(menuButton)
end
function Sightline_OnAddonCompartmentLeave()
    GameTooltip:Hide()
end

-- Entry in the game's Options > AddOns list that opens this window.
local function registerSettingsCategory()
    pcall(function()
        local panel = CreateFrame("Frame")
        panel.name = "Sightline Threat Meters"
        local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        b:SetSize(200, 26)
        b:SetPoint("TOPLEFT", 16, -16)
        b:SetText("Open Sightline Threat Meters options")
        b:SetScript("OnClick", function()
            if SettingsPanel then HideUIPanel(SettingsPanel) end
            if InterfaceOptionsFrame then HideUIPanel(InterfaceOptionsFrame) end
            options:Show()
        end)
        if Settings and Settings.RegisterCanvasLayoutCategory then
            local category = Settings.RegisterCanvasLayoutCategory(panel, "Sightline Threat Meters")
            Settings.RegisterAddOnCategory(category)
        elseif InterfaceOptions_AddCategory then
            InterfaceOptions_AddCategory(panel)
        end
    end)
end

----------------------------------------------------------------------
-- Events + throttled polling
-- (UNIT_THREAT_LIST_UPDATE doesn't fire for "focustarget" or
-- "targettarget", so polling does the real work; events just make
-- changes feel instant.)
----------------------------------------------------------------------
local elapsedSince = 0
local poller = CreateFrame("Frame")
poller:SetScript("OnUpdate", function(_, elapsed)
    elapsedSince = elapsedSince + elapsed
    if elapsedSince >= UPDATE_INTERVAL then
        elapsedSince = 0
        update()
    end
end)

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_FOCUS_CHANGED")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterUnitEvent("UNIT_TARGET", "focus", "target")
events:RegisterUnitEvent("UNIT_THREAT_SITUATION_UPDATE", "player", "focus")
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        loadSettings()
        applyLayout()
        registerSettingsCategory()
        updateMinimapButton()
        events:UnregisterEvent("ADDON_LOADED")
        return
    end
    update()
end)

----------------------------------------------------------------------
-- Slash commands
----------------------------------------------------------------------
local function msg(text)
    print("|cff33ff99Sightline|r: " .. text)
end

----------------------------------------------------------------------
-- /stm probe: diagnostic report of what the game hides, per way of
-- reaching the mob. Prints to chat; changes nothing.
----------------------------------------------------------------------
local function describe(v)
    if isSecret(v) then return "|cffff6060HIDDEN|r" end
    if v == nil then return "|cff999999none|r" end
    return "|cff66ff66" .. tostring(v) .. "|r"
end

local function probeMob(label, mob)
    if not UnitExists(mob) then
        msg(("%s (|cffffffff%s|r): no unit"):format(label, mob))
        return
    end
    local okA, hostile = pcall(UnitCanAttack, "player", mob)
    local ok, isTanking, status, pct = pcall(UnitDetailedThreatSituation, "player", mob)
    local okH, same = pcall(UnitIsUnit, mob .. "target", "player")
    local okN, name = pcall(UnitName, mob)
    msg(("%s (|cffffffff%s|r): hostile %s | your %% %s | state %s | tanking %s | is-target-you %s | name %s"):format(
        label, mob,
        okA and describe(hostile) or "error",
        ok and describe(pct) or "error",
        ok and describe(status) or "error",
        ok and describe(isTanking) or "error",
        okH and describe(same) or "error",
        okN and (isSecret(name) and describe(name) or "|cff66ff66readable|r") or "error"))
end

-- Find the direct nameplate handle for a unit, without comparing anything.
local function nameplateTokenFor(unit)
    if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return nil, "no nameplate API" end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    if not ok then return nil, "lookup error: |cffff9999" .. tostring(plate) .. "|r" end
    if isSecret(plate) then return nil, "lookup HIDDEN" end
    if plate == nil then return nil, "no nameplate (off, off screen or refused)" end
    local token = plate.namePlateUnitToken
    if token == nil and plate.UnitFrame then token = plate.UnitFrame.unit end
    if isSecret(token) then return nil, "handle HIDDEN" end
    if token == nil then return nil, "nameplate has no handle" end
    return token
end

local function runProbe()
    msg("|cffffd24a--- probe start ---|r")
    msg("secret values on this client: " .. describe(issecretvalue ~= nil))
    local okR, role = pcall(UnitGroupRolesAssigned or function() return nil end, "player")
    msg("your group role: " .. (okR and describe(role) or "error"))

    -- Direct handles
    probeMob("Your target", "target")
    probeMob("Your focus", "focus")
    -- Secondhand handles (through another player)
    probeMob("Focus's target", "focustarget")
    probeMob("Target's target", "targettarget")

    -- The nameplate route for the secondhand handles
    for _, unit in ipairs({ "focustarget", "targettarget" }) do
        if UnitExists(unit) then
            local token, why = nameplateTokenFor(unit)
            if token then
                msg(("Nameplate for |cffffffff%s|r: found |cffffffff%s|r"):format(unit, token))
                probeMob("  read through nameplate", token)
            else
                msg(("Nameplate for |cffffffff%s|r: %s"):format(unit, why))
            end
        end
    end
    -- Everyone's role (does the game show other players' roles?)
    local roles = {}
    for _, u in ipairs(groupUnits()) do
        if UnitExists(u) then
            local okU, r = pcall(UnitGroupRolesAssigned or function() return nil end, u)
            roles[#roles + 1] = u .. " " .. (okU and describe(r) or "error")
        end
    end
    msg("group roles: " .. table.concat(roles, ", "))

    -- Scan every visible enemy nameplate directly (no secondhand units).
    if C_NamePlate and C_NamePlate.GetNamePlates then
        local okP, plates = pcall(C_NamePlate.GetNamePlates)
        if not okP then
            msg("nameplate scan: error |cffff9999" .. tostring(plates) .. "|r")
        elseif isSecret(plates) then
            msg("nameplate scan: list HIDDEN")
        else
            msg(("nameplate scan: %d nameplate(s) visible"):format(#plates))
            local shown = 0
            for _, plate in ipairs(plates) do
                local token = not isSecret(plate) and plate and
                    (plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit))
                if token and not isSecret(token) and shown < 5 then
                    shown = shown + 1
                    local okT, tTank, _, tPct = pcall(UnitDetailedThreatSituation, "focus", token)
                    local okM, _, _, mPct = pcall(UnitDetailedThreatSituation, "player", token)
                    msg(("  |cffffffff%s|r: focus tanking %s, focus %% %s | your %% %s"):format(
                        token,
                        okT and describe(tTank) or "error", okT and describe(tPct) or "error",
                        okM and describe(mPct) or "error"))
                end
            end
        end
    else
        msg("nameplate scan: no nameplate list API")
    end
    -- Dry run of the focus window's party sort, showing what it sees
    local fwin
    for _, w in ipairs(windows) do if w.key == "focus" then fwin = w end end
    if fwin then
        if fwin.resolve then
            local mob, owner = fwin.resolve()
            fwin.mob, fwin.owner = mob, owner
        end
        if UnitExists(fwin.mob) then
            local okG, rows = pcall(groupRows, fwin)
            if not okG then
                msg("focus list sort: |cffff6060error|r |cffff9999" .. tostring(rows) .. "|r")
            else
                msg(("focus list sort (mob |cffffffff%s|r): %d row(s)"):format(fwin.mob, #rows))
                for i, e in ipairs(rows) do
                    local okU, r = pcall(UnitGroupRolesAssigned or function() return nil end, e.unit)
                    msg(("  %d. |cffffffff%s|r role %s rank %s | aggro %s | threat hidden %s"):format(
                        i, e.unit, okU and describe(r) or "error", describe(e.role),
                        describe(e.aggro), describe(isSecret(e.pct))))
                end
            end
        else
            msg("focus list sort: focus window has no mob right now")
        end
    end
    msg("|cffffd24a--- probe end ---|r (screenshot your chat and send it over)")
end

SLASH_SIGHTLINE1 = "/sightline"
SLASH_SIGHTLINE2 = "/stm"
SlashCmdList.SIGHTLINE = function(input)
    local cmd = strsplit(" ", (input or ""):lower())
    if cmd == "" or cmd == "options" or cmd == "config" then
        toggleOptions()
        return
    elseif cmd == "lock" then
        db.locked = true; applyLayout(); msg("locked")
    elseif cmd == "unlock" then
        db.locked = false; applyLayout(); msg("unlocked, drag to move")
    elseif cmd == "test" then
        toggleTest()
        msg("test mode " .. (testing and "on, /stm test again to stop" or "off"))
        return
    elseif cmd == "probe" then
        runProbe()
        return
    elseif cmd == "reset" then
        SightlineDB = nil
        loadSettings(); refreshLook(); updateMinimapButton(); msg("all settings reset")
    else
        msg("/stm (options) | lock | unlock | test | reset")
    end
    update()
end
