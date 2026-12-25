-- Stashwise: reading bags, bank, mail, gear, gold and character details,
-- and the account-wide item index every feature reads from.
local _, ns = ...

ns.bankOpen = false
ns.mailOpen = false
ns.bankBagsSeen = {}   -- which bank container IDs had slots (for the debugger)

local function CharKey()
    local name = UnitName("player")
    local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or GetRealmName() or "?"
    return name .. "-" .. realm, name, realm
end

function ns:Me()
    if not self.meKey then self.meKey = CharKey() end
    local c = self.db.chars[self.meKey]
    if not c then
        local _, name, realm = CharKey()
        c = { name = name, realm = realm, bags = {}, bank = {}, mail = {}, equipped = {}, gear = {}, quests = {} }
        self.db.chars[self.meKey] = c
        self:Info("data", "New character added: %s", self.meKey)
    end
    return c, self.meKey
end

---------------------------------------------------------------------------
-- Container IDs. Forever's bank layout may differ from retail, so we try
-- every known layout and keep whatever actually has slots.
---------------------------------------------------------------------------
local function ContainerAPI()
    return C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemInfo
end

local function NumSlots(bag)
    local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
    return ok and n or 0
end

function ns.BagIDs()
    local ids, seen = {}, {}
    local function add(id) if id and not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
    local BI = Enum and Enum.BagIndex
    local n = NUM_BAG_SLOTS or 4
    for i = 0, n do add(i) end
    if BI and BI.ReagentBag then add(BI.ReagentBag) end
    return ids
end

function ns.BankIDs()
    local ids, seen = {}, {}
    local function add(id) if id and not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
    local BI = Enum and Enum.BagIndex
    add(BI and BI.Bank or BANK_CONTAINER or -1)
    if BI and BI.Reagentbank then add(BI.Reagentbank) end
    -- classic-style bank bags
    local first = (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) + 1
    local count = NUM_BANKBAGSLOTS or 7
    for i = first, first + count - 1 do add(i) end
    -- retail-style character bank tabs
    if BI then
        for i = 1, 6 do add(BI["CharacterBankTab_" .. i]) end
    end
    return ids
end

---------------------------------------------------------------------------
-- Reading containers
---------------------------------------------------------------------------
local GEAR_SKIP = { [""] = true, INVTYPE_BAG = true, INVTYPE_QUIVER = true, INVTYPE_AMMO = true,
    INVTYPE_TABARD = true, INVTYPE_BODY = true, INVTYPE_NON_EQUIP_IGNORE = true }

local function ReadContainers(ids, counts, gear, where)
    local slotsTotal, slotsFree = 0, 0
    local found = 0
    for _, bag in ipairs(ids) do
        local n = NumSlots(bag)
        if n and n > 0 then
            if where == "bank" then ns.bankBagsSeen[bag] = n end
            local okFree, free, bagType = pcall(C_Container.GetContainerNumFreeSlots, bag)
            if okFree and (bagType == 0 or bagType == nil) then
                slotsTotal = slotsTotal + n
                slotsFree = slotsFree + (free or 0)
            end
            for slot = 1, n do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if info and info.itemID then
                    local id = info.itemID
                    counts[id] = (counts[id] or 0) + (info.stackCount or 1)
                    found = found + 1
                    ns:RememberItem(id, info.hyperlink)
                    local _, _, _, equipLoc = ns.GetItemInfoInstant(id)
                    if equipLoc and not GEAR_SKIP[equipLoc] and (info.quality or 1) >= 1 then
                        gear[#gear + 1] = { link = info.hyperlink, id = id, bound = info.isBound and true or false, where = where }
                    end
                end
            end
        end
    end
    return found, slotsTotal, slotsFree
end

local function WithoutWhere(list, where)
    local out = {}
    for _, g in ipairs(list or {}) do
        if g.where ~= where then out[#out + 1] = g end
    end
    return out
end

function ns:ScanBags()
    if not ContainerAPI() then return end
    local me = self:Me()
    local counts, gear = {}, {}
    local found, total, free = ReadContainers(ns.BagIDs(), counts, gear, "bags")
    me.bags = counts
    local keep = WithoutWhere(me.gear, "bags")
    for _, g in ipairs(gear) do keep[#keep + 1] = g end
    me.gear = keep
    me.bagSlots, me.bagFree = total, free
    me.lastBags = time()
    self:Debug("scan", "Bags: %d stacks, %d/%d free", found, free, total)
    self:Changed("bags")
end

function ns:ScanBank()
    if not self.bankOpen or not ContainerAPI() then return end
    local me = self:Me()
    local counts, gear = {}, {}
    local found, total, free = ReadContainers(ns.BankIDs(), counts, gear, "bank")
    me.bank = counts
    local keep = WithoutWhere(me.gear, "bank")
    for _, g in ipairs(gear) do keep[#keep + 1] = g end
    me.gear = keep
    me.bankSlots, me.bankFree = total, free
    me.lastBank = time()
    self:Info("scan", "Bank read: %d stacks (%d/%d free).", found, free, total)
    self:Changed("bank")
end

function ns:ScanMail()
    if not GetInboxNumItems or not GetInboxItem then return end
    local me = self:Me()
    local counts = {}
    local n = GetInboxNumItems() or 0
    local maxAttach = ATTACHMENTS_MAX_RECEIVE or 16
    local found = 0
    for i = 1, n do
        for a = 1, maxAttach do
            local name, itemID, _, count = GetInboxItem(i, a)
            if name and itemID then
                counts[itemID] = (counts[itemID] or 0) + (count or 1)
                found = found + 1
                local link = GetInboxItemLink and GetInboxItemLink(i, a)
                ns:RememberItem(itemID, link)
            end
        end
    end
    me.mail = counts
    me.mailSent = nil   -- the inbox now shows what actually arrived
    me.lastMail = time()
    self:Debug("scan", "Mail: %d attachments in %d letters", found, n)
    self:Changed("mail")
end

function ns:ScanEquipped()
    local me = self:Me()
    local eq = {}
    for slot = 1, 19 do
        local link = GetInventoryItemLink("player", slot)
        if link then
            eq[slot] = link
            ns:RememberItem(ns.ItemIDFromLink(link), link)
        end
    end
    me.equipped = eq
    self:Changed("equipped")
end

local function ReadProfessions()
    local out = {}
    if GetProfessions and GetProfessionInfo then
        local list = { GetProfessions() }
        for i = 1, 6 do
            local idx = list[i]
            if idx then
                local name, _, rank, maxRank = GetProfessionInfo(idx)
                if name then out[#out + 1] = { name = name, rank = rank, max = maxRank } end
            end
        end
    end
    if #out == 0 and GetNumSkillLines and GetSkillLineInfo then
        -- classic layout: professions live in the skills list
        local inProf = false
        for i = 1, GetNumSkillLines() do
            local name, isHeader, _, rank, _, _, maxRank = GetSkillLineInfo(i)
            if isHeader then
                inProf = (name == TRADE_SKILLS or name == "Professions" or name == SECONDARY_SKILLS or name == "Secondary Skills")
            elseif inProf and name then
                out[#out + 1] = { name = name, rank = rank, max = maxRank }
            end
        end
    end
    return out
end

function ns:ScanCharacter()
    local me = self:Me()
    local _, classFile = UnitClass("player")
    me.class, me.classFile = UnitClass("player")
    me.race = UnitRace("player")
    me.level = UnitLevel("player")
    me.faction = UnitFactionGroup("player")
    me.gold = GetMoney()
    me.xp, me.xpMax = UnitXP("player"), UnitXPMax("player")
    me.rested = GetXPExhaustion and GetXPExhaustion() or 0
    me.resting = IsResting and IsResting() or false
    me.maxLevel = (GetMaxPlayerLevel and GetMaxPlayerLevel()) or me.maxLevel
    me.lastSeen = time()
    local ok, profs = pcall(ReadProfessions)
    if ok then me.profs = profs else self:Warn("scan", "Could not read professions: %s", tostring(profs)) end
    self:Changed("char")
end

---------------------------------------------------------------------------
-- Mail sent to your own characters counts right away (until that character
-- opens their mailbox and we read what actually arrived).
---------------------------------------------------------------------------
local outgoing
local function CaptureSendMail(recipient)
    outgoing = nil
    if not recipient or recipient == "" or not GetSendMailItem then return end
    local items = {}
    local max = ATTACHMENTS_MAX_SEND or 12
    for i = 1, max do
        local name, itemID, _, count = GetSendMailItem(i)
        if name and itemID then items[itemID] = (items[itemID] or 0) + (count or 1) end
    end
    outgoing = { to = recipient, items = items }
end

function ns:FindCharByName(name)
    if not name then return nil end
    local base, realm = name:match("^([^%-]+)%-?(.*)$")
    base = base and base:lower()
    for key, c in pairs(self.db.chars) do
        if c.name and c.name:lower() == base and (realm == "" or (c.realm or ""):lower() == realm:lower()) then
            return key, c
        end
    end
end

ns:WhenReady(function()
    if hooksecurefunc and SendMail then
        hooksecurefunc("SendMail", function(recipient) ns.Try("mail", CaptureSendMail, recipient) end)
    end
end)

ns:On("MAIL_SEND_SUCCESS", "mail", function()
    if not outgoing then return end
    local key, c = ns:FindCharByName(outgoing.to)
    if key and key ~= ns.meKey then
        c.mailSent = c.mailSent or {}
        for id, n in pairs(outgoing.items) do c.mailSent[id] = (c.mailSent[id] or 0) + n end
        ns:Info("mail", "Counting items mailed to %s.", c.name)
        ns:Changed("mail")
    end
    outgoing = nil
end)

---------------------------------------------------------------------------
-- Account-wide index: itemID -> totals by character and place.
---------------------------------------------------------------------------
ns.PLACES = { "bags", "bank", "mail", "equip" }
ns.PLACE_LABEL = { bags = "Bags", bank = "Bank", mail = "Mail", equip = "Worn" }

local listeners = {}
function ns:OnChange(fn) listeners[#listeners + 1] = fn end

local SHARED_CHANGES = { bags = true, bank = true, mail = true, equipped = true, char = true }
function ns:Changed(what)
    self.index = nil
    if SHARED_CHANGES[what] and self.meKey and self.db.chars[self.meKey] then
        local c = self.db.chars[self.meKey]
        c.ver = (c.ver or 0) + 1
        if ns.ShareChanged then ns.Try("share", ns.ShareChanged) end
    end
    self:Debounce("changed", 0.25, function()
        for _, fn in ipairs(listeners) do ns.Try("refresh", fn, what) end
    end)
end

local function AddTo(index, id, key, place, n)
    if not id or not n or n <= 0 then return end
    local e = index[id]
    if not e then e = { total = 0, by = {} }; index[id] = e end
    local b = e.by[key]
    if not b then b = { total = 0 }; e.by[key] = b end
    b[place] = (b[place] or 0) + n
    b.total = b.total + n
    e.total = e.total + n
end

function ns:Index()
    if self.index then return self.index end
    local index = {}
    local realms = {}
    for key, c in pairs(self.db.chars) do
        if c.realm then realms[c.realm] = true end
        for id, n in pairs(c.bags or {}) do AddTo(index, id, key, "bags", n) end
        for id, n in pairs(c.bank or {}) do AddTo(index, id, key, "bank", n) end
        for id, n in pairs(c.mail or {}) do AddTo(index, id, key, "mail", n) end
        for id, n in pairs(c.mailSent or {}) do AddTo(index, id, key, "mail", n) end
        for _, link in pairs(c.equipped or {}) do AddTo(index, ns.ItemIDFromLink(link), key, "equip", 1) end
    end
    -- characters of people you share with
    local pchars = {}
    for acc, p in pairs(self.db.partners or {}) do
        for ckey, c in pairs(p.chars or {}) do
            local key = "P:" .. acc .. ":" .. ckey
            pchars[key] = { c = c, p = p, acc = acc }
            for id, n in pairs(c.bags or {}) do AddTo(index, id, key, "bags", n) end
            for id, n in pairs(c.bank or {}) do AddTo(index, id, key, "bank", n) end
            for id, n in pairs(c.mail or {}) do AddTo(index, id, key, "mail", n) end
            for _, id in ipairs(c.equippedIDs or {}) do AddTo(index, id, key, "equip", 1) end
        end
    end
    self.partnerChars = pchars
    self.multiRealm = ns.CountKeys(realms) > 1
    self.index = index
    return index
end

-- How many of itemID: total, my count, everyone else's count, per-char table.
-- planning = true for quest and crafting counts; partners are left out of those
-- when "Count their items" is off.
local function Skip(key, planning)
    return planning and ns.IsPartnerKey and ns.IsPartnerKey(key) and ns.db.settings.shareCount == false
end

function ns:Count(itemID, includeEquipped, planning)
    local e = self:Index()[itemID]
    if not e then return 0, 0, 0, {} end
    local mine, others, total = 0, 0, 0
    local by = e.by
    if planning and self.db.settings.shareCount == false then
        by = {}
        for key, b in pairs(e.by) do if not Skip(key, true) then by[key] = b end end
    end
    for key, b in pairs(by) do
        local n = b.total - ((not includeEquipped) and (b.equip or 0) or 0)
        total = total + n
        if key == self.meKey then mine = mine + n else others = others + n end
    end
    return total, mine, others, by
end

-- Sorted list of { key, total, bags, bank, mail, equip } for one item.
function ns:Holders(itemID, includeEquipped, planning)
    local _, _, _, by = self:Count(itemID, includeEquipped, planning)
    local out = {}
    for key, b in pairs(by) do
        local n = b.total - ((not includeEquipped) and (b.equip or 0) or 0)
        if n > 0 then
            out[#out + 1] = { key = key, total = n, bags = b.bags or 0, bank = b.bank or 0, mail = b.mail or 0,
                equip = includeEquipped and (b.equip or 0) or 0 }
        end
    end
    table.sort(out, function(a, b)
        if (a.key == ns.meKey) ~= (b.key == ns.meKey) then return a.key == ns.meKey end
        local pa, pb = ns.IsPartnerKey(a.key), ns.IsPartnerKey(b.key)
        if pa ~= pb then return pb end -- your own characters before a partner's
        if a.total ~= b.total then return a.total > b.total end
        return a.key < b.key
    end)
    return out
end

-- 0.6.1: things nearly every character carries. Left off tooltips and the Items tab, so they don't get in the way.
-- They're still counted: quests, crafting and the bank work as before.
ns.EVERYDAY = {
    [6948] = "Hearthstone",
    [2901] = "Mining Pick", [7005] = "Skinning Knife", [5956] = "Blacksmith Hammer",
    [6256] = "Fishing Pole", [6219] = "Arclight Spanner", [4471] = "Flint and Tinder",
}
function ns:IsEveryday(itemID)
    return self.db.settings.skipEveryday ~= false and ns.EVERYDAY[itemID] ~= nil and not self.db.protected[itemID]
end

function ns:HolderText(h)
    local parts = {}
    for _, p in ipairs(ns.PLACES) do
        if (h[p] or 0) > 0 then parts[#parts + 1] = ns.PLACE_LABEL[p] .. " " .. h[p] end
    end
    return table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local function IsBankInteraction(kind)
    local PIT = Enum and Enum.PlayerInteractionType
    return PIT and (kind == PIT.Banker or kind == PIT.AccountBanker)
end

local function BankOpened()
    if ns.bankOpen then return end
    ns.bankOpen = true
    ns:Debug("scan", "Bank opened.")
    C_Timer.After(0.3, function() ns.Try("scan", ns.ScanBank, ns) end)
end
local function BankClosed()
    if not ns.bankOpen then return end
    ns.Try("scan", ns.ScanBank, ns)
    ns.bankOpen = false
end

ns:On("BANKFRAME_OPENED", "scan", BankOpened)
ns:On("BANKFRAME_CLOSED", "scan", BankClosed)
ns:On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "scan", function(_, kind)
    if IsBankInteraction(kind) then BankOpened() end
    local PIT = Enum and Enum.PlayerInteractionType
    if PIT and kind == PIT.MailInfo then ns.mailOpen = true end
end)
ns:On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", "scan", function(_, kind)
    if IsBankInteraction(kind) then BankClosed() end
    local PIT = Enum and Enum.PlayerInteractionType
    if PIT and kind == PIT.MailInfo then ns.mailOpen = false end
end)

ns:On("BAG_UPDATE_DELAYED", "scan", function()
    ns:Debounce("bags", 0.3, function()
        ns:ScanBags()
        if ns.bankOpen then ns:ScanBank() end
    end)
end)
ns:On("PLAYERBANKSLOTS_CHANGED", "scan", function()
    if ns.bankOpen then ns:Debounce("bank", 0.3, function() ns:ScanBank() end) end
end)
ns:On("MAIL_SHOW", "scan", function() ns.mailOpen = true end)
ns:On("MAIL_CLOSED", "scan", function() ns.mailOpen = false end)
ns:On("MAIL_INBOX_UPDATE", "scan", function()
    ns:Debounce("mail", 0.4, function() ns:ScanMail() end)
end)
ns:On("PLAYER_EQUIPMENT_CHANGED", "scan", function()
    ns:Debounce("equip", 0.3, function() ns:ScanEquipped() end)
end)
for _, ev in ipairs({ "PLAYER_MONEY", "PLAYER_LEVEL_UP", "PLAYER_XP_UPDATE", "PLAYER_UPDATE_RESTING",
    "UPDATE_EXHAUSTION", "SKILL_LINES_CHANGED" }) do
    ns:On(ev, "scan", function()
        ns:Debounce("char", 1, function() ns:ScanCharacter() end)
    end)
end

ns:On("PLAYER_ENTERING_WORLD", "scan", function(_, isLogin, isReload)
    if not ns.db then return end
    ns:Me()
    C_Timer.After(1, function()
        ns.Try("scan", ns.ScanCharacter, ns)
        ns.Try("scan", ns.ScanEquipped, ns)
        ns.Try("scan", ns.ScanBags, ns)
    end)
end)

ns.BeforeLogout = function()
    if not ns.db then return end
    pcall(ns.ScanCharacter, ns)
end

---------------------------------------------------------------------------
-- Rested estimate: grows while you are offline. Classic rules: in an inn,
-- 5% of a level every 8 hours, up to 150% of a level.
---------------------------------------------------------------------------
function ns.RestedNow(c)
    if not c or not c.xpMax or c.xpMax <= 0 then return nil end
    if c.maxLevel and c.level and c.level >= c.maxLevel then return nil end
    local cap = c.xpMax * 1.5
    local rested = c.rested or 0
    local elapsed = c.lastSeen and (time() - c.lastSeen) or 0
    local rate = (c.resting and 0.05 or 0.0125) * c.xpMax / (8 * 3600)
    local now = math.min(cap, rested + rate * elapsed)
    local secsToFull = (now < cap) and ((cap - now) / rate) or 0
    return now / c.xpMax, secsToFull, c.resting
end
