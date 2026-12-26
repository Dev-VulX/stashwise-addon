-- Stashwise: core. Namespace, saved data, events, logging, small helpers.
local ADDON, ns = ...
ns = ns or {}
Stashwise = ns

ns.name = "Stashwise"
-- Read from the .toc so the log, the report and the errors list always agree (0.5.0).
do
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local ok, v = false, nil
    if get then ok, v = pcall(get, ADDON or "Stashwise", "Version") end
    ns.version = (ok and type(v) == "string" and v ~= "") and v or "?"
end

---------------------------------------------------------------------------
-- Logging. Everything worth knowing goes here so the Debug tab can show it
-- and the copyable report can carry it. Kept in saved data across reloads.
---------------------------------------------------------------------------
ns.log = {}
local LOG_MAX = 300
ns.errorCount = 0

local function stamp()
    if date then return date("%H:%M:%S") end
    return "?"
end

function ns:Log(level, cat, msg, ...)
    if select("#", ...) > 0 then
        local ok, s = pcall(string.format, msg, ...)
        msg = ok and s or (tostring(msg) .. " [format error]")
    end
    local e = { t = stamp(), lvl = level, cat = cat or "-", msg = tostring(msg) }
    local log = ns.log
    log[#log + 1] = e
    do local R = _G.DevVulxErrors; if R and R.Note then pcall(R.Note, "Stashwise", e.t .. "  " .. level .. " [" .. e.cat .. "] " .. e.msg) end end
    if #log > LOG_MAX then table.remove(log, 1) end
    if level == "ERROR" then ns.errorCount = ns.errorCount + 1; e.serial = ns.errorCount
        local R = _G.DevVulxErrors; if R and R.Caught then pcall(R.Caught, "Stashwise", e.msg) end
    end
    if ns.db and ns.db.settings and ns.db.settings.debugChat and level ~= "DEBUG" then
        print("|cff7fb8ffStashwise|r " .. level .. " [" .. e.cat .. "] " .. e.msg)
    end
    if ns.OnLogAdded then pcall(ns.OnLogAdded, e) end
end
function ns:Debug(cat, msg, ...) self:Log("DEBUG", cat, msg, ...) end
function ns:Info(cat, msg, ...) self:Log("INFO", cat, msg, ...) end
function ns:Warn(cat, msg, ...) self:Log("WARN", cat, msg, ...) end
function ns:Error(cat, msg, ...) self:Log("ERROR", cat, msg, ...) end

-- Run fn safely. A bug in one feature is logged and never breaks the others.
local function traceback(err)
    local tb = debugstack and debugstack(2, 6, 0) or ""
    return tostring(err) .. "\n" .. tb
end
function ns.Try(cat, fn, ...)
    local n, args = select("#", ...), { ... }
    local ok, a, b, c, d = xpcall(function() return fn(unpack(args, 1, n)) end, traceback)
    if not ok then
        ns:Error(cat or "?", "%s", a)
        return nil
    end
    return a, b, c, d
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
ns.eventFrame = eventFrame
local handlers = {}

function ns:On(event, cat, fn)
    if not handlers[event] then
        handlers[event] = {}
        local ok = pcall(eventFrame.RegisterEvent, eventFrame, event)
        if not ok then
            ns:Warn("events", "This client has no %s event; that feature stays quiet.", event)
        end
    end
    table.insert(handlers[event], { cat = cat, fn = fn })
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do
        ns.Try(list[i].cat, list[i].fn, event, ...)
    end
end)

-- Run fn once, `delay` seconds after the last request with the same key.
local pending = {}
function ns:Debounce(key, delay, fn)
    pending[key] = (pending[key] or 0) + 1
    local my = pending[key]
    C_Timer.After(delay, function()
        if pending[key] == my then
            ns.Try(key, fn)
        end
    end)
end

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
function ns.ItemIDFromLink(link)
    if type(link) ~= "string" then return nil end
    local id = link:match("item:(%-?%d+)")
    return id and tonumber(id) or nil
end

function ns.NameFromLink(link)
    if type(link) ~= "string" then return nil end
    return link:match("|h%[(.-)%]|h")
end

function ns.GetItemInfo(item)
    local f = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not f or item == nil then return nil end
    return f(item)
end

function ns.GetItemInfoInstant(item)
    local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not f or item == nil then return nil end
    return f(item)
end

function ns.ItemIcon(itemID)
    if C_Item and C_Item.GetItemIconByID then
        local icon = C_Item.GetItemIconByID(itemID)
        if icon then return icon end
    end
    local _, _, _, _, icon = ns.GetItemInfoInstant(itemID)
    return icon or 134400 -- question mark
end

function ns.RequestItem(itemID)
    if C_Item and C_Item.RequestLoadItemDataByID and itemID then
        pcall(C_Item.RequestLoadItemDataByID, itemID)
    end
end

-- Remember item names so quest text ("Linen Cloth: 2/8") can be matched to
-- item IDs, and so lists can show names for items not yet in the cache.
function ns:RememberItem(itemID, link)
    if not itemID or not self.db then return end
    local names = self.db.itemNames
    if not names[itemID] then
        local name = ns.NameFromLink(link) or ns.GetItemInfo(itemID)
        if name then
            names[itemID] = name
            self.nameToID = nil
        end
    end
end

function ns:ItemName(itemID)
    return (self.db and self.db.itemNames[itemID]) or ns.GetItemInfo(itemID) or ("item " .. tostring(itemID))
end

function ns:FindItemIDByName(name)
    if not name or not self.db then return nil end
    if not self.nameToID then
        local map = {}
        for id, n in pairs(self.db.itemNames) do map[n:lower()] = id end
        self.nameToID = map
    end
    return self.nameToID[name:lower()]
end

function ns.FormatMoney(copper)
    copper = math.floor(tonumber(copper) or 0)
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = (BreakUpLargeNumbers and BreakUpLargeNumbers(g) or g) .. "|cffffd100g|r" end
    if s > 0 or g > 0 then parts[#parts + 1] = s .. "|cffc7c7cfs|r" end
    if g == 0 then parts[#parts + 1] = c .. "|cffeda55fc|r" end
    return table.concat(parts, " ")
end

ns.CLASS_COLORS = {
    WARRIOR = "c79c6e", PALADIN = "f58cba", HUNTER = "abd473", ROGUE = "fff569",
    PRIEST = "ffffff", SHAMAN = "0070de", MAGE = "69ccf0", WARLOCK = "9482c9", DRUID = "ff7d0a",
}
function ns.ClassColor(classFile)
    local c = RAID_CLASS_COLORS and classFile and RAID_CLASS_COLORS[classFile]
    if c and c.colorStr then return c.colorStr:sub(3) end
    return ns.CLASS_COLORS[classFile or ""] or "dddddd"
end

function ns:CharLabel(key, noOwner)
    local c, partner = self:GetChar(key)
    if not c then return key end
    local name = c.name or key
    if partner then
        return "|cff" .. ns.ClassColor(c.classFile) .. name .. "|r"
            .. (noOwner and "" or (" |cffaaaaaa(" .. (partner.label or "friend") .. ")|r"))
    end
    if self.multiRealm and c.realm then name = name .. "-" .. c.realm end
    return "|cff" .. ns.ClassColor(c.classFile) .. name .. "|r"
end

function ns.Plural(n, one, many)
    return n == 1 and one or many
end

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
local DEFAULTS = {
    tooltip = true,          -- counts on item tooltips
    tooltipThisRealm = true, -- only characters on this realm in tooltips
    skipEveryday = true,     -- leave hearthstones and simple tools off tooltips and the Items tab
    questPopup = true,       -- pop-up when a quest needs something an alt holds
    questOthers = true,      -- pop-up when you hold something another toon's quest needs
    questLogMarks = true,    -- small bag mark in the quest log
    craftPanel = true,       -- panel beside the profession window
    junkGuard = true,        -- warn at vendors before Sell All Junk sells kept items
    keepNeeded = true,       -- hold back what Last Watch says the Darkmoon Faire or a reputation takes
    upgradeWhites = false,   -- include common (white) gear in upgrade checks
    upgradeSoonLevels = 3,   -- also show upgrades usable within this many levels
    minimap = true,
    minimapAngle = 200,
    backpackButton = true,
    debugChat = false,       -- echo warnings and errors to chat
    recipeTips = true,       -- recipe scrolls say which character should learn them; crafted items say who makes them
    shareCount = true,       -- a sharing partner's items count in quest pop-ups and crafting
    shareAsks = true,        -- let sharing partners ask you for items
    auctionTips = true,      -- auctions on item tooltips
    vendorAfter = 3,         -- unsold tries in a row before an item goes on the vendor list (0 = never)
    vendorRemind = true,     -- at a vendor, name the vendor list items in your bags
}

local function applyDefaults(t, d)
    for k, v in pairs(d) do
        if t[k] == nil then t[k] = v end
    end
end

function ns:InitDB()
    local fresh = (StashwiseDB == nil)
    StashwiseDB = StashwiseDB or {}
    local db = StashwiseDB
    db.version = db.version or 1
    db.chars = db.chars or {}
    db.partners = db.partners or {}
    db.asksIn = db.asksIn or {}
    db.itemNames = db.itemNames or {}
    db.protected = db.protected or {}
    db.vendorList = db.vendorList or {}
    db.vendorSkip = db.vendorSkip or {}
    db.settings = db.settings or {}
    applyDefaults(db.settings, DEFAULTS)
    db.persist = db.persist or {}
    db.window = db.window or {}
    self.db = db

    -- Restore the previous session's log so problems before a reload stay visible.
    if type(db.debugLog) == "table" then
        local k = 0
        for i = 1, #db.debugLog do
            local e = db.debugLog[i]
            if type(e) == "table" then
                k = k + 1
                table.insert(ns.log, k, { t = e.t, lvl = e.lvl, cat = e.cat, msg = e.msg, old = true })
            end
        end
    end

    -- Saved-data health check. One Forever add-on reported saved data
    -- not always surviving in this client, so we check it every login.
    local p = db.persist
    if fresh then
        self.persistStatus = "first run (nothing saved yet - normal on first install)"
        self:Info("saved", "First run: no saved data yet.")
    elseif p.lastSave then
        local ago = time() - p.lastSave
        self.persistStatus = string.format("OK - data from last session survived (saved %s ago, %d characters known)",
            ns.Ago(ago), ns.CountKeys(db.chars))
        self:Info("saved", "Saved data survived; last saved %s ago.", ns.Ago(ago))
    else
        self.persistStatus = "WARNING - saved data exists but the last-session marker is missing"
        self:Warn("saved", "Saved data present but last-session marker missing; the last logout may not have saved.")
    end
    p.loads = (p.loads or 0) + 1

end

function ns:SaveLog()
    local out = {}
    local start = math.max(1, #ns.log - 150)
    for i = start, #ns.log do
        local e = ns.log[i]
        out[#out + 1] = { t = e.t, lvl = e.lvl, cat = e.cat, msg = e.msg }
    end
    self.db.debugLog = out
end

function ns.CountKeys(t)
    local n = 0
    for _ in pairs(t or {}) do n = n + 1 end
    return n
end

function ns.Ago(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    if seconds < 90 then return seconds .. "s" end
    if seconds < 5400 then return math.floor(seconds / 60) .. "m" end
    if seconds < 129600 then return math.floor(seconds / 3600) .. "h" end
    return math.floor(seconds / 86400) .. "d"
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------
ns:On("ADDON_LOADED", "startup", function(_, name)
    if name ~= ADDON then return end
    ns:InitDB()
    ns:Info("startup", "Stashwise %s loaded.", ns.version)
    if ns.OnDBReady then
        for _, fn in ipairs(ns.OnDBReady) do ns.Try("startup", fn) end
    end
end)

ns:On("PLAYER_LOGOUT", "saved", function()
    if not ns.db then return end
    if ns.BeforeLogout then ns.Try("saved", ns.BeforeLogout) end
    ns.db.persist.lastSave = time()
    ns:SaveLog()
end)

-- Modules add startup work here instead of each listening for ADDON_LOADED.
ns.OnDBReady = {}
function ns:WhenReady(fn)
    if self.db then ns.Try("startup", fn) else table.insert(self.OnDBReady, fn) end
end

-- Open the window from the AddOns compartment (the button by the minimap).
function Stashwise_OnAddonCompartmentClick()
    if ns.ToggleWindow then ns.ToggleWindow() end
end

-- A fallback for anyone who likes typing. Nothing needs it.
SLASH_STASHWISE1 = "/stashwise"
SLASH_STASHWISE2 = "/sw"
SlashCmdList.STASHWISE = function(msg)
    msg = (msg or ""):lower()
    if msg == "debug" and ns.OpenTab then ns.OpenTab("debug") return end
    if ns.ToggleWindow then ns.ToggleWindow() end
end
