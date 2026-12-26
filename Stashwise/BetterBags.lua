-- Stashwise: working with BetterBags (optional).
-- BetterBags moves Blizzard's backpack, bank and (in its Next design) vendor windows under a frame that
-- never shows, so anything of ours sitting on them vanished too. This finds the BetterBags window that is
-- standing in, puts our buttons there instead, and stops its Auto Sell and Destroy from taking items you
-- told Stashwise to keep. Without BetterBags none of it runs and Blizzard's windows are used as before.
local _, ns = ...
local BB = {}
ns.BB = BB

-- The BetterBags add-on object, or nil.
function BB.Addon()
    if BB.addon then return BB.addon end
    local stub = rawget(_G, "LibStub")
    if not stub then return end
    local ok, a = pcall(function()
        local ace = stub("AceAddon-3.0", true)
        return ace and ace:GetAddon("BetterBags", true)
    end)
    if ok and type(a) == "table" then BB.addon = a end
    return BB.addon
end

local function Module(name)
    local a = BB.Addon()
    if not (a and a.GetModule) then return end
    local ok, m = pcall(a.GetModule, a, name, true)
    return ok and m or nil
end

local function FrameOf(window)
    local f = type(window) == "table" and window.frame
    return type(f) == "table" and f.GetTop and f or nil
end

-- Looked up every time: BetterBags can switch between its two designs without a reload.
function BB.Backpack() local a = BB.Addon(); return a and a.Bags and FrameOf(a.Bags.Backpack) end
function BB.Bank() local a = BB.Addon(); return a and a.Bags and FrameOf(a.Bags.Bank) end
function BB.Vendor() local a = BB.Addon(); return a and FrameOf(a.Vendor) end

function BB.Design()
    local m = Module("BagSystem")
    return m and m.active or "classic"
end

---------------------------------------------------------------------------
-- Placing: on top of the window like a tab, or beside its title when the
-- window reaches the top of the screen (BetterBags' full height panels).
---------------------------------------------------------------------------
local function RoomAbove(panel)
    local top = panel:GetTop()
    if not top then return true end
    local ratio = panel:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return UIParent:GetHeight() - top * ratio >= 24 * ratio
end

local function Where(panel)
    if RoomAbove(panel) then return "top" end
    local x, mid = panel:GetCenter(), UIParent:GetWidth() / 2
    local ratio = panel:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return (x and x * ratio > mid) and "left" or "right"
end

local function Settle(w, panel, corner, x)
    local where = Where(panel)
    if w.stashwisePlace == where and w.stashwisePanel == panel then return end
    w.stashwisePlace, w.stashwisePanel = where, panel
    w:ClearAllPoints()
    if where == "top" then
        w:SetPoint("BOTTOM" .. corner, panel, "TOP" .. corner, x, -2)
        return
    end
    -- Some themes stand a strip of icons beside the window: keep clear of it.
    local style = Module("NextStyle")
    local strip = BB.Design() == "next" and style and tonumber(style.RAIL_OUT) or 0
    if where == "left" then w:SetPoint("TOPRIGHT", panel, "TOPLEFT", -4 - strip, -8)
    else w:SetPoint("TOPLEFT", panel, "TOPRIGHT", 4 + strip, -8) end
end

function BB.Place(w, panel, corner, x)
    w:SetClampedToScreen(true)
    w.stashwisePlace = nil
    Settle(w, panel, corner, x)
    -- The window can be dragged, or grow, while it is open.
    local since = 0
    w:SetScript("OnUpdate", function(_, elapsed)
        since = since + elapsed
        if since < 0.5 then return end
        since = 0
        Settle(w, panel, corner, x)
    end)
end

function BB.Unplace(w)
    w:SetScript("OnUpdate", nil)
    w.stashwisePlace, w.stashwisePanel = nil, nil
end

---------------------------------------------------------------------------
-- Keep list: Auto Sell and Destroy ask BlockedReason about every item first.
---------------------------------------------------------------------------
local kept, keptAt
function BB.KeptReason(itemID)
    if not (itemID and ns.db) then return end
    local what = ns.NeededFor(itemID)
    if what then return "Stashwise is keeping it for: " .. what .. "." end
    if not ns.db.settings.junkGuard then return end
    if ns.db.protected[itemID] then return "Stashwise is keeping it." end
    local now = GetTime()
    if not kept or now - keptAt > 2 then kept, keptAt = ns.QuestItemSet(), now end
    if kept[itemID] then return "Stashwise: one of your characters' quests needs it." end
end

local function GuardSelling()
    local auto = Module("Automation")
    if BB.guarded or not auto then return end
    if type(auto.BlockedReason) ~= "function" then
        ns:Warn("betterbags", "This BetterBags version has no way to hold items back from Auto Sell.")
        return
    end
    local original = auto.BlockedReason
    auto.BlockedReason = function(self, data, action, ...)
        local reason = original(self, data, action, ...)
        if reason or action == "deposit" then return reason end   -- banking a kept item is fine
        return ns.Try("betterbags", BB.KeptReason, data and data.itemInfo and data.itemInfo.itemID)
    end
    BB.guarded = true
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------
local function Watch(frame)
    if not frame or frame.stashwiseHooked then return end
    frame.stashwiseHooked = true
    frame:HookScript("OnShow", function() ns.Try("bagtab", ns.UpdateBackpackButton) end)
    frame:HookScript("OnHide", function() C_Timer.After(0, function() ns.Try("bagtab", ns.UpdateBackpackButton) end) end)
    ns.backpackHooked = true
    if frame:IsShown() then ns.UpdateBackpackButton() end
end

local function Connect()
    local a = BB.Addon()
    if not a then return end
    Watch(BB.Backpack())
    GuardSelling()
    if BB.connected then return end
    BB.connected = true
    -- BetterBags calls this for each design's backpack as it is made.
    if a.WatchBackpackFrame then
        hooksecurefunc(a, "WatchBackpackFrame", function(_, frame) ns.Try("betterbags", Watch, frame) end)
    end
    ns:Info("betterbags", "BetterBags found: %s.", BB.Status())
end

function BB.Status()
    if not BB.Addon() then return "not installed (using Blizzard's bags)" end
    return string.format("%s design; backpack %s, bank %s, vendor %s, keep list %s", BB.Design(),
        BB.Backpack() and "found" or "NOT found", BB.Bank() and "found" or "Blizzard's",
        BB.Vendor() and "found" or "Blizzard's", BB.guarded and "guards Auto Sell" or "NOT connected")
end

ns:WhenReady(Connect)
ns:On("PLAYER_LOGIN", "betterbags", Connect)
