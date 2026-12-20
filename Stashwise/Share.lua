-- Stashwise: share inventories with another player who runs Stashwise.
-- Both of you have to agree. While you're both online, Stashwise sends
-- what changed over the game's hidden add-on channel (whispers you never
-- see). Their last copy is kept, so you still see it after they log off.
local _, ns = ...

local PREFIX = "Stashwise"
local CHUNK = 200          -- data bytes per message (the game allows 255)
local MAX_PARTS = 300      -- refuse anything bigger than this from anyone

ns.share = { sent = 0, recv = 0, throttled = 0, lastError = nil, greeted = {}, incoming = {}, pendingPair = {} }
local S = ns.share

---------------------------------------------------------------------------
-- Identity
---------------------------------------------------------------------------
local function MyAccount()
    local db = ns.db
    if not db.accountId then
        db.accountId = string.format("%x%x", time() % 0xfffffff, math.random(0x1000, 0xffff))
    end
    if not db.shareLabel or db.shareLabel == "" then
        db.shareLabel = (ns:Me()).name or "?"
    end
    return db.accountId, db.shareLabel
end

local function Short(name)
    if not name then return nil end
    if Ambiguate then return Ambiguate(name, "short") end
    return (name:match("^[^-]+"))
end

local function Clean(s)
    return (tostring(s or ""):gsub("[:;,|\n\r]", " "))
end

function ns.IsPartnerKey(key) return type(key) == "string" and key:sub(1, 2) == "P:" end

-- A character's record, whether it's yours or a partner's.
function ns:GetChar(key)
    if self.IsPartnerKey(key) then
        local pc = self.partnerChars and self.partnerChars[key]
        return pc and pc.c, pc and pc.p
    end
    return self.db.chars[key]
end

function ns:Partners() return self.db.partners or {} end

---------------------------------------------------------------------------
-- Sending (queued, so the game's message limit is never hit)
---------------------------------------------------------------------------
local queue, sending = {}, false

local whispered = {}   -- lower-case name -> time Stashwise last sent them a hidden whisper

local function RawSend(msg, target)
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return false, "no add-on messages" end
    local channel = (target == "GUILD") and "GUILD" or "WHISPER"
    if channel == "WHISPER" and target then whispered[tostring(target):lower()] = GetTime() end
    local ok, res = pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, channel, channel == "WHISPER" and target or nil)
    if not ok then return false, tostring(res) end
    local R = Enum and Enum.SendAddonMessageResult
    if type(res) == "number" and R then
        if res == R.Success then return true end
        if res == R.AddonMessageThrottle or res == R.ChannelThrottle or res == R.GeneralError then return false, "throttle" end
        return false, "result " .. res
    end
    if res == false then return false, "refused" end
    return true
end

local function Pump()
    if #queue == 0 then sending = false return end
    sending = true
    local m = queue[1]
    local ok, err = RawSend(m.msg, m.to)
    if ok then
        table.remove(queue, 1)
        S.sent = S.sent + 1
        C_Timer.After(0.15, function() ns.Try("share", Pump) end)
    elseif err == "throttle" then
        S.throttled = S.throttled + 1
        C_Timer.After(1.2, function() ns.Try("share", Pump) end)
    else
        table.remove(queue, 1)
        S.lastError = err
        ns:Warn("share", "Couldn't send to %s: %s", tostring(m.to), tostring(err))
        C_Timer.After(0.15, function() ns.Try("share", Pump) end)
    end
end

function ns.ShareQueueSize() return #queue end   -- for the add-on checkup

local function Send(msg, to)
    if not to then return end
    queue[#queue + 1] = { msg = msg, to = to }
    if not sending then Pump() end
end

-- When the game says someone isn't online and Stashwise is what just whispered them:
-- drop anything else queued for them and keep the error line out of chat.
local notFound
if type(ERR_CHAT_PLAYER_NOT_FOUND_S) == "string" then
    notFound = "^" .. ERR_CHAT_PLAYER_NOT_FOUND_S:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1"):gsub("%%%%s", "(.+)") .. "$"
end
local function Unreachable(text)
    if not notFound or type(text) ~= "string" then return nil end
    local name = text:match(notFound)
    if not name then return nil end
    local low = Short(name):lower()
    local t = whispered[low]
    if not t or GetTime() - t > 15 then return nil end   -- not ours: leave the line alone
    local dropped = 0
    for i = #queue, 1, -1 do
        local to = queue[i].to
        if to and to ~= "GUILD" and tostring(to):lower() == low then table.remove(queue, i); dropped = dropped + 1 end
    end
    return name, dropped
end
if ChatFrame_AddMessageEventFilter then
    ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", function(_, _, text)
        local ok, name, dropped = pcall(Unreachable, text)
        if ok and name then
            ns:Debug("share", "%s isn't reachable; hid the game's message and dropped %d queued", name, dropped or 0)
            return true
        end
    end)
end

---------------------------------------------------------------------------
-- Packing a character
---------------------------------------------------------------------------
local function PackCounts(t)
    local parts = {}
    for id, n in pairs(t or {}) do parts[#parts + 1] = id .. ":" .. n end
    return table.concat(parts, ",")
end

local function MailOf(c)
    local m = {}
    for id, n in pairs(c.mail or {}) do m[id] = (m[id] or 0) + n end
    for id, n in pairs(c.mailSent or {}) do m[id] = (m[id] or 0) + n end
    return m
end

local function PackChar(c)
    local eq = {}
    for _, link in pairs(c.equipped or {}) do
        local id = ns.ItemIDFromLink(link)
        if id then eq[#eq + 1] = id end
    end
    local raw = table.concat({
        "H," .. Clean(c.name) .. "," .. Clean(c.classFile) .. "," .. (c.level or 0) .. "," .. (c.lastSeen or 0)
            .. "," .. (c.lastBank or 0) .. "," .. math.floor(c.gold or 0),
        "B," .. PackCounts(c.bags), "K," .. PackCounts(c.bank), "M," .. PackCounts(MailOf(c)),
        "E," .. table.concat(eq, ","),
    }, ";")
    local E = C_EncodingUtil
    if E and E.CompressString and E.EncodeBase64 then
        local ok, z = pcall(function() return E.EncodeBase64(E.CompressString(raw)) end)
        if ok and z and #z < #raw then return "z" .. z end
    end
    return "r" .. raw
end

local function UnpackChar(data)
    local kind, body = data:sub(1, 1), data:sub(2)
    if kind == "z" then
        local E = C_EncodingUtil
        if not (E and E.DecodeBase64 and E.DecompressString) then return nil, "can't decompress" end
        local ok, raw = pcall(function() return E.DecompressString(E.DecodeBase64(body)) end)
        if not ok or type(raw) ~= "string" then return nil, "bad compressed data" end
        body = raw
    elseif kind ~= "r" then
        return nil, "unknown format"
    end
    local c = { bags = {}, bank = {}, mail = {}, equippedIDs = {} }
    for section in body:gmatch("[^;]+") do
        local tag, rest = section:sub(1, 1), section:sub(3)
        if tag == "H" then
            local f = {}
            for v in (rest .. ","):gmatch("([^,]*),") do f[#f + 1] = v end
            c.name, c.classFile = f[1], f[2]
            c.level, c.lastSeen, c.lastBank, c.gold = tonumber(f[3]), tonumber(f[4]), tonumber(f[5]), tonumber(f[6])
            if c.lastBank == 0 then c.lastBank = nil end
        elseif tag == "E" then
            for id in rest:gmatch("(%d+)") do c.equippedIDs[#c.equippedIDs + 1] = tonumber(id) end
        else
            local into = (tag == "B" and c.bags) or (tag == "K" and c.bank) or (tag == "M" and c.mail)
            if into then
                for id, n in rest:gmatch("(%d+):(%d+)") do into[tonumber(id)] = tonumber(n) end
            end
        end
    end
    if not c.name or c.name == "" then return nil, "no name" end
    return c
end

---------------------------------------------------------------------------
-- Who is online
---------------------------------------------------------------------------
local function OnlineNames()
    local on = {}
    if IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo then
        for i = 1, (GetNumGuildMembers() or 0) do
            local name, _, _, _, _, _, _, _, online = GetGuildRosterInfo(i)
            if name and online then on[Short(name):lower()] = Short(name) end
        end
    end
    if C_FriendList and C_FriendList.GetNumFriends and C_FriendList.GetFriendInfoByIndex then
        for i = 1, (C_FriendList.GetNumFriends() or 0) do
            local f = C_FriendList.GetFriendInfoByIndex(i)
            if f and f.connected and f.name then on[Short(f.name):lower()] = Short(f.name) end
        end
    end
    if BNGetNumFriends and C_BattleNet and C_BattleNet.GetFriendAccountInfo then
        for i = 1, (BNGetNumFriends() or 0) do
            local a = C_BattleNet.GetFriendAccountInfo(i)
            local g = a and a.gameAccountInfo
            if g and g.isOnline and g.characterName and (g.clientProgram == "WoW" or g.clientProgram == (BNET_CLIENT_WOW or "WoW")) then
                on[g.characterName:lower()] = g.characterName
            end
        end
    end
    return on
end

-- The character a partner is playing right now, or nil.
function ns:PartnerOnline(p)
    if p.onlineAs and p.lastMsg and time() - p.lastMsg < 300 then return p.onlineAs end
    local on = OnlineNames()
    for name in pairs(p.names or {}) do
        local hit = on[name:lower()]
        if hit then return hit end
    end
end

---------------------------------------------------------------------------
-- Talking to a partner
---------------------------------------------------------------------------
local function MyNames()
    local names = {}
    local len = 0
    for _, c in pairs(ns.db.chars) do
        if c.name and len + #c.name < 180 then
            names[#names + 1] = c.name
            len = len + #c.name + 1
        end
    end
    return table.concat(names, ",")
end

local function SendHello(to)
    local acc, label = MyAccount()
    Send("HI:" .. acc .. ":" .. Clean(label) .. ":" .. MyNames(), to)
end

local function SendSummary(to)
    local acc = MyAccount()
    local parts = {}
    for key, c in pairs(ns.db.chars) do parts[#parts + 1] = key .. "=" .. (c.ver or 0) end
    -- split long summaries; the last one carries "!" so the other side knows it's complete
    local line, lines = "", {}
    for _, p in ipairs(parts) do
        if #line + #p + 1 > 200 then lines[#lines + 1] = line; line = "" end
        line = (line == "" and p) or (line .. "," .. p)
    end
    lines[#lines + 1] = line
    for i, l in ipairs(lines) do
        Send("SM" .. (i == #lines and "!" or "+") .. ":" .. acc .. ":" .. l, to)
    end
end

local function SendChar(key, to)
    local c = ns.db.chars[key]
    if not c then return end
    local data = PackChar(c)
    local total = math.ceil(#data / CHUNK)
    for i = 1, total do
        Send("D" .. i .. "/" .. total .. ":" .. (c.ver or 0) .. ":" .. key .. ":" .. data:sub((i - 1) * CHUNK + 1, i * CHUNK), to)
    end
    ns:Debug("share", "Sending %s (%d parts) to %s.", key, total, to)
end

function ns:SyncPartner(acc, force)
    local p = self:Partners()[acc]
    if not p then return false end
    local who = self:PartnerOnline(p)
    if not who and force then who = p.lastOnline end
    if not who then return false end
    SendHello(who)
    SendSummary(who)
    S.greeted[acc] = true
    -- requests made while they were away
    if p.asksOut and #p.asksOut > 0 then
        for _, m in ipairs(p.asksOut) do Send(m, who) end
        p.asksOut = nil
    end
    return true, who
end

local function SyncAll()
    for acc in pairs(ns:Partners()) do ns.Try("share", ns.SyncPartner, ns, acc) end
end

---------------------------------------------------------------------------
-- Pairing
---------------------------------------------------------------------------
function ns:RequestShare(name)
    name = name and name:gsub("^%s+", ""):gsub("%s+$", "")
    if not name or name == "" then return false, "Type the name of a character they're playing right now." end
    if name:lower() == ((UnitName("player")) or ""):lower() then return false, "That's you." end
    local acc, label = MyAccount()
    S.pendingPair[name:lower()] = time()
    Send("PQ:" .. acc .. ":" .. Clean(label) .. ":" .. MyNames(), name)
    self:Info("share", "Asked %s to share.", name)
    return true
end

function ns:StopSharing(acc)
    local p = self:Partners()[acc]
    if not p then return end
    local who = self:PartnerOnline(p)
    if who then Send("UN:" .. MyAccount(), who) end
    self.db.partners[acc] = nil
    self:Info("share", "Stopped sharing with %s.", p.label or acc)
    self:Changed("share")
end

local confirm
local function Confirm(title, text, onYes, onNo)
    if not confirm then
        local f = CreateFrame("Frame", "StashwiseShareConfirm", UIParent, "BackdropTemplate")
        f:SetSize(380, 150)
        f:SetPoint("TOP", UIParent, "TOP", 0, -180)
        f:SetFrameStrata("DIALOG")
        f:EnableMouse(true)
        if f.SetBackdrop then
            f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14,
                insets = { left = 4, right = 4, top = 4, bottom = 4 } })
            f:SetBackdropBorderColor(0.85, 0.7, 0.3, 1)
        end
        f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        f.title:SetPoint("TOP", 0, -16)
        f.body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        f.body:SetPoint("TOPLEFT", 18, -44)
        f.body:SetPoint("RIGHT", -18, 0)
        f.body:SetSpacing(3)
        f.yes = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        f.yes:SetSize(130, 24); f.yes:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -6, 14)
        f.no = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        f.no:SetSize(130, 24); f.no:SetPoint("BOTTOMLEFT", f, "BOTTOM", 6, 14)
        f:Hide()
        confirm = f
    end
    confirm.title:SetText(title)
    confirm.body:SetText(text)
    confirm:SetHeight(math.max(140, 90 + confirm.body:GetStringHeight()))
    confirm.yes:SetText("Share")
    confirm.no:SetText("No thanks")
    confirm.yes:SetScript("OnClick", function() confirm:Hide(); ns.Try("share", onYes) end)
    confirm.no:SetScript("OnClick", function() confirm:Hide(); if onNo then ns.Try("share", onNo) end end)
    confirm:Show()
    if PlaySound and SOUNDKIT then pcall(PlaySound, SOUNDKIT.READY_CHECK or 8960) end
end

local function AddPartner(acc, label, sender, names)
    local db = ns.db
    db.partners = db.partners or {}
    local p = db.partners[acc] or { chars = {}, names = {} }
    p.label = (label and label ~= "") and label or Short(sender)
    p.names = p.names or {}
    p.names[Short(sender)] = true
    for n in (names or ""):gmatch("[^,]+") do p.names[n] = true end
    p.onlineAs, p.lastOnline, p.lastMsg = Short(sender), Short(sender), time()
    db.partners[acc] = p
    return p
end

---------------------------------------------------------------------------
-- Asking for items
---------------------------------------------------------------------------
-- The partner (account id) holding the most of itemID, and how many they have.
function ns:PartnerHolding(itemID)
    local best, bestN = nil, 0
    local _, _, _, by = self:Count(itemID, false)
    local per = {}
    for key, b in pairs(by) do
        if self.IsPartnerKey(key) then
            local acc = key:match("^P:([^:]+):")
            per[acc] = (per[acc] or 0) + b.total - (b.equip or 0)
        end
    end
    for acc, n in pairs(per) do if n > bestN then best, bestN = acc, n end end
    return best, bestN
end

function ns:AskPartner(acc, itemID, qty, forWhat)
    local p = self:Partners()[acc]
    if not p or not itemID then return end
    local msg = "AK:" .. MyAccount() .. ":" .. itemID .. ":" .. (qty or 0) .. ":" .. Clean(UnitName("player")) .. ":" .. Clean(forWhat or "")
    local who = self:PartnerOnline(p)
    local name = self:ItemName(itemID)
    if who then
        Send(msg, who)
        print("|cff7fb8ffStashwise|r Asked " .. (p.label or who) .. " for " .. ((qty and qty > 0) and (qty .. " ") or "") .. name .. ".")
    else
        p.asksOut = p.asksOut or {}
        table.insert(p.asksOut, msg)
        while #p.asksOut > 20 do table.remove(p.asksOut, 1) end
        print("|cff7fb8ffStashwise|r " .. (p.label or "They") .. " isn't online right now. Your request for " .. name .. " will reach them when they are.")
    end
    self:Info("share", "Asked %s for %s x%s.", p.label or acc, name, tostring(qty))
end

local function ShowAsk(p, itemID, qty, fromChar, forWhat)
    ns.db.asksIn = ns.db.asksIn or {}
    table.insert(ns.db.asksIn, 1, { acc = p and p.acc, from = p and p.label or fromChar, char = fromChar, id = itemID,
        qty = qty, why = forWhat, t = time() })
    while #ns.db.asksIn > 30 do table.remove(ns.db.asksIn) end
    local name = ns:ItemName(itemID)
    local lines = {}
    lines[1] = string.format("|cffffd100%s|r (on %s) would like %s|cffffffff%s|r%s.", p and p.label or fromChar, fromChar,
        (qty and qty > 0) and (qty .. " ") or "", name, (forWhat and forWhat ~= "") and (" for " .. forWhat) or "")
    local holders = {}
    for _, h in ipairs(ns:Holders(itemID, false)) do
        if not ns.IsPartnerKey(h.key) then
            holders[#holders + 1] = ns:CharLabel(h.key) .. " (" .. ns:HolderText(h) .. ")"
        end
    end
    lines[2] = #holders > 0 and ("You have it on " .. table.concat(holders, ", ") .. ".") or "|cffaaaaaaStashwise doesn't see any on your characters.|r"
    if ns.ShowPopup then ns:ShowPopup("A request from " .. (p and p.label or fromChar), lines) end
    ns:Changed("asks")
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------
local function PartnerBySender(sender)
    local s = Short(sender)
    if not s then return nil end
    s = s:lower()
    for acc, p in pairs(ns:Partners()) do
        for n in pairs(p.names or {}) do
            if n:lower() == s then return p, acc end
        end
    end
end

local handlers = {}

handlers.PQ = function(sender, acc, label, names)
    if not acc then return end
    local known = ns:Partners()[acc]
    if known then
        -- 0.5.0: an ID alone isn't proof. Anyone in the guild can hear a sharing ID, so a request
        -- carrying a partner's ID is only taken without asking when it comes from a character
        -- already known to be theirs. A new character name gets the question first.
        local me = (Short(sender) or ""):lower()
        local isTheirs = false
        for n in pairs(known.names or {}) do if n:lower() == me then isTheirs = true end end
        if isTheirs then
            AddPartner(acc, label, sender, nil)
            Send("PA:" .. MyAccount() .. ":" .. Clean(ns.db.shareLabel) .. ":" .. MyNames(), Short(sender))
            return
        end
        ns:Info("share", "%s asked to join your share with %s; asking you first.", Short(sender) or "?", known.label or acc)
        Confirm("New character for " .. (known.label or "a partner") .. "?",
            string.format("|cffffd100%s|r says it belongs to |cffffd100%s|r, who you already share with. Only say yes if you know it's really them. If not, they'd see your bags, bank, mail and gold.",
                Short(sender), known.label or "your partner"),
            function()
                AddPartner(acc, label, sender, nil)
                Send("PA:" .. MyAccount() .. ":" .. Clean(ns.db.shareLabel) .. ":" .. MyNames(), Short(sender))
                C_Timer.After(1, function() ns:SyncPartner(acc) end)
                ns:Info("share", "Added %s to %s.", Short(sender), known.label or acc)
                ns:Changed("share")
            end,
            function() Send("PN:" .. MyAccount(), Short(sender)) end)
        return
    end
    Confirm("Share Stashwise?",
        string.format("|cffffd100%s|r (on %s) wants to share inventories with you. You'd each see the other's bags, bank and mail, and could ask each other for items.",
            label ~= "" and label or Short(sender), Short(sender)),
        function()
            local myAcc, myLabel = MyAccount()
            AddPartner(acc, label, sender, names)
            Send("PA:" .. myAcc .. ":" .. Clean(myLabel) .. ":" .. MyNames(), Short(sender))
            C_Timer.After(1, function() ns:SyncPartner(acc) end)
            ns:Info("share", "Now sharing with %s.", label)
            ns:Changed("share")
        end,
        function() Send("PN:" .. MyAccount(), Short(sender)) end)
end

handlers.PA = function(sender, acc, label, names)
    local key = (Short(sender) or ""):lower()
    local asked = S.pendingPair[key]
    if not asked or time() - asked > 300 then
        -- Nobody asked: only an existing partner's own character may send this (0.5.0).
        local p = ns:Partners()[acc]
        if not p then return end
        local mine = false
        for n in pairs(p.names or {}) do if n:lower() == key then mine = true end end
        if not mine then
            ns:Debug("share", "Ignored a 'yes, let's share' from %s that nobody asked for.", Short(sender) or "?")
            return
        end
        names = nil -- don't take new names from an answer nobody asked for
    end
    S.pendingPair[key] = nil
    AddPartner(acc, label, sender, names)
    print("|cff7fb8ffStashwise|r Now sharing with " .. (label ~= "" and label or Short(sender)) .. ".")
    ns:Info("share", "Now sharing with %s.", label)
    ns:SyncPartner(acc)
    ns:Changed("share")
end

handlers.PN = function(sender)
    local key = (Short(sender) or ""):lower()
    if S.pendingPair[key] then
        S.pendingPair[key] = nil
        print("|cff7fb8ffStashwise|r " .. Short(sender) .. " said no thanks to sharing.")
    end
end

-- Everything below only from people you share with
handlers.UN = function(sender, acc, p)
    ns.db.partners[acc] = nil
    print("|cff7fb8ffStashwise|r " .. (p.label or Short(sender)) .. " stopped sharing.")
    ns:Changed("share")
end

handlers.HI = function(sender, acc, p, label, names)
    p.label = (label and label ~= "") and label or p.label
    for n in (names or ""):gmatch("[^,]+") do p.names[n] = true end
    -- deliver requests made while they were away
    if p.asksOut and #p.asksOut > 0 then
        for _, m in ipairs(p.asksOut) do Send(m, Short(sender)) end
        p.asksOut = nil
    end
    -- they just logged in or reloaded: make sure they have our latest
    if not S.greeted[acc] then
        S.greeted[acc] = true
        SendHello(Short(sender))
    end
    SendSummary(Short(sender))
end

handlers.SM = function(sender, acc, p, list, complete)
    p.seen = p.seen or {}
    for key, ver in list:gmatch("([^,=]+)=(%d+)") do
        p.seen[key] = true
        local have = p.chars[key]
        p.asked = p.asked or {}
        local askedAt = p.asked[key .. "=" .. ver]
        if (not have or (have.ver or -1) ~= tonumber(ver)) and not (askedAt and time() - askedAt < 30) then
            p.asked[key .. "=" .. ver] = time()
            Send("GT:" .. MyAccount() .. ":" .. key, Short(sender))
        end
    end
    if complete then
        for key in pairs(p.chars) do
            if not p.seen[key] then p.chars[key] = nil end -- they removed that character
        end
        p.seen = nil
        p.lastSync = time()
        ns:Changed("share")
    end
end

handlers.GT = function(sender, acc, p, key)
    if ns.db.chars[key] then SendChar(key, Short(sender)) end
end

handlers.AK = function(sender, acc, p, itemID, qty, fromChar, forWhat)
    if ns.db.settings.shareAsks == false then return end
    p.acc = acc
    ShowAsk(p, tonumber(itemID), tonumber(qty), fromChar ~= "" and fromChar or Short(sender), forWhat)
end

local function OnData(sender, acc, p, msg)
    local i, total, ver, key, data = msg:match("^D(%d+)/(%d+):(%d+):([^:]+):(.*)$")
    i, total = tonumber(i), tonumber(total)
    if not i or not total or total > MAX_PARTS or i > total then return end
    local slot = acc .. ":" .. key
    local inc = S.incoming[slot]
    if not inc or inc.total ~= total or inc.ver ~= ver then
        inc = { total = total, ver = ver, parts = {}, got = 0 }
        S.incoming[slot] = inc
    end
    if not inc.parts[i] then inc.parts[i] = data; inc.got = inc.got + 1 end
    if inc.got < total then return end
    S.incoming[slot] = nil
    local c, err = UnpackChar(table.concat(inc.parts))
    if not c then
        ns:Warn("share", "Couldn't read %s's %s: %s", p.label or "?", key, tostring(err))
        return
    end
    c.ver = tonumber(ver)
    c.received = time()
    p.asked = nil
    -- learn item names so quest objectives (which name items) can match their items
    for _, t in ipairs({ c.bags, c.bank, c.mail }) do
        for id in pairs(t) do
            if not ns.db.itemNames[id] then
                ns:RememberItem(id)
                if not ns.db.itemNames[id] and C_Item and C_Item.RequestLoadItemDataByID then
                    pcall(C_Item.RequestLoadItemDataByID, id)
                end
            end
        end
    end
    p.chars[key] = c
    p.lastSync = time()
    ns:Debug("share", "Got %s from %s.", c.name, p.label or "?")
    ns:Changed("share")
end

---------------------------------------------------------------------------
-- Who's around with Stashwise (so nobody has to type a name)
--   AV  "I run Stashwise" (to the guild only, since 0.4.5)
--   AR  the reply, so both sides know about each other
---------------------------------------------------------------------------
S.available = {}   -- short name -> { label, acc, t, how }
local lastAnnounce, replied = 0, {}

local function NoteAvailable(sender, acc, label, how)
    local name = Short(sender)
    if not name or name == Short(UnitName("player")) then return end
    S.available[name] = { label = label ~= "" and label or name, acc = acc, t = time(), how = how }
    ns:Changed("share")
end

function ns:Announce()
    local acc, label = MyAccount()
    local msg = "AV:" .. acc .. ":" .. Clean(label)
    lastAnnounce = time()
    -- 0.4.5: guild only. It used to whisper every online friend and Battle.net friend too,
    -- which put "No player named ... is currently playing" in chat whenever one couldn't be
    -- reached (Horde, another version of WoW, or already logged off). Anyone outside the
    -- guild you add by typing their name.
    if IsInGuild and IsInGuild() then Send(msg, "GUILD") end
end

-- People online with Stashwise you're not sharing with yet, newest first.
function ns:AvailableToShare()
    local out, on = {}, OnlineNames()
    local partnerNames = {}
    for _, p in pairs(self:Partners()) do
        for n in pairs(p.names or {}) do partnerNames[n:lower()] = true end
    end
    for name, a in pairs(S.available) do
        local low = name:lower()
        if not on[low] and time() - a.t > 120 then
            S.available[name] = nil                    -- logged off
        elseif not partnerNames[low] and not (a.acc and self.db.partners[a.acc]) then
            out[#out + 1] = { name = name, label = a.label, how = a.how }
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

ns:On("CHAT_MSG_ADDON", "share", function(_, prefix, msg, channel, sender)
    if prefix ~= PREFIX or type(msg) ~= "string" then return end
    if msg:sub(1, 3) == "AV:" or msg:sub(1, 3) == "AR:" then
        local acc, label = msg:match("^A.:([^:]*):?(.*)$")
        NoteAvailable(sender, acc, label or "", channel == "GUILD" and "guild" or "friend")
        local s = Short(sender)
        if msg:sub(1, 2) == "AV" and channel == "GUILD" and s and (not replied[s] or time() - replied[s] > 60) then
            replied[s] = time()
            local myAcc, myLabel = MyAccount()
            Send("AR:" .. myAcc .. ":" .. Clean(myLabel), s)
        end
        return
    end
    if channel ~= "WHISPER" then return end
    S.recv = S.recv + 1
    local cmd = msg:sub(1, 2)
    if cmd == "PQ" or cmd == "PA" or cmd == "PN" then
        local acc, label, names = msg:match("^..:([^:]*):?([^:]*):?(.*)$")
        handlers[cmd](sender, acc, label or "", names or "")
        return
    end
    local p, acc = PartnerBySender(sender)
    if not p then return end -- not someone you share with
    p.onlineAs, p.lastOnline, p.lastMsg = Short(sender), Short(sender), time()
    if msg:sub(1, 1) == "D" then return OnData(sender, acc, p, msg) end
    if cmd == "HI" then
        local _, label, names = msg:match("^HI:([^:]*):([^:]*):(.*)$")
        return handlers.HI(sender, acc, p, label, names)
    elseif cmd == "SM" then
        local flag, list = msg:match("^SM(.):[^:]*:(.*)$")
        return handlers.SM(sender, acc, p, list or "", flag == "!")
    elseif cmd == "GT" then
        return handlers.GT(sender, acc, p, msg:match("^GT:[^:]*:(.*)$"))
    elseif cmd == "AK" then
        local itemID, qty, fromChar, forWhat = msg:match("^AK:[^:]*:(%d+):(%d+):([^:]*):(.*)$")
        if itemID then return handlers.AK(sender, acc, p, itemID, qty, fromChar, forWhat) end
    elseif cmd == "UN" then
        return handlers.UN(sender, acc, p)
    end
end)

---------------------------------------------------------------------------
-- When to sync
---------------------------------------------------------------------------
ns:WhenReady(function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    end
    ns.db.partners = ns.db.partners or {}
    MyAccount()
end)

ns:On("PLAYER_ENTERING_WORLD", "share", function(_, isLogin, isReload)
    if not (isLogin or isReload) then return end
    if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
    C_Timer.After(12, function() ns.Try("share", SyncAll) end)
    C_Timer.After(20, function() ns.Try("share", ns.Announce, ns) end)
end)

-- Partners coming online later
local function Recheck()
    for acc, p in pairs(ns:Partners()) do
        if not S.greeted[acc] and ns:PartnerOnline(p) then ns.Try("share", ns.SyncPartner, ns, acc) end
    end
end
for _, ev in ipairs({ "GUILD_ROSTER_UPDATE", "FRIENDLIST_UPDATE", "BN_FRIEND_INFO_CHANGED" }) do
    ns:On(ev, "share", function() ns:Debounce("sharecheck", 3, Recheck) end)
end
ns:WhenReady(function()
    C_Timer.NewTicker(90, function()
        if time() - lastAnnounce >= 300 then ns.Try("share", ns.Announce, ns) end
        if next(ns:Partners()) == nil then return end
        if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
        for acc, p in pairs(ns:Partners()) do
            if not ns:PartnerOnline(p) then S.greeted[acc] = nil end
        end
        ns.Try("share", Recheck)
    end)
end)

-- Your changes go out (in a batch) while a partner is online
function ns.ShareChanged()
    if next(ns:Partners()) == nil then return end
    ns:Debounce("sharesend", 15, function()
        for _, p in pairs(ns:Partners()) do
            local who = ns:PartnerOnline(p)
            if who then SendSummary(who) end
        end
    end)
end
