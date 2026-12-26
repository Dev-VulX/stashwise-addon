-- Stashwise: junk guard. The game's own Sell All Junk button sells every
-- grey item. Add-ons can't change what it sells, so when you open a vendor
-- Stashwise warns you about grey items you have chosen to keep, or that one
-- of your characters' quests needs, before you press it.
local _, ns = ...

function ns:ToggleProtected(itemID)
    if not itemID then return end
    if self.db.protected[itemID] then
        self.db.protected[itemID] = nil
        self:Info("junk", "No longer keeping %s.", self:ItemName(itemID))
    else
        self.db.protected[itemID] = true
        self:Info("junk", "Keeping %s (warned before selling).", self:ItemName(itemID))
    end
    self:Changed("protected")
end

local function QuestItemSet()
    local set = {}
    for _, c in pairs(ns.db.chars) do
        for _, need in ipairs(c.quests or {}) do
            local id = need.itemID or ns:FindItemIDByName(need.name)
            if id then set[id] = true end
        end
    end
    return set
end
ns.QuestItemSet = QuestItemSet

-- What the Darkmoon Faire takes, and what a reputation you're working on takes. Last Watch has the list
-- (LastWatchAPI.Keep), so there is only one to keep right. Returns what it's for, or nil.
function ns.NeededFor(itemID)
    if not (itemID and ns.db and ns.db.settings.keepNeeded) then return end
    local api = rawget(_G, "LastWatchAPI")
    if type(api) ~= "table" or type(api.Keep) ~= "function" then return end
    local ok, keep, what = pcall(api.Keep, itemID)
    if not ok then
        if not ns.neededErrorLogged then
            ns.neededErrorLogged = true
            ns:Error("needed", "Last Watch couldn't say what to keep: %s", tostring(keep))
        end
        return
    end
    return keep and (type(what) == "string" and what or "Last Watch") or nil
end

-- For the checkup and the report.
function ns.NeededStatus()
    if not ns.db.settings.keepNeeded then return "switched off (Settings tab)" end
    local api = rawget(_G, "LastWatchAPI")
    if type(api) ~= "table" or type(api.Keep) ~= "function" then return "needs Last Watch 1.30 or newer" end
    local n, seen = 0, {}
    for _, bag in ipairs(ns.BagIDs()) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local id = info and info.itemID
            if id and not seen[id] then
                seen[id] = true
                if ns.NeededFor(id) then n = n + 1 end
            end
        end
    end
    return "connected to Last Watch; keeping " .. n .. ns.Plural(n, " kind of item", " kinds of items") .. " in your bags"
end

function ns:KeptGreysInBags()
    local out, seen = {}, {}
    if not (C_Container and C_Container.GetContainerItemInfo) then return out end
    local quests = QuestItemSet()
    local guard = self.db.settings.junkGuard
    for _, bag in ipairs(ns.BagIDs()) do
        local n = C_Container.GetContainerNumSlots(bag) or 0
        for slot = 1, n do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID and info.quality == 0 and not seen[info.itemID] then
                local why = guard and ((self.db.protected[info.itemID] and "kept") or (quests[info.itemID] and "quest"))
                    or ns.NeededFor(info.itemID)
                if why then
                    seen[info.itemID] = true
                    out[#out + 1] = { id = info.itemID, link = info.hyperlink, why = why }
                end
            end
        end
    end
    return out
end

local bar
local function BuildBar(parent)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    f:SetHeight(44)
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        f:SetBackdropBorderColor(1, 0.4, 0.3, 1)
    end
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.text:SetPoint("TOPLEFT", 10, -8)
    f.text:SetPoint("RIGHT", -10, 0)
    f.text:SetJustifyH("LEFT")
    f.text:SetSpacing(2)
    return f
end

-- Under Blizzard's vendor window. BetterBags' vendor can be as tall as the screen, so there it goes at
-- the top middle, clear of the vendor on one side and your bags on the other.
local function PlaceBar(f, parent, better)
    f:SetParent(parent)
    f:ClearAllPoints()
    if better then
        f:SetFrameStrata("HIGH")
        f:SetWidth(360)
        f:SetPoint("TOP", UIParent, "TOP", 0, -120)
    else
        f:SetPoint("TOPLEFT", parent, "BOTTOMLEFT", 0, -2)
        f:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", 0, -2)
    end
end

ns:On("MERCHANT_SHOW", "junk", function()
    if not (ns.db.settings.junkGuard or ns.db.settings.keepNeeded or ns.db.settings.vendorRemind) or not MerchantFrame then return end
    C_Timer.After(0.2, function()
        ns.Try("junk", function()
            local list = ns:KeptGreysInBags()
            local sell = ns.db.settings.vendorRemind and ns:VendorListInBags() or {}
            if #list == 0 and #sell == 0 then
                if bar then bar:Hide() end
                return
            end
            local vendor = ns.BB.Vendor()
            if vendor and not vendor:IsShown() then vendor = nil end
            bar = bar or BuildBar(vendor or MerchantFrame)
            PlaceBar(bar, vendor or MerchantFrame, vendor ~= nil)
            local names = {}
            for i, e in ipairs(list) do
                if i > 4 then names[#names + 1] = "..."; break end
                names[#names + 1] = (e.link or ns:ItemName(e.id)) .. (e.why ~= "kept" and " (" .. e.why .. ")" or "")
            end
            local lines = {}
            if #list > 0 then
                lines[1] = "|cffff7060Stashwise:|r Sell All Junk would also sell " .. table.concat(names, ", ")
                    .. ". Bank or move them first if you want to keep them."
            end
            if #sell > 0 then
                local what = {}
                for i, e in ipairs(sell) do
                    if i > 6 then what[#what + 1] = "and " .. (#sell - 6) .. " more"; break end
                    what[#what + 1] = (e.link or ns:ItemName(e.id)) .. (e.n > 1 and (" x" .. e.n) or "")
                end
                lines[#lines + 1] = "|cff7fb8ffOn your vendor list, sell these here:|r " .. table.concat(what, ", ") .. "."
            end
            bar.text:SetText(table.concat(lines, "\n"))
            bar:SetHeight(bar.text:GetStringHeight() + 18)
            bar:Show()
            ns:Info("junk", "At a vendor: %d kept grey items, %d on the vendor list.", #list, #sell)
        end)
    end)
end)

ns:On("MERCHANT_CLOSED", "junk", function() if bar then bar:Hide() end end)
