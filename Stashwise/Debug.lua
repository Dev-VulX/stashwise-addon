-- Stashwise: self-test and a copyable report, so problems can be found
-- from one in-game check instead of repeated reinstalls.
local _, ns = ...

local results = {}

local function check(label, ok, detail, optional)
    results[#results + 1] = { label = label, ok = ok and true or false, detail = detail, optional = optional }
end

local function has(path)
    local t = _G
    for part in path:gmatch("[^%.]+") do
        if type(t) ~= "table" then return false end
        t = t[part]
    end
    return t ~= nil
end

function ns.RunSelfTest()
    wipe(results)
    check("Saved data", ns.persistStatus and not ns.persistStatus:find("WARNING"), ns.persistStatus)
    check("Bag reading", has("C_Container.GetContainerItemInfo") and has("C_Container.GetContainerNumSlots"))
    local me = ns.db.chars[ns.meKey or ""]
    check("Bags read this session", me and me.lastBags ~= nil,
        me and me.bagSlots and (me.bagSlots .. " slots, " .. ns.CountKeys(me.bags) .. " kinds of items") or "not yet")
    local bankIDs = {}
    for id, n in pairs(ns.bankBagsSeen) do bankIDs[#bankIDs + 1] = id .. "(" .. n .. ")" end
    table.sort(bankIDs)
    check("Bank", me and me.lastBank ~= nil,
        (me and me.lastBank) and ("read " .. ns.Ago(time() - me.lastBank) .. " ago; containers " .. table.concat(bankIDs, " "))
        or "not read yet on this character - visit a banker once")
    do
        local gb = StashwiseAPI and StashwiseAPI.GuildBank and StashwiseAPI.GuildBank()
        check("Guild bank for Last Watch", true, gb and (gb.name .. ": " .. #gb.items .. " kinds of items, bank " ..
            (gb.bankRead and ("read " .. ns.Ago(time() - gb.bankRead) .. " ago") or "not read yet")) or "no guild bank character picked (Settings tab)", true)
    end
    check("Mail reading", has("GetInboxItem") and has("GetInboxNumItems"))
    check("Item names known", ns.CountKeys(ns.db.itemNames) > 0, ns.CountKeys(ns.db.itemNames) .. " names")
    check("Tooltip counts", ns.tooltipHook ~= nil, ns.tooltipHook or "no tooltip hook found")
    check("Quest log reading", ns.questAPI ~= nil or has("C_QuestLog.GetQuestObjectives"), ns.questAPI or "C_QuestLog (not run yet)")
    check("Quest log marks", ns.questLogHook ~= nil, ns.questLogHook or "quest log not found (pop-ups still work)", true)
    local profOK = has("C_TradeSkillUI.GetRecipeSchematic") or has("GetTradeSkillReagentInfo")
    check("Profession reading", profOK, has("C_TradeSkillUI.GetRecipeSchematic") and "modern recipe data" or
        (has("GetTradeSkillReagentInfo") and "classic trade skills" or "none found"))
    check("Craft panel", ns.craftAdapter ~= nil, ns.craftAdapter and ("attached to " .. ns.craftAdapter)
        or "open a profession window, then run this again", true)
    check("Auctions", ns.AU.ready, ns.AU.ready and ns:AuctionStatus() or ns.AU.status or "not started", not ns.AU.ready)
    check("Auctionator prices", ns.HasAuctionator(), ns.HasAuctionator() and "connected" or "not installed (optional)", true)
    check("BetterBags", not ns.BB.Addon() or (ns.BB.Backpack() ~= nil and ns.BB.guarded == true), ns.BB.Status(), not ns.BB.Addon())
    check("Faire and reputation items", not ns.neededErrorLogged, ns.NeededStatus(), not ns.neededErrorLogged)
    check("Backpack tab", ns.backpackHooked, ns.backpackAnchor and ("on " .. ns.backpackAnchor) or "opens with your bags", true)
    check("Bank full-stacks button", ns.bankButtonAnchor ~= nil, ns.bankButtonAnchor and ("on " .. ns.bankButtonAnchor)
        or "appears when you open your bank", true)
    local np = ns.CountKeys(ns.db.partners or {})
    check("Sharing", has("C_ChatInfo.SendAddonMessage"), np == 0 and "not sharing with anyone (optional)"
        or string.format("%d %s; sent %d, received %d, waits %d%s", np, ns.Plural(np, "partner", "partners"),
            ns.share.sent, ns.share.recv, ns.share.throttled,
            ns.share.lastError and (", last error: " .. ns.share.lastError) or ""), np == 0)
    check("Characters known", ns.CountKeys(ns.db.chars) > 0, ns.CountKeys(ns.db.chars) .. " characters")
    check("Errors this session", ns.errorCount == 0, ns.errorCount .. " errors")
    ns.selfTestTime = date and date("%H:%M:%S") or "?"
    local bad = 0
    for _, r in ipairs(results) do if not r.ok and not r.optional then bad = bad + 1 end end
    ns:Info("selftest", "Self-test: %d checks, %d problems.", #results, bad)
    return results
end

function ns.SelfTestText(colored)
    if #results == 0 then return colored and "|cffaaaaaaPress Run self-test.|r" or "Self-test not run." end
    local lines = {}
    for _, r in ipairs(results) do
        local mark
        if colored then
            mark = r.ok and "|cff7fff7fOK|r" or (r.optional and "|cffffb040--|r" or "|cffff5050NO|r")
        else
            mark = r.ok and "OK" or (r.optional and "--" or "NO")
        end
        lines[#lines + 1] = mark .. "  " .. r.label .. (r.detail and ((colored and "|cffaaaaaa: " or ": ") .. tostring(r.detail) .. (colored and "|r" or "")) or "")
    end
    return table.concat(lines, "\n")
end

function ns.BuildReport()
    if #results == 0 then ns.RunSelfTest() end
    local out = {}
    local v, build, _, iface = "?", "?", nil, "?"
    if GetBuildInfo then v, build, _, iface = GetBuildInfo() end
    out[#out + 1] = "Stashwise " .. ns.version .. " report"
    out[#out + 1] = string.format("Client %s (build %s, interface %s)", tostring(v), tostring(build), tostring(iface))
    out[#out + 1] = "Character: " .. tostring(ns.meKey)
    out[#out + 1] = ""
    out[#out + 1] = ns.SelfTestText(false)
    out[#out + 1] = ""
    out[#out + 1] = "Characters:"
    for key, c in pairs(ns.db.chars) do
        out[#out + 1] = string.format("  %s L%s %s bags:%d bank:%s mail:%d gear:%d quests:%d", key, tostring(c.level),
            tostring(c.classFile), ns.CountKeys(c.bags), c.lastBank and ns.CountKeys(c.bank) or "unseen",
            ns.CountKeys(c.mail), #(c.gear or {}), #(c.quests or {}))
    end
    for acc, p in pairs(ns.db.partners or {}) do
        out[#out + 1] = string.format("  shared: %s (%s) %d characters, synced %s", tostring(p.label), acc,
            ns.CountKeys(p.chars or {}), p.lastSync and (ns.Ago(time() - p.lastSync) .. " ago") or "never")
    end
    out[#out + 1] = ""
    ns:AuctionReport(out)
    out[#out + 1] = ""
    out[#out + 1] = "Recent log (newest last):"
    local start = math.max(1, #ns.log - 60)
    for i = start, #ns.log do
        local e = ns.log[i]
        out[#out + 1] = string.format("%s %s [%s] %s%s", e.t or "", e.lvl, e.cat, e.old and "(before reload) " or "", e.msg)
    end
    return table.concat(out, "\n")
end

local reportFrame
function ns.ShowReport()
    if not reportFrame then
        local f = CreateFrame("Frame", "StashwiseReport", UIParent, "BasicFrameTemplateWithInset")
        f:SetSize(620, 420)
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        local title = f.TitleText or f.title
        if title then title:SetText("Stashwise report - press Ctrl+C to copy") end
        local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 12, -32)
        scroll:SetPoint("BOTTOMRIGHT", -32, 12)
        local edit = CreateFrame("EditBox", nil, scroll)
        edit:SetMultiLine(true)
        edit:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
        edit:SetWidth(560)
        edit:SetAutoFocus(true)
        edit:SetScript("OnEscapePressed", function() f:Hide() end)
        scroll:SetScrollChild(edit)
        f.edit = edit
        if UISpecialFrames then table.insert(UISpecialFrames, "StashwiseReport") end
        reportFrame = f
    end
    reportFrame.edit:SetText(ns.BuildReport())
    reportFrame:Show()
    reportFrame.edit:SetFocus()
    reportFrame.edit:HighlightText()
end

-- Run once shortly after login so the Debug tab is already filled in.
ns:On("PLAYER_ENTERING_WORLD", "selftest", function(_, isLogin, isReload)
    if isLogin or isReload then
        C_Timer.After(8, function() ns.Try("selftest", ns.RunSelfTest) end)
    end
end)
