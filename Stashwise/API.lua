-- Stashwise: a small, read-only door for other add-ons.
-- Last Watch uses it to put the guild bank character's bags, bank, mail and gold
-- on lastwatch.gg's Guild Bank page. Nothing here changes Stashwise's data.
local _, ns = ...

local API = {}
_G.StashwiseAPI = API
API.VERSION = 4

-- Which character is the guild bank (picked on the Settings tab). Returns the saved key or nil.
function API.GuildBankKey()
    local key = ns.db and ns.db.settings.guildBank
    if key and ns.db.chars[key] then return key end
end

-- Your characters, for another add-on's picker: { { key, name, class, level }, ... }
function API.Characters()
    local out = {}
    if not ns.db then return out end
    for key, c in pairs(ns.db.chars) do out[#out + 1] = { key = key, name = c.name or key, class = c.classFile, level = c.level } end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- Pick (or clear, with nil) the guild bank character. Same setting as Stashwise's Settings tab.
function API.SetGuildBank(key)
    if not ns.db then return false end
    if key and not ns.db.chars[key] then return false end
    ns.db.settings.guildBank = key
    ns:Info("api", key and ("Guild bank character set to " .. key .. " (from another add-on).") or "Guild bank character cleared (from another add-on).")
    API._Notify("picked")
    return true
end

-- True when you're logged in on the guild bank character right now.
function API.IsGuildBankHere()
    local key = API.GuildBankKey()
    if not key then return false end
    local me = ns.meKey or select(2, ns:Me())
    return key == me
end

-- How many of an item your characters hold (bags, bank, mail), leaving out the guild bank
-- character, since that's the guild's. Used by Handiwork's shopping list and smelting.
-- Returns total, list of { name, class, total, bags, bank, mail } (most first).
function API.ItemCount(itemID)
    if not ns.db or not itemID then return 0, {} end
    local gb = API.GuildBankKey()
    local total, list = 0, {}
    for _, h in ipairs(ns:Holders(itemID, false, true)) do
        if h.key ~= gb and not (ns.IsPartnerKey and ns.IsPartnerKey(h.key)) then
            local c = ns.db.chars[h.key] or {}
            total = total + h.total
            list[#list + 1] = { name = c.name or h.key, class = c.classFile, total = h.total,
                bags = h.bags, bank = h.bank, mail = h.mail, me = (h.key == ns.meKey) }
        end
    end
    return total, list
end

-- Items that kept coming back unsold from the auction house. Pass the item's name too for gear
-- with random stats. Returns nil, or { id, name, tries, each (last asking price for one, copper) }.
function API.OnVendorList(itemID, name)
    if not ns.db or not itemID then return nil end
    local e = ns:OnVendorList(itemID, name)
    return e and { id = e.id, name = e.name, tries = e.tries, each = e.each } or nil
end

-- What sold at the auction house, on all your characters, newest first. Pass an item id for one item, or nil for everything,
-- and how many to give back (50 if you don't say). Each: { id, name, n, each (copper for one), got (what reached your mailbox), at, char }.
-- Version 4. Worthwhile uses it to know what things really sell for.
function API.Sales(itemID, most)
    if not ns.db or not ns.Auctions then return {} end
    local out = {}
    for _, e in ipairs((ns:Auctions("sold"))) do
        local r = e.r
        if (not itemID or r.id == itemID) and (r.real or r.price) then
            local c, n = ns.db.chars[e.key] or {}, math.max(1, r.n or 1)
            out[#out + 1] = { id = r.id, name = r.name, n = n, each = math.floor((r.real or r.price) / n), got = r.got, at = r.done, char = c.name or e.key }
            if #out >= (most or 50) then break end
        end
    end
    return out
end
-- fn(sale) the moment something sells.
local buyers = {}
function API.OnSold(fn) if type(fn) == "function" then buyers[#buyers + 1] = fn end end
function API._Sold(r)
    if not r.id then return end
    local n = math.max(1, r.n or 1)
    for _, fn in ipairs(buyers) do
        ns.Try("api", fn, { id = r.id, name = r.name, n = n, each = (r.real or r.price) and math.floor((r.real or r.price) / n) or nil, got = r.got, at = r.done })
    end
end

function API.OpenSettings() if ns.OpenTab then ns.OpenTab("settings") end end

-- Everything the guild bank character holds, with one entry per item:
-- { id, name, n (total), bags, bank, mail }. Bank counts are from the last bank visit.
function API.GuildBank()
    local key = API.GuildBankKey()
    if not key then return nil end
    local c = ns.db.chars[key]
    local items = {}
    local function add(t, where)
        for id, n in pairs(t or {}) do
            if type(id) == "number" and type(n) == "number" and n > 0 then
                local e = items[id]
                if not e then e = { id = id, n = 0 }; items[id] = e end
                e.n = e.n + n
                e[where] = (e[where] or 0) + n
            end
        end
    end
    add(c.bags, "bags"); add(c.bank, "bank"); add(c.mail, "mail")
    local list = {}
    for id, e in pairs(items) do
        e.name = ns:ItemName(id)
        list[#list + 1] = e
    end
    table.sort(list, function(a, b) return (a.name or "") < (b.name or "") end)
    return {
        key = key, name = c.name, realm = c.realm, class = c.classFile, level = c.level,
        gold = c.gold or 0, items = list,
        bagsRead = c.lastBags, bankRead = c.lastBank, mailRead = c.lastMail, seen = c.lastSeen,
    }
end

-- Called when the guild bank changes, so Last Watch can refresh its website copy.
local watchers = {}
function API.OnGuildBankChanged(fn) watchers[#watchers + 1] = fn end
local function Notify(what)
    for _, fn in ipairs(watchers) do ns.Try("api", fn, what) end
end
API._Notify = Notify

ns:WhenReady(function()
    if ns.OnChange then
        ns:OnChange(function(what)
            if API.GuildBankKey() == ns.meKey and (what == "bags" or what == "bank" or what == "mail" or what == "char") then
                ns:Debounce("apiBank", 3, function() Notify(what) end)
            end
        end)
    end
end)
