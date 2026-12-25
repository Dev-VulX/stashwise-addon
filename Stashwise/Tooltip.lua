-- Stashwise: who-has-how-many lines on Blizzard's own item tooltips.
local _, ns = ...

local function AddLines(tooltip, itemID)
    if not ns.db or not ns.db.settings.tooltip or not itemID or ns:IsEveryday(itemID) then return end
    local holders = ns:Holders(itemID, true)
    if #holders == 0 then return end
    local me = ns.db.chars[ns.meKey or ""]
    local myRealm = me and me.realm
    local total, shown = 0, 0
    local mineLines, theirs = {}, {}
    for _, h in ipairs(holders) do
        local c, partner = ns:GetChar(h.key)
        if partner then
            local label = partner.label or "Friend"
            theirs[label] = theirs[label] or {}
            table.insert(theirs[label], h)
            total = total + h.total
        elseif not ns.db.settings.tooltipThisRealm or not myRealm or (c and c.realm == myRealm) then
            total = total + h.total
            mineLines[#mineLines + 1] = h
        end
    end
    if #mineLines == 0 and next(theirs) == nil then return end
    tooltip:AddLine(" ")
    for i, h in ipairs(mineLines) do
        shown = shown + 1
        if i <= 10 then
            tooltip:AddDoubleLine(ns:CharLabel(h.key) .. ": |cffffffff" .. h.total .. "|r",
                "|cffaaaaaa" .. ns:HolderText(h) .. "|r")
        end
    end
    for label, list in pairs(theirs) do
        tooltip:AddLine("|cff7fb8ff" .. label .. "'s characters|r")
        for i, h in ipairs(list) do
            shown = shown + 1
            if i <= 5 then
                tooltip:AddDoubleLine("  " .. ns:CharLabel(h.key, true) .. ": |cffffffff" .. h.total .. "|r",
                    "|cffaaaaaa" .. ns:HolderText(h) .. "|r")
            end
        end
        if #list > 5 then tooltip:AddLine("|cffaaaaaa  ... and " .. (#list - 5) .. " more|r") end
    end
    if #mineLines > 10 then tooltip:AddLine("|cffaaaaaa... and " .. (#mineLines - 10) .. " more of yours|r") end
    if shown > 1 then
        tooltip:AddDoubleLine("|cff7fb8ffStashwise total|r", "|cffffffff" .. total .. "|r")
    end
    if ns.db.protected[itemID] then
        tooltip:AddLine("|cff7fb8ffKept by Stashwise|r |cffaaaaaa(warned before selling)|r")
    end
    tooltip:Show()
end

local function SafeAdd(tooltip, itemID)
    local ok, err = pcall(AddLines, tooltip, itemID)
    if ok and itemID and ns.db and ns.db.settings.auctionTips then
        ok, err = pcall(function()
            local lines = ns:AuctionTipLines(itemID)
            for _, l in ipairs(lines) do tooltip:AddDoubleLine(l[1], l[2], 1, 1, 1, 1, 1, 1) end
            if #lines > 0 then tooltip:Show() end
        end)
    end
    if ok and itemID and ns.AddRecipeTooltip then ok, err = pcall(ns.AddRecipeTooltip, ns, tooltip, itemID) end
    if not ok and not ns.tooltipErrorLogged then
        ns.tooltipErrorLogged = true
        ns:Error("tooltip", "%s", tostring(err))
    end
end

ns:WhenReady(function()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
            if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
            local id = data and data.id
            if type(id) == "number" then SafeAdd(tooltip, id) end
        end)
        ns.tooltipHook = "TooltipDataProcessor"
    elseif GameTooltip and GameTooltip.HookScript then
        local function onItem(tt)
            local _, link = tt:GetItem()
            SafeAdd(tt, ns.ItemIDFromLink(link))
        end
        GameTooltip:HookScript("OnTooltipSetItem", onItem)
        if ItemRefTooltip then ItemRefTooltip:HookScript("OnTooltipSetItem", onItem) end
        ns.tooltipHook = "OnTooltipSetItem"
    else
        ns.tooltipHook = nil
        ns:Warn("tooltip", "No way to add tooltip lines in this client.")
    end
    if ns.tooltipHook then ns:Debug("tooltip", "Tooltip counts attached via %s.", ns.tooltipHook) end
end)
