-- Stashwise: quest items. When a quest asks for items that you (in your
-- bank or mail) or another character already hold, say so, so you fetch
-- them instead of farming more.
local _, ns = ...

local function ParseObjective(text)
    if not text then return nil end
    local name, have, req = text:match("^(.-):%s*(%d+)%s*/%s*(%d+)%s*$")
    if not name then
        have, req, name = text:match("^%s*(%d+)%s*/%s*(%d+)%s+(.-)%s*$")
    end
    if name then
        name = name:gsub("^%s+", ""):gsub("%s+$", "")
        return name, tonumber(have), tonumber(req)
    end
end
ns.ParseObjective = ParseObjective

local function AddNeed(out, questID, title, text, objType, finished, have, req)
    if objType ~= "item" or finished then return end
    local name, h, r = ParseObjective(text)
    if not name then return end
    have, req = have or h, req or r
    if not req or (have or 0) >= req then return end
    out[#out + 1] = {
        questID = questID, title = title, name = name,
        itemID = ns:FindItemIDByName(name),
        have = have or 0, req = req,
    }
end

-- Read the current character's quest log into a list of item needs.
function ns:ReadQuestNeeds()
    local out = {}
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo and C_QuestLog.GetQuestObjectives then
        local n = C_QuestLog.GetNumQuestLogEntries() or 0
        for i = 1, n do
            local info = C_QuestLog.GetInfo(i)
            if info and not info.isHeader and info.questID and info.questID > 0 then
                local objs = C_QuestLog.GetQuestObjectives(info.questID) or {}
                for _, o in ipairs(objs) do
                    AddNeed(out, info.questID, info.title, o.text, o.type, o.finished, o.numFulfilled, o.numRequired)
                end
            end
        end
        self.questAPI = "C_QuestLog"
    elseif GetNumQuestLogEntries and GetQuestLogTitle and GetNumQuestLeaderBoards then
        local n = GetNumQuestLogEntries() or 0
        for i = 1, n do
            local title, _, _, isHeader, _, _, _, questID = GetQuestLogTitle(i)
            if title and not isHeader then
                for j = 1, (GetNumQuestLeaderBoards(i) or 0) do
                    local text, objType, finished = GetQuestLogLeaderBoard(j, i)
                    AddNeed(out, questID or i, title, text, objType, finished)
                end
            end
        end
        self.questAPI = "classic quest log"
    else
        self.questAPI = nil
    end
    return out
end

function ns:RefreshQuests()
    local me = self:Me()
    me.quests = self:ReadQuestNeeds()
    self:Changed("quests")
    return me.quests
end

-- For one need of `forKey`, where else can the items be found?
-- Returns a list of holders (excluding forKey's own bags), and the total.
function ns:SourcesFor(need, forKey)
    local itemID = need.itemID or self:FindItemIDByName(need.name)
    if not itemID then return {}, 0 end
    need.itemID = itemID
    local list, total = {}, 0
    for _, h in ipairs(self:Holders(itemID, false, true)) do
        local n = h.total
        local entry = h
        if h.key == forKey then
            n = h.bank + h.mail
            entry = { key = h.key, total = n, bags = 0, bank = h.bank, mail = h.mail, equip = 0 }
        end
        if n > 0 then
            list[#list + 1] = entry
            total = total + n
        end
    end
    return list, total
end

-- Everything the current character's quests need that is stored elsewhere.
function ns:MyQuestMatches()
    local me, key = self:Me()
    local out = {}
    for _, need in ipairs(me.quests or {}) do
        local sources, total = self:SourcesFor(need, key)
        if total > 0 then out[#out + 1] = { need = need, sources = sources, total = total } end
    end
    return out
end

-- Quest needs of other characters that the current character can fill.
function ns:OthersNeedFromMe()
    local _, myKey = self:Me()
    local out = {}
    for key, c in pairs(self.db.chars) do
        if key ~= myKey then
            for _, need in ipairs(c.quests or {}) do
                local id = need.itemID or self:FindItemIDByName(need.name)
                if id then
                    local _, _, _, by = self:Count(id, false)
                    local b = by[myKey]
                    local have = b and (b.total - (b.equip or 0)) or 0
                    if have > 0 then
                        out[#out + 1] = { forKey = key, need = need, itemID = id, have = have, mine = b }
                    end
                end
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Pop-up
---------------------------------------------------------------------------
local popup
local function BuildPopup()
    local f = CreateFrame("Frame", "StashwiseQuestPopup", UIParent, "BackdropTemplate")
    f:SetSize(400, 150)
    f:SetPoint("TOP", UIParent, "TOP", 0, -140)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14,
            insets = { left = 4, right = 4, top = 4, bottom = 4 } })
        f:SetBackdropBorderColor(0.85, 0.7, 0.3, 1)
    end
    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetSize(36, 36)
    icon:SetPoint("TOPLEFT", 14, -14)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_10")
    f.icon = icon
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -2)
    title:SetPoint("RIGHT", -14, 0)
    title:SetJustifyH("LEFT")
    f.title = title
    local body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    body:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", 0, -10)
    body:SetPoint("RIGHT", -16, 0)
    body:SetJustifyH("LEFT")
    body:SetJustifyV("TOP")
    body:SetSpacing(3)
    f.body = body
    local ok = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    ok:SetSize(100, 24)
    ok:SetPoint("BOTTOMRIGHT", -14, 12)
    ok:SetText("Got it")
    ok:SetScript("OnClick", function() f:Hide() end)
    local open = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    open:SetSize(130, 24)
    open:SetPoint("RIGHT", ok, "LEFT", -8, 0)
    open:SetText("Open Stashwise")
    open:SetScript("OnClick", function()
        f:Hide()
        if ns.OpenTab then ns.OpenTab("quests") end
    end)
    f:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "StashwiseQuestPopup") end
    return f
end

function ns:ShowPopup(titleText, lines)
    popup = popup or BuildPopup()
    popup.title:SetText(titleText)
    local shown = {}
    for i = 1, math.min(#lines, 7) do shown[i] = lines[i] end
    if #lines > 7 then shown[#shown + 1] = "|cffaaaaaa...and " .. (#lines - 7) .. " more in the Quests tab.|r" end
    popup.body:SetText(table.concat(shown, "\n"))
    popup:SetHeight(math.max(130, 96 + popup.body:GetStringHeight()))
    popup:Show()
    if PlaySound and SOUNDKIT then pcall(PlaySound, SOUNDKIT.UI_QUEST_ROLLING_FORWARD_01 or SOUNDKIT.IG_QUEST_LIST_OPEN or 875) end
end

local function SourceText(sources)
    local parts = {}
    for i, s in ipairs(sources) do
        if i > 3 then parts[#parts + 1] = "..."; break end
        local _, partner = ns:GetChar(s.key)
        local who = (s.key == ns.meKey) and "your own" or (ns:CharLabel(s.key, true) .. "'s")
        local place = (s.bank > 0 and "bank") or (s.mail > 0 and "mail") or "bags"
        parts[#parts + 1] = string.format("%s %s (%d)%s", who, place, s.total,
            partner and (" |cff7fb8ff[" .. (partner.label or "friend") .. "]|r") or "")
    end
    return table.concat(parts, ", ")
end

local function NeedLine(m)
    local need = m.need
    local still = need.req - need.have
    return string.format("|cffffd100%s|r needs |cffffffff%d %s|r. Found in %s.",
        need.title or "A quest", still, need.name, SourceText(m.sources))
end
ns.NeedLine = NeedLine

local function PopupMine(onlyQuestID)
    if not ns.db.settings.questPopup then return end
    local me = ns:Me()
    me.popupShown = me.popupShown or {}
    local lines = {}
    for _, m in ipairs(ns:MyQuestMatches()) do
        local tag = m.need.questID .. ":" .. (m.need.itemID or m.need.name)
        if (not onlyQuestID or m.need.questID == onlyQuestID) and not me.popupShown[tag] then
            me.popupShown[tag] = true
            lines[#lines + 1] = NeedLine(m)
        end
    end
    if #lines > 0 then
        ns:Info("quests", "Quest items found on your characters: %d.", #lines)
        ns:ShowPopup("Don't farm these, you already have them", lines)
    end
end

local function PopupOthers()
    if not ns.db.settings.questOthers then return end
    local me = ns:Me()
    me.othersShown = me.othersShown or {}
    local lines = {}
    for _, m in ipairs(ns:OthersNeedFromMe()) do
        local tag = m.forKey .. ":" .. m.need.questID .. ":" .. m.itemID
        if not me.othersShown[tag] then
            me.othersShown[tag] = true
            local still = m.need.req - m.need.have
            lines[#lines + 1] = string.format("%s's quest |cffffd100%s|r needs |cffffffff%d %s|r. You have %d.",
                ns:CharLabel(m.forKey), m.need.title or "?", still, m.need.name, m.have)
        end
    end
    if #lines > 0 then
        ns:ShowPopup("Your other characters need these", lines)
    end
end

ns:On("QUEST_ACCEPTED", "quests", function(_, a, b)
    local questID = b or a
    C_Timer.After(1, function()
        ns.Try("quests", function()
            ns:RefreshQuests()
            PopupMine(questID)
        end)
    end)
end)

ns:On("QUEST_LOG_UPDATE", "quests", function()
    ns:Debounce("questlog", 1.5, function() ns:RefreshQuests() end)
end)
ns:On("QUEST_REMOVED", "quests", function()
    ns:Debounce("questlog", 0.5, function() ns:RefreshQuests() end)
end)

ns:On("PLAYER_ENTERING_WORLD", "quests", function(_, isLogin)
    if not isLogin then return end
    C_Timer.After(6, function()
        ns.Try("quests", function()
            ns:RefreshQuests()
            PopupMine()
            C_Timer.After(1.5, function() ns.Try("quests", PopupOthers) end)
        end)
    end)
end)

---------------------------------------------------------------------------
-- A small bag mark next to quests in Blizzard's quest log.
---------------------------------------------------------------------------
local function MatchedQuestIDs()
    local set = {}
    for _, m in ipairs(ns:MyQuestMatches()) do set[m.need.questID] = m end
    return set
end

local function Mark(button, m)
    if not button then return end
    local mark = button.stashwiseMark
    if not mark then
        mark = CreateFrame("Frame", nil, button)
        mark:SetSize(14, 14)
        mark:SetPoint("RIGHT", button, "RIGHT", -4, 0)
        local t = mark:CreateTexture(nil, "OVERLAY")
        t:SetAllPoints()
        t:SetTexture("Interface\\Icons\\INV_Misc_Bag_10")
        mark:EnableMouse(true)
        mark:SetScript("OnEnter", function(self)
            if not self.match then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine("Stashwise")
            GameTooltip:AddLine(NeedLine(self.match), 1, 1, 1, true)
            GameTooltip:Show()
        end)
        mark:SetScript("OnLeave", function() GameTooltip:Hide() end)
        button.stashwiseMark = mark
    end
    mark.match = m
    mark:SetShown(m ~= nil)
end

local function UpdateModernLog()
    if not ns.db.settings.questLogMarks then return end
    local pool = QuestScrollFrame and QuestScrollFrame.titleFramePool
    if not pool or not pool.EnumerateActive then return end
    local set = MatchedQuestIDs()
    for button in pool:EnumerateActive() do
        Mark(button, button.questID and set[button.questID])
    end
end

local function UpdateClassicLog()
    if not ns.db.settings.questLogMarks then return end
    local set = MatchedQuestIDs()
    for i = 1, (QUESTS_DISPLAYED or 6) do
        local button = _G["QuestLogTitle" .. i]
        if button and button:IsShown() then
            local idx = button:GetID()
            local qid = idx and select(8, GetQuestLogTitle(idx))
            Mark(button, qid and set[qid])
        elseif button and button.stashwiseMark then
            button.stashwiseMark:Hide()
        end
    end
end

ns:WhenReady(function()
    ns.questLogHook = nil
    if hooksecurefunc then
        if QuestLogQuests_Update then
            hooksecurefunc("QuestLogQuests_Update", function() ns.Try("questlog", UpdateModernLog) end)
            ns.questLogHook = "QuestLogQuests_Update"
        end
        if QuestLog_Update then
            hooksecurefunc("QuestLog_Update", function() ns.Try("questlog", UpdateClassicLog) end)
            ns.questLogHook = (ns.questLogHook and ns.questLogHook .. " + " or "") .. "QuestLog_Update"
        end
    end
    if not ns.questLogHook then
        -- The quest log may load later; try again once the player is in the world.
        C_Timer.After(5, function()
            if not ns.questLogHook and hooksecurefunc and QuestLogQuests_Update then
                hooksecurefunc("QuestLogQuests_Update", function() ns.Try("questlog", UpdateModernLog) end)
                ns.questLogHook = "QuestLogQuests_Update (late)"
            end
            if not ns.questLogHook then
                ns:Warn("questlog", "Could not find the quest log to mark. Pop-ups and the Quests tab still work.")
            end
        end)
    end
end)
