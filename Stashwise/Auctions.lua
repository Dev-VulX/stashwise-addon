-- Stashwise: your auctions on every character. What you posted and for what price, what sold (and
-- what you got), what came back unsold, and a vendor list for things that keep not selling.
--
-- Where it learns this, best source first:
--   1. Auction mail. The sale invoice and the "expired" / "cancelled" letters are the final word.
--   2. The game's own list of your auctions (read when the auction house opens and after you post).
--   3. Posting: noted the moment the game confirms it, so nothing is missed if you leave right away.
--   4. The "sold" and "expired" notices, which can arrive anywhere in the world.
--
-- Each character keeps c.auctions, a list of records:
--   a = auction number, id, name, link, n = how many, price = asking price for all of them (copper),
--   t = when posted, ends = when it runs out, done = when it finished,
--   st = "listed" | "ended" (over, but the mailbox hasn't said how) | "sold" | "unsold" | "canceled"
--   paid = the sale mail arrived; real = what it sold for; got = what landed in your mailbox
local _, ns = ...

local AU = { reads = 0, posts = 0, mails = 0 }
ns.AU = AU

local CUT = 0.05               -- the auction house keeps 5% of a sale
local KEEP_DAYS, KEEP_MAX = 60, 400
local HOURS = { 12, 24, 48 }   -- the three auction lengths, until the game's list gives the exact time
local BAND = { [0] = 1800, 7200, 43200, 172800 }
local SAME_TRY = 3600          -- stacks of one item posted within an hour count as one try

ns.AUCTION_CUT = CUT

local function Records(c)
    c.auctions = c.auctions or {}
    return c.auctions
end

local function Each(r)
    return r.price and r.price > 0 and r.price / math.max(1, r.n or 1) or nil
end
ns.AuctionEach = Each

local function VKey(id, name) return tostring(id) .. ":" .. (name or "") end

local function Money(v) return v and ns.FormatMoney(v) or "no price" end

local function NameOf(id, link)
    return ns.NameFromLink(link) or (id and ns:ItemName(id)) or "?"
end

local function Add(c, r)
    local list = Records(c)
    list[#list + 1] = r
    return r
end

-- Take n off a record and return them as their own record (part of a stack sold).
local function Split(c, r, n)
    local share = r.price and math.floor(r.price * n / r.n + 0.5) or nil
    local new = {}
    for k, v in pairs(r) do new[k] = v end
    new.a, new.hp, new.split = nil, nil, true
    new.n, new.price = n, share
    r.n = r.n - n
    if r.price then r.price = r.price - share end
    r.hp = nil
    return Add(c, new)
end

local function Finish(r, st, when)
    r.st = st
    r.done = r.done or when or time()
end

---------------------------------------------------------------------------
-- The vendor list. An item goes on it by itself once it has come back unsold
-- several tries in a row at about the same price (or cheaper). A sale starts
-- the count over, and so does dropping the price by more than 10%.
---------------------------------------------------------------------------
-- Returns tries, latest price each, when it was last posted.
function ns:UnsoldTries(id, name)
    local skip = self.db.vendorSkip[VKey(id, name)] or 0
    local lastSold, runs = 0, {}
    for _, c in pairs(self.db.chars) do
        for _, r in ipairs(c.auctions or {}) do
            if r.id == id and r.name == name then
                if r.st == "sold" then lastSold = math.max(lastSold, r.done or 0)
                elseif r.st == "unsold" and Each(r) and (r.done or 0) > skip then runs[#runs + 1] = r end
            end
        end
    end
    table.sort(runs, function(x, y) return (x.t or 0) < (y.t or 0) end)
    local latest = runs[#runs]
    if not latest or (latest.done or 0) <= lastSold then return 0 end
    local limit = Each(latest) * 1.1
    local tries, start = 0, nil
    for _, r in ipairs(runs) do
        if (r.done or 0) > lastSold and Each(r) <= limit and (not start or (r.t or 0) - start > SAME_TRY) then
            tries, start = tries + 1, r.t or 0
        end
    end
    return tries, Each(latest), latest.t
end

local loadTries = 0
local function CheckVendor(id, name)
    local db = ns.db
    local after = db.settings.vendorAfter or 0
    local key = VKey(id, name)
    if after == 0 or not id or db.vendorList[key] then return end
    local tries, each = ns:UnsoldTries(id, name)
    if tries < after then return end
    if db.protected[id] or ns.QuestItemSet()[id] or ns.NeededFor(id) then
        ns:Debug("vendorlist", "%s didn't sell %d times, but you're keeping it, or a quest, the Darkmoon Faire or a reputation needs it.", name, tries)
        return
    end
    if not ns.GetItemInfo(id) then -- not loaded yet: ask for it and look again shortly
        ns.RequestItem(id)
        if loadTries < 5 then
            loadTries = loadTries + 1
            ns:Debounce("vendorload", 3, function() ns:CheckVendorList() end)
        end
        return
    end
    if not ns.VendorPrice(id) then
        ns:Debug("vendorlist", "%s didn't sell %d times, but vendors don't buy it.", name, tries)
        return
    end
    db.vendorList[key] = { id = id, name = name, t = time(), tries = tries, each = math.floor(each + 0.5), auto = true }
    ns:Info("vendorlist", "%s added: unsold %d times at about %d copper each.", name, tries, each)
    print(string.format("|cff7fb8ffStashwise|r %s didn't sell %d times at about %s each, so it's on your vendor list now.",
        name, tries, ns.FormatMoney(each)))
    ns:Changed("auctions")
end

-- Look at everything that ever came back unsold (at login, and when the setting changes).
function ns:CheckVendorList()
    local seen = {}
    for _, c in pairs(self.db.chars) do
        for _, r in ipairs(c.auctions or {}) do
            local key = VKey(r.id, r.name)
            if r.st == "unsold" and r.id and not seen[key] then
                seen[key] = true
                CheckVendor(r.id, r.name)
            end
        end
    end
end

function ns:AddToVendorList(id, name)
    if not id then return end
    local tries, each = self:UnsoldTries(id, name)
    self.db.vendorList[VKey(id, name)] = { id = id, name = name, t = time(), tries = tries, each = each and math.floor(each + 0.5) }
    self:Info("vendorlist", "%s added by you.", name)
    self:Changed("auctions")
end

-- Taking an item off gives it a fresh start: earlier tries no longer count.
function ns:RemoveFromVendorList(id, name)
    local key = VKey(id, name)
    self.db.vendorList[key] = nil
    self.db.vendorSkip[key] = time()
    self:Info("vendorlist", "%s taken off; its count starts over.", name or "?")
    self:Changed("auctions")
end

-- The entry for an item, or nil. Without a name, any version of the item counts.
function ns:OnVendorList(id, name)
    if name and self.db.vendorList[VKey(id, name)] then return self.db.vendorList[VKey(id, name)] end
    if name then return nil end
    for _, e in pairs(self.db.vendorList) do if e.id == id then return e end end
end

-- Vendor list items in this character's bags: { { id, link, n }, ... }
function ns:VendorListInBags()
    local out, by = {}, {}
    if not next(self.db.vendorList) or not (C_Container and C_Container.GetContainerItemInfo) then return out end
    for _, bag in ipairs(ns.BagIDs()) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then
                local name = NameOf(info.itemID, info.hyperlink)
                if self:OnVendorList(info.itemID, name) and not self.db.protected[info.itemID] and not ns.NeededFor(info.itemID) then
                    local e = by[name]
                    if not e then e = { id = info.itemID, link = info.hyperlink, n = 0 }; by[name] = e; out[#out + 1] = e end
                    e.n = e.n + (info.stackCount or 1)
                end
            end
        end
    end
    return out
end

local function Unsold(r, when)
    Finish(r, "unsold", when)
    CheckVendor(r.id, r.name)
end

local function Sold(r, when)
    local first = r.st ~= "sold"     -- the notice and the mail both end up here
    Finish(r, "sold", when)
    if first and _G.StashwiseAPI and _G.StashwiseAPI._Sold then _G.StashwiseAPI._Sold(r) end
    local key = VKey(r.id, r.name)
    local e = ns.db.vendorList[key]
    if e and e.auto then
        ns.db.vendorList[key] = nil
        ns:Info("vendorlist", "%s sold after all, so it's off the vendor list.", r.name)
    end
end

---------------------------------------------------------------------------
-- Posting
---------------------------------------------------------------------------
local lastPost
local function NotePost(loc, duration, quantity, price)
    local ok, id = pcall(function() return C_Item.GetItemID(loc) end)
    local okL, link = pcall(function() return C_Item.GetItemLink(loc) end)
    if not ok or not id then ns:Debug("auctions", "Posted something, but its item couldn't be read; the auction list will have it."); return end
    lastPost = { id = id, link = okL and link or nil, n = quantity or 1, when = GetTime(),
        price = price and price > 0 and price * (quantity or 1) or nil, hours = HOURS[duration or 0] or 48 }
end

ns:WhenReady(function()
    if not (C_AuctionHouse and C_AuctionHouse.GetOwnedAuctionInfo and hooksecurefunc) then
        AU.status = "this game version's auction list can't be read"
        ns:Warn("auctions", "No auction list to read in this client; auction mail still works.")
        return
    end
    AU.ready = true
    local function item(loc, duration, quantity, bid, buyout) ns.Try("auctions", NotePost, loc, duration, quantity, buyout or bid) end
    local function goods(loc, duration, quantity, unit) ns.Try("auctions", NotePost, loc, duration, quantity, unit) end
    for name, fn in pairs({ PostItem = item, ConfirmPostItem = item, PostCommodity = goods, ConfirmPostCommodity = goods }) do
        if C_AuctionHouse[name] then hooksecurefunc(C_AuctionHouse, name, fn) end
    end
    if C_AuctionHouse.CancelAuction then
        hooksecurefunc(C_AuctionHouse, "CancelAuction", function(id) AU.lastCancel = id end)
    end
end)

local function FindID(c, a, st)
    if not a or a == 0 then return end
    for _, r in ipairs(Records(c)) do
        if r.a == a and (not st or r.st == st) then return r end
    end
end

---------------------------------------------------------------------------
-- The game's list of your auctions
---------------------------------------------------------------------------
-- Forever lists the price of the whole stack. If a price we saw you type says
-- otherwise, the reading switches by itself (and says so in the log).
local function ListTotal(raw, n)
    if raw and ns.db.auctionPer == "unit" then return raw * n end
    return raw
end

local function Calibrate(r, raw, n)
    if not (r and r.hp and raw and n > 1) then return end
    local per = (math.abs(raw - r.hp) <= n and "total") or (math.abs(raw * n - r.hp) <= n and "unit") or nil
    if per and per ~= (ns.db.auctionPer or "total") then
        ns:Warn("auctions", "The auction list shows %s prices (listed %d for %d, you posted at %d). Switched.", per == "unit" and "per-item" or "whole-stack", raw, n, r.hp)
        ns.db.auctionPer = per
    end
end

local function OwnedRows()
    local active, sold, order = {}, {}, {}
    for i = 1, C_AuctionHouse.GetNumOwnedAuctions() or 0 do
        local o = C_AuctionHouse.GetOwnedAuctionInfo(i)
        local id = o and o.itemKey and o.itemKey.itemID
        if id then
            local isSold = o.status == ((Enum and Enum.AuctionStatus and Enum.AuctionStatus.Sold) or 1)
            local set = isSold and sold or active
            local raw, n = o.buyoutAmount or o.bidAmount, o.quantity or 1
            local row = set[o.auctionID]
            if row then
                row.n = row.n + n
                row.raw = raw and (row.raw or 0) + raw or row.raw
                row.several = true
            else
                row = { a = o.auctionID, id = id, link = o.itemLink, n = n, raw = raw, sold = isSold,
                    left = o.timeLeftSeconds or (o.timeLeft and BAND[o.timeLeft]) }
                set[o.auctionID] = row
                order[#order + 1] = row
            end
            ns:RememberItem(id, o.itemLink)
        end
    end
    return active, sold, order
end

function ns:ReadAuctions()
    if not AU.ready then return end
    local c = self:Me()
    local now = time()
    local active, sold, order = OwnedRows()
    local function Name(row) return NameOf(row.id, row.link) end

    -- Still up for sale
    for _, row in ipairs(order) do
        if not row.sold then
            local r = FindID(c, row.a, "listed") or FindID(c, row.a, "ended")
            if not r then
                local s = FindID(c, row.a, "sold") -- a "sold" notice for only part of the stack
                if s and not s.paid then
                    if s.n > row.n then Split(c, s, s.n - row.n) end
                    s.st, s.done = "listed", nil
                    r = s
                end
            end
            if not r then -- one noted when you posted it, if the game numbered it differently
                for _, x in ipairs(Records(c)) do
                    if x.st == "listed" and x.hp and x.id == row.id and x.n == row.n and not active[x.a or 0] then r = x; r.a = row.a; break end
                end
            end
            if not row.several then Calibrate(r, row.raw, row.n) end
            local price = ListTotal(row.raw, row.n)
            if not r then
                r = Add(c, { a = row.a, id = row.id, t = now, n = row.n })
            elseif r.n > row.n then
                local part = Split(c, r, r.n - row.n)
                Sold(part, now)
            end
            r.st, r.done, r.early = "listed", nil, nil
            r.name, r.link, r.n, r.price = Name(row), row.link or r.link, row.n, price or r.price
            if row.left then r.ends = now + row.left end
        end
    end

    -- Sold, money still on its way
    for _, row in ipairs(order) do
        if row.sold and not FindID(c, row.a, "sold") then
            local r = not active[row.a] and (FindID(c, row.a, "listed") or FindID(c, row.a, "ended"))
            if r then
                if r.n > row.n then r = Split(c, r, row.n) end -- the rest is settled just below
                r.a = row.a
                Sold(r, now)
            else
                -- Parts already split off a stack are this same sale.
                local left = row.n
                for _, x in ipairs(Records(c)) do
                    if left > 0 and x.split and not x.a and x.st == "sold" and x.id == row.id and x.n <= left
                        and now - (x.done or 0) < 7200 then
                        x.a = row.a
                        left = left - x.n
                    end
                end
                if left > 0 then
                    local total = ListTotal(row.raw, row.n)
                    r = Add(c, { a = row.a, id = row.id, name = Name(row), link = row.link, n = left, t = now,
                        price = total and math.floor(total * left / row.n + 0.5) })
                    Sold(r, now)
                end
            end
        end
    end

    -- No longer on the list: over, and the mailbox will say how it went.
    local full = not C_AuctionHouse.HasFullOwnedAuctionResults or C_AuctionHouse.HasFullOwnedAuctionResults()
    if full then
        for _, r in ipairs(Records(c)) do
            if r.st == "listed" and not active[r.a or 0] and now - (r.t or 0) > 10 then
                r.st = "ended"
                r.done = math.min(now, r.ends or now)
            end
        end
    end
    c.lastAuctions = now
    AU.reads, AU.lastRows = AU.reads + 1, #order
    self:Debug("auctions", "Read your auction list: %d rows%s.", #order, full and "" or " (more to load)")
    self:Changed("auctions")
end

-- Ask the game for the list. It waits its turn so it never gets in the way of posting or scanning.
local ahOpen = false
local function AskForList(tries)
    if not ahOpen or not AU.ready or not C_AuctionHouse.QueryOwnedAuctions then return end
    if AU.lastList and GetTime() - AU.lastList < 4 then return end
    local page = AuctionHouseFrame and AuctionHouseFrame.AuctionsFrame
    if page and page:IsShown() then return end -- that page asks for itself, and asking again would drop your selection
    if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then
        if tries < 20 then C_Timer.After(1.5, function() ns.Try("auctions", AskForList, tries + 1) end) end
        return
    end
    C_AuctionHouse.QueryOwnedAuctions({})
end

ns:On("AUCTION_HOUSE_SHOW", "auctions", function()
    ahOpen = true
    ns:Debounce("auctionlist", 1.5, function() AskForList(1) end)
end)
ns:On("AUCTION_HOUSE_CLOSED", "auctions", function() ahOpen = false end)
ns:On("OWNED_AUCTIONS_UPDATED", "auctions", function()
    AU.lastList = GetTime()
    ns:Debounce("auctionread", 0.2, function() ns:ReadAuctions() end)
end)

ns:On("AUCTION_HOUSE_AUCTION_CREATED", "auctions", function(_, a)
    AU.posts = AU.posts + 1
    local p = lastPost
    if p and GetTime() - p.when < 15 then
        local c = ns:Me()
        if not FindID(c, a) then
            ns:RememberItem(p.id, p.link)
            Add(c, { a = a, id = p.id, name = NameOf(p.id, p.link), link = p.link, n = p.n, price = p.price, hp = p.price,
                t = time(), ends = time() + p.hours * 3600, st = "listed" })
            ns:Info("auctions", "Posted %s x%d for %s copper.", NameOf(p.id, p.link), p.n, tostring(p.price))
        end
    end
    AU.lastList = nil
    ns:Changed("auctions")
    ns:Debounce("auctionlist", 4, function() AskForList(1) end)
end)

ns:On("AUCTION_CANCELED", "auctions", function(_, a)
    local c = ns:Me()
    local r = FindID(c, a, "listed") or FindID(c, a, "ended") or FindID(c, AU.lastCancel, "listed") or FindID(c, AU.lastCancel, "ended")
    AU.lastCancel = nil
    if r then
        Finish(r, "canceled", time())
        ns:Info("auctions", "Cancelled %s x%d.", r.name, r.n)
        ns:Changed("auctions")
    end
end)

ns:On("AUCTION_HOUSE_AUCTIONS_EXPIRED", "auctions", function(_, a)
    local r = FindID(ns:Me(), a, "listed") or FindID(ns:Me(), a, "ended")
    if r then Unsold(r, time()); ns:Changed("auctions") end
end)

-- "A buyer has been found" / "has expired", wherever you are.
ns:On("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", "auctions", function(_, kind, text, a)
    local N = Enum and Enum.AuctionHouseNotification
    if not N or (kind ~= N.AuctionSold and kind ~= N.AuctionExpired) then return end
    local c = ns:Me()
    local r = FindID(c, a, "listed") or FindID(c, a, "ended")
    if not r and (not a or a == 0) and text then
        local hits = 0
        for _, x in ipairs(Records(c)) do
            if (x.st == "listed" or x.st == "ended") and x.name and text:find(x.name, 1, true) then r = x; hits = hits + 1 end
        end
        if hits > 1 then r = nil end -- can't tell which one; the mail will
    end
    ns:Debug("auctions", "Notice %s for %s (auction %s)%s.", tostring(kind), tostring(text), tostring(a), r and "" or ", no match")
    if r then
        if kind == N.AuctionSold then Sold(r, time()) else Unsold(r, time()) end
        ns:Changed("auctions")
    end
end)

---------------------------------------------------------------------------
-- Auction mail: the final word.
---------------------------------------------------------------------------
local function SubjectPattern(global, fallback)
    local s = _G[global]
    if type(s) ~= "string" or not s:find("%%s") then s = fallback end
    s = s:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0"):gsub("%%s", "(.+)", 1)
    return "^" .. s .. "$"
end

local function SplitCount(name)
    local base, n = name:match("^(.-)%s*%((%d+)%)$")
    if base and base ~= "" then return base, tonumber(n) end
    return name, nil
end

-- What one letter says, or nil if it isn't about an auction of yours. Second result: still loading.
local function ReadLetter(i)
    local _, _, _, subject, _, _, daysLeft, itemCount, _, _, _, canReply = GetInboxHeaderInfo(i)
    local kind, itemName, _, bid, _, deposit, cut, _, _, _, count = nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
    if GetInboxInvoiceInfo then kind, itemName, _, bid, _, deposit, cut, _, _, _, count = GetInboxInvoiceInfo(i) end
    local exp = time() + (daysLeft or 0) * 86400
    if kind == "seller" or kind == "seller_temp_invoice" then
        if not itemName or itemName == "" then return nil, true end
        local base, inName = SplitCount(itemName)
        local n = (count and count > 0 and count) or inName or 1
        local got = (bid or 0) + (deposit or 0) - (cut or 0)
        return { kind = kind == "seller" and "sold" or "pending", name = base, n = n, bid = bid, got = got, exp = exp,
            sig = kind .. "|" .. itemName .. "|" .. n .. "|" .. tostring(bid) .. "|" .. tostring(deposit) }
    end
    if kind or not subject or canReply == true or canReply == 1 then return end
    for what, pat in pairs(AU.subjects) do
        local name = subject:match(pat)
        if name then
            local base, n = SplitCount(name)
            local id, link, total = nil, nil, 0
            for slot = 1, (itemCount and itemCount > 0) and (ATTACHMENTS_MAX_RECEIVE or 16) or 0 do
                local got, itemID, _, stack = GetInboxItem(i, slot)
                if got and itemID then
                    id, total = id or itemID, total + (stack or 1)
                    link = link or (GetInboxItemLink and GetInboxItemLink(i, slot))
                end
            end
            return { kind = what, name = base, n = n or (total > 0 and total) or 1, id = id, link = link, exp = exp, sig = what .. "|" .. subject }
        end
    end
end

-- The record a letter is about. Same item and count first, then part of a bigger stack.
local WANT = {
    sold = { "sold", "ended", "listed" }, pending = { "sold", "ended", "listed" },
    unsold = { "ended", "listed" }, canceled = { "ended", "listed" },
}
local function SameItem(r, m)
    if m.id and r.id ~= m.id then return false end
    if not r.name then return m.id ~= nil end
    return r.name == m.name or r.name:sub(1, #m.name + 1) == m.name .. " " or m.name:sub(1, #r.name + 1) == r.name .. " "
end

local function MatchLetter(c, m)
    local best, bestScore
    for _, r in ipairs(Records(c)) do
        if not r.paid and not r.mailed and SameItem(r, m) and r.n >= m.n then
            for rank, st in ipairs(WANT[m.kind]) do
                if r.st == st and (r.n == m.n or m.bid or st == "ended") then
                    -- exact name, exact count, then closest price, then what we already believed, then oldest
                    local score = (r.name == m.name and 0 or 4e6) + (r.n == m.n and 0 or 2e6) + rank * 1000
                    if m.bid and r.price then
                        local asked = r.price * m.n / r.n
                        score = score + (math.abs(asked - m.bid) <= 1 and 0 or 100000 + math.min(800000, math.abs(asked - m.bid)))
                    end
                    if not best or score < bestScore or (score == bestScore and (r.t or 0) < (best.t or 0)) then best, bestScore = r, score end
                end
            end
        end
    end
    return best
end

local function Apply(c, m)
    ns:SweepAuctions()
    -- Already settled another way (the "expired" notice, or cancelling): the letter only confirms it.
    if m.kind == "unsold" or m.kind == "canceled" then
        for _, r in ipairs(Records(c)) do
            if r.st == m.kind and not r.mailed and r.n == m.n and SameItem(r, m) then r.mailed = true; return "confirmed" end
        end
    end
    local r = MatchLetter(c, m)
    local when = math.min(time(), math.max(m.exp - 30 * 86400, time() - 30 * 86400))
    local how = "matched"
    if not r then
        local id = m.id or ns:FindItemIDByName(m.name)
        r = Add(c, { id = id, name = m.name, link = m.link, n = m.n, t = when, noprice = true })
        how = "new"
    elseif r.n > m.n then
        local whole = r
        r = Split(c, whole, m.n)
        r.done = nil
        how = "part of a stack"
    end
    if m.kind == "sold" or m.kind == "pending" then
        r.real = m.bid
        r.price = r.price or m.bid
        r.got = m.got
        if m.kind == "sold" then r.paid = true end
        Sold(r, when)
    else
        r.mailed = true
        if m.kind == "unsold" then Unsold(r, when) else Finish(r, "canceled", when) end
    end
    return how
end

-- Every inbox update is compared with the last one, so each letter counts exactly once, even ten
-- identical ones, and even when "Open All" empties the mailbox quickly.
function ns:ReadAuctionMail()
    if not GetInboxNumItems or not GetInboxHeaderInfo then return end
    local n, total = GetInboxNumItems()
    n = n or 0
    if n == 0 and (AU.mailOpened and GetTime() - AU.mailOpened < 1.5) then return end -- not loaded yet
    local c = self:Me()
    local before, now = c.auctionMail or {}, time()
    local pool = {}
    for _, e in ipairs(before) do
        e.hit = nil
        pool[e.sig] = pool[e.sig] or {}
        table.insert(pool[e.sig], e)
    end
    local fresh, loading, found = {}, false, 0
    for pass = 1, 2 do -- letters that were here last time first, then ones that dropped out for a moment
        if pass == 1 then
            for i = 1, n do
                local m, wait = ReadLetter(i)
                loading = loading or wait
                if m then
                    found = found + 1
                    local hit
                    for _, e in ipairs(pool[m.sig] or {}) do if not e.hit and not e.gone then hit = e; break end end
                    if hit then hit.hit = true else fresh[#fresh + 1] = m end
                end
            end
        else
            for k = #fresh, 1, -1 do
                local m = fresh[k]
                for _, e in ipairs(pool[m.sig] or {}) do
                    if not e.hit and e.gone and math.abs(e.exp - m.exp) <= 600 then
                        e.hit, e.gone = true, nil
                        table.remove(fresh, k)
                        break
                    end
                end
            end
        end
    end
    local keep = {}
    for _, e in ipairs(before) do
        if not e.hit and not e.gone and not loading then e.gone = now end
        e.hit = nil
        if not e.gone or now - e.gone < 86400 then keep[#keep + 1] = e end
    end
    for _, m in ipairs(fresh) do
        local how = Apply(c, m)
        keep[#keep + 1] = { sig = m.sig, exp = m.exp }
        AU.mails = AU.mails + 1
        self:Info("auctions", "Mail: %s %s x%d%s (%s).", m.kind, m.name, m.n, m.bid and (" for " .. m.bid .. " copper") or "", how)
    end
    c.auctionMail = keep
    c.lastAuctionMail = now
    if loading then self:Debounce("auctionmail", 1, function() if ns.mailOpen then ns:ReadAuctionMail() end end) end
    if #fresh > 0 then self:Changed("auctions") end
    return found, #fresh, total
end

AU.subjects = {
    unsold = SubjectPattern("AUCTION_EXPIRED_MAIL_SUBJECT", "Auction expired: %s"),
    canceled = SubjectPattern("AUCTION_REMOVED_MAIL_SUBJECT", "Auction cancelled: %s"),
}

ns:On("MAIL_SHOW", "auctions", function() AU.mailOpened = GetTime() end)
ns:On("MAIL_INBOX_UPDATE", "auctions", function() ns:ReadAuctionMail() end)

---------------------------------------------------------------------------
-- For the window, tooltips and other add-ons
---------------------------------------------------------------------------
-- Auctions whose time ran out while you were away (any character) become "ended".
function ns:SweepAuctions()
    local now = time()
    for _, c in pairs(self.db.chars) do
        for _, r in ipairs(c.auctions or {}) do
            if r.st == "listed" and r.ends and r.ends < now then r.st, r.done = "ended", r.ends end
            if r.id and (r.name or ""):find("^item %d+$") then r.name = self:ItemName(r.id) end
        end
    end
end

-- { list = {...}, n, total } for one view: "listed", "ended", "unsold" or "sold". who = character key or nil.
function ns:Auctions(view, who, search)
    self:SweepAuctions()
    local out, total = {}, 0
    for key, c in pairs(self.db.chars) do
        if not who or who == key then
            for _, r in ipairs(c.auctions or {}) do
                if r.st == view and (not search or search == "" or (r.name or ""):lower():find(search, 1, true)) then
                    out[#out + 1] = { key = key, r = r, id = r.id, link = r.link }
                    if view == "sold" then total = total + (r.got or math.floor((r.real or r.price or 0) * (1 - CUT)))
                    else total = total + (r.price or 0) end
                end
            end
        end
    end
    table.sort(out, function(x, y)
        local a, b = x.r, y.r
        if view == "listed" then
            if (a.ends or 0) ~= (b.ends or 0) then return (a.ends or 0) < (b.ends or 0) end
        elseif (a.done or 0) ~= (b.done or 0) then return (a.done or 0) > (b.done or 0) end
        if (a.name or "") ~= (b.name or "") then return (a.name or "") < (b.name or "") end
        return (a.a or 0) < (b.a or 0)
    end)
    return out, total
end

function ns:ForgetAuction(key, rec)
    local c = self.db.chars[key]
    for i, r in ipairs(c and c.auctions or {}) do
        if r == rec then table.remove(c.auctions, i); self:Changed("auctions"); return true end
    end
end

function ns:ClearAuctions(view, who)
    for key, c in pairs(self.db.chars) do
        if not who or who == key then
            local keep = {}
            for _, r in ipairs(c.auctions or {}) do if r.st ~= view then keep[#keep + 1] = r end end
            c.auctions = keep
        end
    end
    self:Info("auctions", "Cleared the %s list.", view)
    self:Changed("auctions")
end

-- Listed now, and how the last one went: short lines for the item tooltip.
function ns:AuctionTipLines(id)
    local lines = {}
    if not self.db.vendorList then return lines end
    self:SweepAuctions()
    local last
    for key, c in pairs(self.db.chars) do
        local n, price = 0, 0
        for _, r in ipairs(c.auctions or {}) do
            if r.id == id then
                if r.st == "listed" then n, price = n + r.n, price + (r.price or 0)
                elseif (r.st == "sold" or r.st == "unsold") and (not last or (r.done or 0) > (last.done or 0)) then last = r end
            end
        end
        if n > 0 then lines[#lines + 1] = { "|cff7fb8ffOn auction:|r " .. self:CharLabel(key, true) .. " |cffffffff" .. n .. "|r", ns.FormatMoney(price) } end
    end
    if last then
        local each = last.st == "sold" and (last.real or last.price or 0) / last.n or Each(last)
        if each and each > 0 then
            lines[#lines + 1] = { last.st == "sold" and "|cff7fff7fLast one sold|r" or "|cffff9060Last one didn't sell|r",
                ns.FormatMoney(each) .. " each" }
        end
    end
    local v = self:OnVendorList(id)
    if v then lines[#lines + 1] = { "|cffffd100On your vendor list|r", (v.tries or 0) > 0 and ("|cffaaaaaaunsold " .. v.tries .. " " .. ns.Plural(v.tries, "time", "times") .. "|r") or " " } end
    return lines
end

function ns:PruneAuctions()
    local cutoff = time() - KEEP_DAYS * 86400
    for _, c in pairs(self.db.chars) do
        local list = c.auctions
        if list then
            local live, done = {}, {}
            for _, r in ipairs(list) do
                if r.st == "listed" or r.st == "ended" and (r.done or 0) >= time() - 31 * 86400 then live[#live + 1] = r
                elseif r.st ~= "ended" and (r.done or 0) >= cutoff then done[#done + 1] = r end
            end
            table.sort(done, function(x, y) return (x.done or 0) > (y.done or 0) end)
            for i = 1, math.min(KEEP_MAX, #done) do live[#live + 1] = done[i] end
            c.auctions = live
        end
    end
end

ns:On("PLAYER_ENTERING_WORLD", "auctions", function(_, isLogin, isReload)
    if not ns.db or not (isLogin or isReload) then return end
    C_Timer.After(5, function()
        ns.Try("auctions", ns.PruneAuctions, ns)
        ns.Try("vendorlist", ns.CheckVendorList, ns)
    end)
end)

-- For the self-test and the report.
function ns:AuctionStatus()
    local n = { listed = 0, ended = 0, sold = 0, unsold = 0, canceled = 0 }
    self:SweepAuctions()
    for _, c in pairs(self.db.chars) do for _, r in ipairs(c.auctions or {}) do n[r.st] = (n[r.st] or 0) + 1 end end
    local me = self:Me()
    return string.format("%d listed, %d waiting on mail, %d unsold, %d sold, %d on the vendor list; list read %s; this session: %d reads, %d posts, %d letters; prices read as %s",
        n.listed, n.ended, n.unsold, n.sold, ns.CountKeys(self.db.vendorList),
        me.lastAuctions and (ns.Ago(time() - me.lastAuctions) .. " ago") or "never on this character",
        AU.reads, AU.posts, AU.mails, self.db.auctionPer == "unit" and "per item" or "whole stack")
end

function ns:AuctionReport(out)
    out[#out + 1] = "Auctions: " .. self:AuctionStatus()
    local all = {}
    for key, c in pairs(self.db.chars) do for _, r in ipairs(c.auctions or {}) do all[#all + 1] = { key, r } end end
    table.sort(all, function(x, y) return (x[2].done or x[2].t or 0) > (y[2].done or y[2].t or 0) end)
    for i = 1, math.min(40, #all) do
        local r = all[i][2]
        out[#out + 1] = string.format("  %s #%s %s x%s %s price=%s real=%s got=%s%s%s%s", all[i][1], tostring(r.a), tostring(r.name),
            tostring(r.n), tostring(r.st), tostring(r.price), tostring(r.real), tostring(r.got), r.paid and " paid" or "",
            r.mailed and " mailed" or "", r.split and " split" or "")
    end
    for _, e in pairs(self.db.vendorList) do
        out[#out + 1] = string.format("  vendor list: %s, %s tries, %s each%s", tostring(e.name), tostring(e.tries), tostring(e.each), e.auto and "" or " (added by hand)")
    end
end
