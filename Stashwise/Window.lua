-- Stashwise: the main window (Items, Characters, Quests, Upgrades, Auctions, Worth,
-- Settings, Debug), the tab on Blizzard's backpack and the minimap button.
local _, ns = ...
local UI = ns.UI

local frame
local pages, tabs = {}, {}
local current = "items"

local PAGE_ORDER = {
    { key = "items", label = "Items" },
    { key = "chars", label = "Characters" },
    { key = "quests", label = "Quests" },
    { key = "recipes", label = "Recipes" },
    { key = "upgrades", label = "Upgrades" },
    { key = "auctions", label = "Auctions" },
    { key = "worth", label = "Worth" },
    { key = "sharing", label = "Sharing" },
    { key = "settings", label = "Settings" },
    { key = "debug", label = "Debug" },
}
local builders = {}

local function SortedCharKeys()
    local keys = {}
    for key in pairs(ns.db.chars) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b)
        if a == ns.meKey then return true elseif b == ns.meKey then return false end
        return a < b
    end)
    return keys
end

---------------------------------------------------------------------------
-- Items
---------------------------------------------------------------------------
builders.items = function(page)
    local state = { search = "", char = "ALL", place = "ALL" }

    local search = UI.Search(page, 200, function(text)
        state.search = (text or ""):lower()
        page:Refresh()
    end)
    search:SetPoint("TOPLEFT", 8, -4)

    local charDrop = UI.Dropdown(page, 170, function()
        local out = { { text = "All characters", value = "ALL" } }
        for _, key in ipairs(SortedCharKeys()) do
            local c = ns.db.chars[key]
            out[#out + 1] = { text = ns:CharLabel(key) .. " |cffaaaaaa" .. (c.level or "?") .. "|r", value = key }
        end
        ns:Index()
        local pkeys = {}
        for key in pairs(ns.partnerChars or {}) do pkeys[#pkeys + 1] = key end
        table.sort(pkeys)
        for _, key in ipairs(pkeys) do
            local c = ns:GetChar(key)
            out[#out + 1] = { text = ns:CharLabel(key) .. " |cffaaaaaa" .. (c.level or "?") .. "|r", value = key }
        end
        return out
    end, function() return state.char end, function(v) state.char = v; page:Refresh() end)
    charDrop:SetPoint("LEFT", search, "RIGHT", 12, 0)

    local placeDrop = UI.Dropdown(page, 120, function()
        return { { text = "Everywhere", value = "ALL" }, { text = "Bags", value = "bags" }, { text = "Bank", value = "bank" },
            { text = "Mail", value = "mail" }, { text = "Worn", value = "equip" } }
    end, function() return state.place end, function(v) state.place = v; page:Refresh() end)
    placeDrop:SetPoint("LEFT", charDrop, "RIGHT", 8, 0)

    local countText = UI.Text(page, "GameFontDisableSmall")
    countText:SetPoint("TOPRIGHT", -10, -9)

    local hint = UI.Text(page, "GameFontDisableSmall",
        "Shift-click: link in chat.   Right-click: keep it (Stashwise warns before Sell All Junk sells it).")
    hint:SetPoint("BOTTOMLEFT", 8, 4)

    local list = UI.List(page, 24, function(row)
        UI.ItemRowParts(row)
        row.name:SetWidth(230)
        row.mid:SetPoint("LEFT", 270, 0)
        row.mid:SetPoint("RIGHT", -104, 0)
        row.ask = UI.AskButton(row)
        row.ask:SetPoint("RIGHT", -52, 0)
        row:SetScript("OnClick", function(self, button)
            local it = self.item
            if not it then return end
            if button == "RightButton" then
                ns:ToggleProtected(it.id)
                page:Refresh()
            elseif IsModifiedClick and IsModifiedClick("CHATLINK") or IsShiftKeyDown() then
                local _, link = ns.GetItemInfo(it.id)
                UI.InsertLink(link)
            end
        end)
    end, function(row, it)
        row.icon:SetTexture(ns.ItemIcon(it.id))
        local qn = UI.QualityName(it.id)
        row.name:SetText((ns.db.protected[it.id] and (UI.BLUE .. "[kept]|r ") or "") .. qn)
        row.right:SetText("|cffffffff" .. it.count .. "|r")
        local parts = {}
        for i, h in ipairs(it.holders) do
            if i > 3 then parts[#parts + 1] = "+" .. (#it.holders - 3); break end
            parts[#parts + 1] = ns:CharLabel(h.key) .. " |cffcccccc" .. h.n .. "|r"
        end
        row.mid:SetText(table.concat(parts, "   "))
        local acc = ns:PartnerHolding(it.id)
        row.ask:SetAsk(acc, it.id, 0, nil)
    end)
    list:SetPoint("TOPLEFT", 4, -34)
    list:SetPoint("BOTTOMRIGHT", -4, 22)

    function page:Refresh()
        charDrop:Refresh(); placeDrop:Refresh()
        local items = {}
        local s = state.search
        for id, e in pairs(ns:Index()) do
            local count, holders = 0, {}
            for key, b in pairs(e.by) do
                if state.char == "ALL" or key == state.char then
                    local n = (state.place == "ALL") and b.total or (b[state.place] or 0)
                    if n > 0 then
                        count = count + n
                        holders[#holders + 1] = { key = key, n = n }
                    end
                end
            end
            if count > 0 and not (s == "" and ns:IsEveryday(id)) then
                local name = ns:ItemName(id)
                if s == "" or name:lower():find(s, 1, true) then
                    table.sort(holders, function(a, b) return a.n > b.n end)
                    items[#items + 1] = { id = id, name = name, count = count, holders = holders }
                end
            end
        end
        table.sort(items, function(a, b) return a.name < b.name end)
        countText:SetText(#items .. " " .. ns.Plural(#items, "item", "items"))
        list:SetItems(items)
    end
end

---------------------------------------------------------------------------
-- Recipes
---------------------------------------------------------------------------
local VERDICT = {
    send = "|cff7fff7fSend to %s|r",
    learnHere = "|cff7fff7f%s can learn it now|r",
    later = "|cffffd100Keep for %s|r",
    known = "|cff888888Everyone who could already knows it|r",
    nobody = "|cff888888None of your characters has %s|r",
}

builders.recipes = function(page)
    local state = { view = "handout", prof = "ALL", search = "", hideKnown = true }

    local viewDrop = UI.Dropdown(page, 190, function()
        return { { text = "Recipe scrolls to hand out", value = "handout" }, { text = "Who knows what", value = "known" } }
    end, function() return state.view end, function(v) state.view = v; page:Refresh() end)
    viewDrop:SetPoint("TOPLEFT", 8, -6)

    local search = UI.Search(page, 150, function(text)
        state.search = (text or ""):lower()
        page:Refresh()
    end, "Search recipes...")
    search:SetPoint("LEFT", viewDrop, "RIGHT", 14, 0)

    local profDrop = UI.Dropdown(page, 140, function()
        local seen, out = {}, { { text = "All professions", value = "ALL" } }
        for _, c in pairs(ns.db.chars) do
            for _, p in ipairs(c.profs or {}) do seen[p.name] = true end
        end
        local names = {}
        for n in pairs(seen) do names[#names + 1] = n end
        table.sort(names)
        for _, n in ipairs(names) do out[#out + 1] = { text = n, value = n } end
        return out
    end, function() return state.prof end, function(v) state.prof = v; page:Refresh() end)
    profDrop:SetPoint("LEFT", search, "RIGHT", 8, 0)

    local hideKnown = UI.Check(page, "Hide ones nobody needs", function() return state.hideKnown end,
        function(v) state.hideKnown = v; page:Refresh() end, "Hide scrolls every character who could use them already knows.")
    hideKnown:SetPoint("LEFT", profDrop, "RIGHT", 10, 0)

    local countText = UI.Text(page, "GameFontNormalSmall")
    countText:SetPoint("BOTTOMRIGHT", -10, 4)

    local hint = UI.Text(page, "GameFontDisableSmall")
    hint:SetPoint("BOTTOMLEFT", 8, 4)
    hint:SetPoint("RIGHT", countText, "LEFT", -12, 0)
    hint:SetJustifyH("LEFT")

    local list = UI.List(page, 38, function(row)
        UI.ItemRowParts(row)
        row.name:ClearAllPoints()
        row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -1)
        row.name:SetPoint("RIGHT", -230, 0)
        row.sub = UI.Text(row, "GameFontHighlightSmall")
        row.sub:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, 1)
        row.sub:SetPoint("RIGHT", -230, 0)
        row.sub:SetJustifyH("LEFT")
        row.name:SetJustifyH("LEFT")
        row.right:ClearAllPoints()
        row.right:SetPoint("RIGHT", -10, 0)
        row.right:SetWidth(220)
        row.right:SetJustifyH("RIGHT")
        row:SetScript("OnClick", function(self)
            local it = self.item
            if it and it.id and (IsModifiedClick and IsModifiedClick("CHATLINK") or IsShiftKeyDown()) then
                local _, link = ns.GetItemInfo(it.id)
                UI.InsertLink(link)
            end
        end)
    end, function(row, it)
        if it.empty then
            row.icon:Hide(); row.name:SetText("|cffaaaaaa" .. it.text .. "|r"); row.sub:SetText(""); row.right:SetText("")
            return
        end
        row.icon:Show()
        if it.kind == "handout" then
            row.icon:SetTexture(ns.ItemIcon(it.id))
            row.name:SetText(UI.QualityName(it.id) .. "  |cffaaaaaa" .. it.prof .. (it.req and (" " .. it.req) or "") .. "|r")
            local on = {}
            for _, h in ipairs(it.holders) do
                local where = (h.bank > 0 and "bank") or (h.mail > 0 and "mail") or "bags"
                on[#on + 1] = ns:CharLabel(h.key) .. "'s " .. where .. (h.n > 1 and (" x" .. h.n) or "")
            end
            local others = {}
            for i, t in ipairs(it.targets) do
                if i > 1 and t.status ~= "known" then
                    others[#others + 1] = ns:CharLabel(t.key) .. (t.status == "later" and (" |cffaaaaaa(at " .. t.need .. ")|r") or "")
                end
            end
            row.sub:SetText("|cffaaaaaaOn|r " .. table.concat(on, ", ")
                .. (#others > 0 and ("   |cffaaaaaaalso:|r " .. table.concat(others, ", ")) or ""))
            local who = it.best and ns:CharLabel(it.best.key, true) or ""
            local extra = (it.verdict == "later" and it.best) and (" |cffaaaaaa(at " .. it.best.need .. ", has " .. it.best.rank .. ")|r") or ""
            local unread = (it.best and it.best.unread and it.verdict ~= "known") and " |cffaaaaaa?|r" or ""
            row.right:SetText(string.format(VERDICT[it.verdict], it.verdict == "nobody" and it.prof or who) .. extra .. unread)
        else
            row.icon:SetTexture(it.product and ns.ItemIcon(it.product) or 134939)
            row.name:SetText("|cffffffff" .. it.name .. "|r  |cffaaaaaa" .. it.prof .. "|r")
            local who = {}
            for _, key in ipairs(it.knownBy) do who[#who + 1] = ns:CharLabel(key) end
            row.sub:SetText("|cffaaaaaaKnown by|r " .. table.concat(who, ", "))
            row.right:SetText(it.canMake > 0 and ("|cff7fff7fcan make " .. it.canMake .. "|r |cffaaaaaawith everyone's materials|r")
                or "|cffaaaaaanot enough materials|r")
        end
    end)
    list:SetPoint("TOPLEFT", 4, -36)
    list:SetPoint("BOTTOMRIGHT", -4, 22)

    local function CanMake(r)
        local n
        for id, qty in pairs(r.reagents or {}) do
            local have = ns:Count(id, false, true)
            local k = math.floor(have / math.max(1, qty))
            n = n and math.min(n, k) or k
        end
        return n or 0
    end

    function page:Refresh()
        viewDrop:Refresh(); profDrop:Refresh(); hideKnown:Refresh()
        hideKnown:SetShown(state.view == "handout")
        local items, s = {}, state.search
        local function match(name, prof)
            return (state.prof == "ALL" or prof == state.prof) and (s == "" or name:lower():find(s, 1, true))
        end
        if state.view == "handout" then
            local waiting = 0
            for _, r in ipairs(ns:RecipesToHandOut()) do
                if match(r.name, r.prof) and not (state.hideKnown and (r.verdict == "known" or r.verdict == "nobody")) then
                    r.kind = "handout"
                    items[#items + 1] = r
                    if r.verdict == "send" or r.verdict == "learnHere" then waiting = waiting + 1 end
                end
            end
            countText:SetText(waiting .. " ready to learn")
            if #items == 0 then
                items[1] = { empty = true, text = "No recipe scrolls waiting. Any recipe, pattern, plans, formula or schematic on your characters shows up here." }
            end
            hint:SetText("Open each profession once on each character so Stashwise knows its recipes.  |cffaaaaaa?|r = not read yet.  Shift-click: link.")
        else
            for _, e in pairs(ns:RecipeIndex().byName) do
                if match(e.name, e.prof) then
                    local keys = {}
                    for key in pairs(e.knownBy) do keys[#keys + 1] = key end
                    table.sort(keys)
                    items[#items + 1] = { kind = "known", id = e.product, name = e.name, prof = e.prof, product = e.product,
                        knownBy = keys, canMake = CanMake(e) }
                end
            end
            table.sort(items, function(a, b)
                if a.prof ~= b.prof then return a.prof < b.prof end
                return a.name < b.name
            end)
            countText:SetText(#items .. " " .. ns.Plural(#items, "recipe", "recipes"))
            if #items == 0 then
                items[1] = { empty = true, text = "No recipes read yet. Open a profession window on each character once and its recipes appear here." }
            end
            hint:SetText("Counts use every character's bags, bank and mail.   Shift-click: link the item it makes.")
        end
        list:SetItems(items)
    end
end

---------------------------------------------------------------------------
-- Characters
---------------------------------------------------------------------------
builders.chars = function(page)
    local totalText = UI.Text(page, "GameFontNormal")
    totalText:SetPoint("TOPLEFT", 8, -6)
    local note = UI.Text(page, "GameFontDisableSmall",
        "Rested is estimated from when you logged off (inn: 5% of a level per 8 hours, up to 150%).")
    note:SetPoint("BOTTOMLEFT", 8, 4)

    local list = UI.List(page, 46, function(row)
        row.name = UI.Text(row, "GameFontNormal")
        row.name:SetPoint("TOPLEFT", 8, -5)
        row.sub = UI.Text(row, "GameFontHighlightSmall")
        row.sub:SetPoint("TOPLEFT", 8, -24)
        row.sub:SetWidth(240)
        row.sub:SetWordWrap(false)
        row.gold = UI.Text(row, "GameFontHighlight")
        row.gold:SetPoint("TOPLEFT", 250, -5)
        row.bags = UI.Text(row, "GameFontHighlightSmall")
        row.bags:SetPoint("TOPLEFT", 250, -24)
        row.rested = UI.Text(row, "GameFontHighlightSmall")
        row.rested:SetPoint("TOPLEFT", 400, -5)
        row.bank = UI.Text(row, "GameFontHighlightSmall")
        row.bank:SetPoint("TOPLEFT", 400, -24)
        row.del = UI.Button(row, "Remove", 70, 20, function(self)
            local key = self:GetParent().item and self:GetParent().item.key
            if not key then return end
            if self.armed == key then
                ns.db.chars[key] = nil
                ns:Info("data", "Removed %s from Stashwise.", key)
                ns:Changed("chars")
                self.armed = nil
                page:Refresh()
            else
                self.armed = key
                self:SetText("Sure?")
                C_Timer.After(3, function() self.armed = nil; self:SetText("Remove") end)
            end
        end)
        row.del:SetPoint("RIGHT", -6, 0)
        row:SetScript("OnEnter", function(self)
            local c = self.item and ns.db.chars[self.item.key]
            if not c then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(ns:CharLabel(self.item.key))
            for _, p in ipairs(c.profs or {}) do
                GameTooltip:AddDoubleLine(p.name, (p.rank or "?") .. "/" .. (p.max or "?"), 1, 1, 1, 1, 1, 1)
            end
            if c.lastSeen then GameTooltip:AddLine("Last played " .. ns.Ago(time() - c.lastSeen) .. " ago", 0.7, 0.7, 0.7) end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, it)
        local c = ns.db.chars[it.key]
        row.del:SetShown(it.key ~= ns.meKey)
        row.name:SetText(ns:CharLabel(it.key) .. "  |cffffffff" .. (c.level or "?") .. "|r"
            .. (it.key == ns.meKey and "  |cffaaaaaa(you)|r" or ""))
        local profs = {}
        for _, p in ipairs(c.profs or {}) do
            local book = c.recipes and c.recipes[p.name]
            local n = 0
            if book then for _ in pairs(book.list or {}) do n = n + 1 end end
            local recipes = book and (" |cff888888(" .. n .. " " .. ns.Plural(n, "recipe", "recipes") .. ")|r") or ""
            profs[#profs + 1] = p.name .. " " .. (p.rank or "?") .. recipes
        end
        row.sub:SetText("|cffaaaaaa" .. ((#profs > 0) and table.concat(profs, ", ") or "No professions read yet") .. "|r")
        row.gold:SetText(ns.FormatMoney(c.gold or 0))
        if c.bagSlots then
            local color = (c.bagFree or 0) < 4 and "|cffff6060" or "|cffffffff"
            row.bags:SetText("Bags: " .. color .. (c.bagFree or 0) .. "|r free of " .. c.bagSlots)
        else
            row.bags:SetText("|cffaaaaaaBags not read yet|r")
        end
        local pct, toFull, resting = ns.RestedNow(c)
        if pct then
            local full = toFull > 0 and ("full in " .. ns.Ago(toFull)) or "|cff7fff7ffull|r"
            row.rested:SetText(string.format("Rested: |cff7fb8ff%d%%|r of a level, %s%s", math.floor(pct * 100 + 0.5),
                full, resting and "" or " |cffff9060(not in an inn)|r"))
        else
            row.rested:SetText((c.level and c.maxLevel and c.level >= c.maxLevel) and "|cffaaaaaaMax level|r" or "")
        end
        if c.lastBank then
            row.bank:SetText("|cffaaaaaaBank read " .. ns.Ago(time() - c.lastBank) .. " ago|r")
        else
            row.bank:SetText("|cffff7060Visit a banker once so Stashwise can see this bank|r")
        end
    end)
    list:SetPoint("TOPLEFT", 4, -28)
    list:SetPoint("BOTTOMRIGHT", -4, 22)

    function page:Refresh()
        local items, gold = {}, 0
        for _, key in ipairs(SortedCharKeys()) do
            items[#items + 1] = { key = key }
            gold = gold + (ns.db.chars[key].gold or 0)
        end
        totalText:SetText(#items .. " " .. ns.Plural(#items, "character", "characters") .. "     Gold on all: " .. ns.FormatMoney(gold))
        list:SetItems(items)
    end
end

---------------------------------------------------------------------------
-- Quests
---------------------------------------------------------------------------
local function HeaderRow(text) return { header = true, text = text } end

builders.quests = function(page)
    local refresh = UI.Button(page, "Check again", 110, 22, function()
        ns:RefreshQuests(); page:Refresh()
    end)
    refresh:SetPoint("TOPRIGHT", -8, -4)
    local intro = UI.Text(page, "GameFontHighlightSmall",
        "Quest items your characters already have somewhere else, so you can fetch them instead of farming.")
    intro:SetPoint("TOPLEFT", 8, -9)
    intro:SetPoint("RIGHT", refresh, "LEFT", -8, 0)

    local list = UI.List(page, 24, function(row)
        UI.ItemRowParts(row)
        row.name:SetPoint("RIGHT", -8, 0)
        row.name:SetWordWrap(false)
        row.head = UI.Text(row, "GameFontNormal")
        row.head:SetPoint("LEFT", 6, 0)
        row.ask = UI.AskButton(row)
        row.ask:SetPoint("RIGHT", -6, 0)
    end, function(row, it)
        row.name:SetPoint("RIGHT", it.askAcc and -56 or -8, 0)
        row.ask:SetAsk(it.askAcc, it.id, it.askQty, it.askFor)
        if it.header then
            row.icon:Hide(); row.name:Hide(); row.right:SetText("")
            row.head:SetText(it.text); row.head:Show()
        else
            row.head:Hide(); row.icon:Show(); row.name:Show()
            row.icon:SetTexture(it.id and ns.ItemIcon(it.id) or 134400)
            row.name:SetText(it.text)
            row.right:SetText("")
        end
    end)
    list:SetPoint("TOPLEFT", 4, -32)
    list:SetPoint("BOTTOMRIGHT", -4, 6)

    function page:Refresh()
        local me, myKey = ns:Me()
        local items = {}
        items[#items + 1] = HeaderRow("This character: " .. ns:CharLabel(myKey))
        local matched = {}
        for _, m in ipairs(ns:MyQuestMatches()) do
            matched[m.need] = true
            local askAcc
            local ownN = 0
            for _, src in ipairs(m.sources) do if not ns.IsPartnerKey(src.key) then ownN = ownN + src.total end end
            if ownN < (m.need.req - m.need.have) then askAcc = ns:PartnerHolding(m.need.itemID) end
            items[#items + 1] = { id = m.need.itemID, text = ns.NeedLine(m), tip = ns.NeedLine(m),
                askAcc = askAcc, askQty = math.max(0, m.need.req - m.need.have - ownN), askFor = m.need.title }
        end
        local farm = 0
        for _, need in ipairs(me.quests or {}) do
            if not matched[need] then
                farm = farm + 1
                items[#items + 1] = { id = need.itemID, tip = need.title,
                    text = string.format("|cffaaaaaa%s: %d more %s - none stored on any character|r",
                        need.title or "?", need.req - need.have, need.name) }
            end
        end
        if #(me.quests or {}) == 0 then
            items[#items + 1] = { text = "|cffaaaaaaNo quests asking for items right now.|r" }
        end
        local others = ns:OthersNeedFromMe()
        items[#items + 1] = HeaderRow("Your other characters need from you")
        if #others == 0 then
            items[#items + 1] = { text = "|cffaaaaaaNothing. (Each character's quests are read when you log in on them.)|r" }
        end
        for _, m in ipairs(others) do
            items[#items + 1] = { id = m.itemID,
                text = string.format("%s: |cffffd100%s|r needs %d %s. You have |cffffffff%d|r (%s).",
                    ns:CharLabel(m.forKey), m.need.title or "?", m.need.req - m.need.have, m.need.name, m.have,
                    ns:HolderText({ bags = m.mine.bags or 0, bank = m.mine.bank or 0, mail = m.mine.mail or 0 })) }
        end
        list:SetItems(items)
    end
end

---------------------------------------------------------------------------
-- Upgrades
---------------------------------------------------------------------------
builders.upgrades = function(page)
    local intro = UI.Text(page, "GameFontHighlightSmall",
        "Gear on one character that another could wear, and gear your characters can craft for each other. Soulbound items only count for their owner.")
    intro:SetPoint("TOPLEFT", 8, -8)
    local status = UI.Text(page, "GameFontDisableSmall")
    status:SetPoint("BOTTOMLEFT", 8, 4)

    local list = UI.List(page, 30, function(row)
        UI.ItemRowParts(row)
        row.name:SetWidth(200)
        row.mid:SetPoint("LEFT", 236, 0)
        row.mid:SetPoint("RIGHT", -250, 0)
        row.right:SetWidth(240)
        row:SetScript("OnClick", function(self)
            if self.item and IsShiftKeyDown() then UI.InsertLink(self.item.link) end
        end)
    end, function(row, u)
        row.icon:SetTexture(ns.ItemIcon(u.id))
        row.name:SetText(UI.QualityName(u.id, u.link))
        local when = u.now and "" or (" |cffff9060at level " .. u.minLevel .. "|r")
        row.mid:SetText(string.format("for %s |cffaaaaaa%s|r  ilvl |cff7fff7f%d|r vs %d%s",
            ns:CharLabel(u.wearer), u.slot, u.ilvl, u.oldLvl, when))
        if u.crafted then
            local maker = (u.makers[1] == u.wearer) and "they can make it" or (ns:CharLabel(u.makers[1], true) .. " can make it")
            local mats = (u.canMake > 0) and "|cff7fff7fmaterials on hand|r"
                or ("|cffff9060short " .. #u.short .. " " .. ns.Plural(#u.short, "material", "materials") .. "|r")
            row.right:SetText("|cff7fb8ff" .. maker .. "|r  " .. mats)
            return
        end
        local who = (u.holder == u.wearer) and "their own " or (ns:CharLabel(u.holder) .. "'s ")
        row.right:SetText("in " .. who .. (ns.PLACE_LABEL[u.where] or u.where):lower())
    end)
    list:SetPoint("TOPLEFT", 4, -28)
    list:SetPoint("BOTTOMRIGHT", -4, 22)

    function page:Refresh()
        local ups, loading = ns:FindUpgrades()
        list:SetItems(ups)
        local s = #ups .. " " .. ns.Plural(#ups, "upgrade", "upgrades") .. " found."
        if loading > 0 then s = s .. " Some items are still loading; this refreshes in a moment." end
        status:SetText(s)
        if loading > 0 and not page.retry then
            page.retry = true
            C_Timer.After(2, function() page.retry = nil; if page:IsShown() then page:Refresh() end end)
        end
    end
end

---------------------------------------------------------------------------
-- Worth
---------------------------------------------------------------------------
builders.worth = function(page)
    local source = UI.Text(page, "GameFontHighlightSmall")
    source:SetPoint("TOPLEFT", 8, -8)
    source:SetPoint("RIGHT", -8, 0)

    local list = UI.List(page, 24, function(row)
        UI.ItemRowParts(row)
        row.name:SetWidth(240)
        row.mid:SetPoint("LEFT", 280, 0)
        row.mid:SetPoint("RIGHT", -110, 0)
        row.head = UI.Text(row, "GameFontNormal")
        row.head:SetPoint("LEFT", 6, 0)
    end, function(row, it)
        if it.header then
            row.icon:Hide(); row.name:Hide(); row.mid:SetText(""); row.right:SetText("")
            row.head:SetText(it.text); row.head:Show()
            return
        end
        row.head:Hide(); row.icon:Show(); row.name:Show()
        if it.charKey then
            row.icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_02")
            row.name:SetText(ns:CharLabel(it.charKey))
            row.mid:SetText("|cffaaaaaa" .. it.note .. "|r")
            row.right:SetText(ns.FormatMoney(it.value))
        else
            row.icon:SetTexture(ns.ItemIcon(it.id))
            row.name:SetText(UI.QualityName(it.id) .. " |cffaaaaaax" .. it.count .. "|r")
            row.mid:SetText(ns:CharLabel(it.key) .. " |cffaaaaaa" .. it.place .. (it.kind == "vendor" and ", vendor price" or "") .. "|r")
            row.right:SetText(ns.FormatMoney(it.value))
        end
    end)
    list:SetPoint("TOPLEFT", 4, -28)
    list:SetPoint("BOTTOMRIGHT", -4, 6)

    function page:Refresh()
        if ns.HasAuctionator() then
            source:SetText("Prices from your Auctionator scans (vendor price where there is no auction price). Worn gear isn't counted.")
        else
            source:SetText("|cffff9060Auctionator isn't installed, so these are vendor prices.|r Install it and run a Full Scan for auction values.")
        end
        local byChar, stacks = {}, {}
        for id, e in pairs(ns:Index()) do
            local unit, kind = ns.UnitValue(id)
            if unit and unit > 0 then
                for key, b in pairs(e.by) do
                    for _, place in ipairs({ "bags", "bank", "mail" }) do
                        local n = b[place] or 0
                        if n > 0 then
                            local v = unit * n
                            byChar[key] = (byChar[key] or 0) + v
                            stacks[#stacks + 1] = { id = id, key = key, count = n, value = v, kind = kind,
                                place = ns.PLACE_LABEL[place]:lower() }
                        end
                    end
                end
            end
        end
        table.sort(stacks, function(a, b) return a.value > b.value end)
        local items = { { header = true, text = "Each character's stored goods" } }
        local total = 0
        for _, key in ipairs(SortedCharKeys()) do
            local v = byChar[key] or 0
            total = total + v
            local top
            for _, s in ipairs(stacks) do if s.key == key then top = s; break end end
            items[#items + 1] = { charKey = key, value = v,
                note = top and ("most valuable: " .. ns:ItemName(top.id) .. " x" .. top.count) or "nothing priced" }
        end
        items[#items + 1] = { header = true, text = "Most valuable stacks  |cffaaaaaa(all characters: " .. ns.FormatMoney(total) .. ")|r" }
        for i = 1, math.min(40, #stacks) do items[#items + 1] = stacks[i] end
        list:SetItems(items)
    end
end

---------------------------------------------------------------------------
-- Auctions: listed, waiting on mail, didn't sell, vendor list, sold
---------------------------------------------------------------------------
local AUCTION_VIEWS = {
    { key = "listed", label = "Listed" },
    { key = "ended", label = "Check mail" },
    { key = "unsold", label = "Didn't sell" },
    { key = "vendor", label = "Vendor list" },
    { key = "sold", label = "Sold" },
}
local AUCTION_EMPTY = {
    listed = "Nothing up for sale. Post something, or open the auction house on each character once, and it shows up here.",
    ended = "Nothing waiting. When an auction's time runs out, it sits here until that character opens a mailbox.",
    unsold = "Nothing has come back unsold.",
    vendor = "Nothing here. Things that keep not selling are added by themselves.",
    sold = "No sales yet.",
}

builders.auctions = function(page)
    local state = { view = "listed", char = "ALL", search = "" }
    local views = {}
    local who = function() return state.char ~= "ALL" and state.char or nil end

    -- The five lists, with how many are in each
    local prev
    for _, v in ipairs(AUCTION_VIEWS) do
        local b = CreateFrame("Button", nil, page)
        b:SetSize(140, 40)
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 6, 0) else b:SetPoint("TOPLEFT", 8, -4) end
        prev = b
        local bg = b:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(); bg:SetColorTexture(1, 1, 1, 0.05)
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(); hl:SetColorTexture(1, 0.82, 0, 0.12)
        b.sel = b:CreateTexture(nil, "ARTWORK")
        b.sel:SetPoint("BOTTOMLEFT"); b.sel:SetPoint("BOTTOMRIGHT"); b.sel:SetHeight(2)
        b.sel:SetColorTexture(1, 0.82, 0, 0.9)
        b.top = UI.Text(b, "GameFontNormal")
        b.top:SetPoint("TOP", 0, -6)
        b.sub = UI.Text(b, "GameFontHighlightSmall")
        b.sub:SetPoint("BOTTOM", 0, 6)
        b:SetScript("OnClick", function() state.view = v.key; page:Refresh() end)
        views[v.key] = b
    end

    local search = UI.Search(page, 180, function(text)
        state.search = (text or ""):lower()
        page:Refresh()
    end)
    search:SetPoint("TOPLEFT", 14, -52)
    local charDrop = UI.Dropdown(page, 160, function()
        local out = { { text = "All characters", value = "ALL" } }
        for _, key in ipairs(SortedCharKeys()) do out[#out + 1] = { text = ns:CharLabel(key), value = key } end
        return out
    end, function() return state.char end, function(v) state.char = v; page:Refresh() end)
    charDrop:SetPoint("LEFT", search, "RIGHT", 10, 0)

    local after = UI.Dropdown(page, 130, function()
        return { { text = "2 tries", value = 2 }, { text = "3 tries", value = 3 }, { text = "4 tries", value = 4 },
            { text = "5 tries", value = 5 }, { text = "never", value = 0 } }
    end, function() return ns.db.settings.vendorAfter end, function(v)
        ns.db.settings.vendorAfter = v
        ns:CheckVendorList(); page:Refresh()
    end)
    after:SetPoint("TOPRIGHT", -10, -52)
    local afterLbl = UI.Text(page, "GameFontHighlightSmall", "Add things that don't sell after")
    afterLbl:SetPoint("RIGHT", after, "LEFT", -8, 0)

    local clear
    clear = UI.Button(page, "Clear this list", 120, 22, function(self)
        if self.armed == state.view then
            self.armed = nil
            self:SetText("Clear this list")
            ns:ClearAuctions(state.view, who())
            page:Refresh()
        else
            local view = state.view
            self.armed = view
            self:SetText("Sure?")
            C_Timer.After(3, function() if self.armed == view then self.armed = nil; self:SetText("Clear this list") end end)
        end
    end)
    clear:SetPoint("TOPRIGHT", -10, -52)

    -- Column headings
    local function Head(x, right)
        local h = UI.Text(page, "GameFontDisableSmall")
        if right then h:SetPoint("TOPRIGHT", x, -82); h:SetJustifyH("RIGHT") else h:SetPoint("TOPLEFT", x, -82) end
        return h
    end
    local hItem, hWho, hPrice, hEach, hWhen = Head(36), Head(296), Head(-268, true), Head(-160, true), Head(-22, true)
    hItem:SetText("Item")

    local foot = UI.Text(page, "GameFontNormalSmall")
    foot:SetPoint("BOTTOMRIGHT", -10, 4)
    local hint = UI.Text(page, "GameFontDisableSmall")
    hint:SetPoint("BOTTOMLEFT", 8, 4)
    hint:SetPoint("RIGHT", foot, "LEFT", -12, 0)
    hint:SetWordWrap(false)

    local list = UI.List(page, 26, function(row)
        UI.ItemRowParts(row)
        row.name:SetWidth(250)
        row.mid:SetPoint("LEFT", 292, 0)
        row.mid:SetWidth(110)
        row.price = UI.Text(row, "GameFontHighlight")
        row.price:SetPoint("RIGHT", -252, 0)
        row.price:SetJustifyH("RIGHT")
        row.each = UI.Text(row, "GameFontHighlightSmall")
        row.each:SetPoint("RIGHT", -144, 0)
        row.each:SetJustifyH("RIGHT")
        row.empty = UI.Text(row, "GameFontHighlight")
        row.empty:SetPoint("LEFT", 8, 0)
        row:SetScript("OnClick", function(self, button)
            local it = self.item
            if not it or it.empty then return end
            if button == "RightButton" then
                if it.v then ns:RemoveFromVendorList(it.v.id, it.v.name)
                elseif state.view == "unsold" then
                    if it.id then ns:AddToVendorList(it.id, it.r.name) end
                elseif state.view ~= "listed" then ns:ForgetAuction(it.key, it.r) end
                GameTooltip:Hide()
                page:Refresh()
            elseif it.id and (IsModifiedClick and IsModifiedClick("CHATLINK") or IsShiftKeyDown()) then
                local _, link = ns.GetItemInfo(it.link or it.id)
                UI.InsertLink(it.link or link)
            end
        end)
    end, function(row, it)
        row.empty:SetShown(it.empty and true or false)
        for _, k in ipairs({ "icon", "name", "mid", "price", "each", "right" }) do row[k]:SetShown(not it.empty) end
        if it.empty then row.empty:SetText("|cffaaaaaa" .. it.empty .. "|r"); return end
        row.icon:SetTexture(it.id and ns.ItemIcon(it.id) or 134400)
        if it.v then
            local v = it.v
            row.name:SetText(UI.QualityName(v.id))
            if it.shown ~= v.name then row.name:SetText("|cffffffff" .. (v.name or "?") .. "|r") end
            row.mid:SetText(it.where)
            row.price:SetText(v.each and ns.FormatMoney(v.each) or "|cffaaaaaa-|r")
            row.each:SetText(it.vendor and ns.FormatMoney(it.vendor) or "|cffaaaaaa-|r")
            row.right:SetText((v.tries or 0) > 0 and (v.tries .. " " .. ns.Plural(v.tries, "try", "tries")) or "|cffaaaaaaadded by you|r")
            return
        end
        local r = it.r
        local label = it.id and UI.QualityName(it.id, it.link) or ("|cffffffff" .. (r.name or "?") .. "|r")
        row.name:SetText(label .. ((r.n or 1) > 1 and (" |cffaaaaaax" .. r.n .. "|r") or ""))
        row.mid:SetText(ns:CharLabel(it.key))
        local price = state.view == "sold" and (r.real or r.price) or r.price
        row.price:SetText(price and ns.FormatMoney(price) or "|cffaaaaaanot seen|r")
        if state.view == "sold" then
            row.each:SetText(r.got and r.paid and ns.FormatMoney(r.got) or "|cffffd100on its way|r")
        else
            row.each:SetText(price and ((r.n or 1) > 1 and ns.FormatMoney(price / r.n) or "|cffaaaaaa-|r") or "")
        end
        if state.view == "listed" then
            local left = (r.ends or 0) - time()
            row.right:SetText(r.ends and ((left < 7200 and "|cffff9060" or "|cffffffff") .. ns.Ago(left) .. " left|r") or "")
        else
            row.right:SetText("|cffaaaaaa" .. ns.Ago(time() - (r.done or time())) .. " ago|r")
        end
    end)
    list:SetPoint("TOPLEFT", 4, -98)
    list:SetPoint("BOTTOMRIGHT", -4, 22)

    local function VendorRows()
        local out = {}
        for _, v in pairs(ns.db.vendorList) do
            local where, held = {}, false
            for _, h in ipairs(ns:Holders(v.id, false)) do
                if not (ns.IsPartnerKey and ns.IsPartnerKey(h.key)) and (not who() or who() == h.key) then
                    held = true
                    where[#where + 1] = ns:CharLabel(h.key) .. " |cffcccccc" .. h.total .. "|r"
                end
            end
            if (held or not who()) and (state.search == "" or (v.name or ""):lower():find(state.search, 1, true)) then
                out[#out + 1] = { v = v, id = v.id, held = held, vendor = ns.VendorPrice(v.id), shown = ns:ItemName(v.id),
                    where = held and table.concat(where, "  ") or "|cffaaaaaanone left|r" }
            end
        end
        table.sort(out, function(a, b)
            if a.held ~= b.held then return a.held end
            return (a.v.name or "") < (b.v.name or "")
        end)
        return out
    end

    function page:Refresh()
        charDrop:Refresh(); after:Refresh()
        local s, view = state.search, state.view
        local items, total
        for _, v in ipairs(AUCTION_VIEWS) do
            local l, t
            if v.key == "vendor" then l, t = VendorRows(), nil else l, t = ns:Auctions(v.key, who(), s) end
            local b = views[v.key]
            local color = (#l == 0 and "|cff888888") or (v.key == "ended" and "|cffff9060") or "|cffffd100"
            b.top:SetText(v.label .. "  " .. color .. #l .. "|r")
            b.sub:SetText(v.key == "vendor" and (#l > 0 and "sell these" or "") or (t > 0 and ns.FormatMoney(t) or ""))
            b.sel:SetShown(v.key == view)
            if v.key == view then items, total = l, t end
        end
        after:SetShown(view == "vendor"); afterLbl:SetShown(view == "vendor")
        clear:SetShown((view == "unsold" or view == "sold") and #items > 0)
        hWho:SetText(view == "vendor" and "Who has it" or "Character")
        hPrice:SetText(view == "sold" and "Sold for" or view == "vendor" and "Asked, each" or "Asking price")
        hEach:SetText(view == "sold" and "You got" or view == "vendor" and "Vendor pays, each" or "Each")
        hWhen:SetText(view == "listed" and "Time" or view == "vendor" and "Didn't sell" or "When")
        if view == "listed" then
            local me = ns:Me()
            hint:SetText(me.lastAuctions and ("Your list was read " .. ns.Ago(time() - me.lastAuctions) .. " ago. Open the auction house to update it.")
                or "Open the auction house on each character once to fill this in.")
            foot:SetText(total > 0 and ("If it all sells: " .. ns.FormatMoney(total * (1 - ns.AUCTION_CUT)) .. " after the 5% cut") or "")
        elseif view == "ended" then
            hint:SetText("These are over. Open that character's mailbox to see if they sold.   Right-click: remove from this list.")
            foot:SetText("")
        elseif view == "unsold" then
            hint:SetText("Right-click: put it on the vendor list.")
            foot:SetText("")
        elseif view == "vendor" then
            hint:SetText("At a vendor, Stashwise names the ones in your bags.   Right-click: take it off and start its count over.")
            foot:SetText("")
        else
            hint:SetText("\"You got\" is after the auction house's cut, with your deposit back.   Right-click: remove from this list.")
            foot:SetText(total > 0 and ("Total: " .. ns.FormatMoney(total)) or "")
        end
        if #items == 0 then items = { { empty = (s ~= "" or who()) and "Nothing here matches." or AUCTION_EMPTY[view] } } end
        list:SetItems(items)
    end
end

---------------------------------------------------------------------------
-- Sharing
---------------------------------------------------------------------------
builders.sharing = function(page)
    local intro = UI.Text(page, "GameFontHighlightSmall",
        "Share with another player who runs Stashwise. You'll each see the other's bags, bank and mail on tooltips, in searches,\nquest pop-ups and crafting counts, and you can ask each other for items. Both of you have to agree.")
    intro:SetPoint("TOPLEFT", 8, -6)

    -- Your name, top right
    local meBox = CreateFrame("EditBox", nil, page, "InputBoxTemplate")
    meBox:SetSize(110, 20)
    meBox:SetAutoFocus(false)
    meBox:SetMaxLetters(20)
    meBox:SetPoint("TOPRIGHT", -12, -44)
    local meLbl = UI.Text(page, "GameFontNormalSmall", "They'll see you as")
    meLbl:SetPoint("RIGHT", meBox, "LEFT", -10, 0)
    local function SaveName(self)
        local v = (self:GetText() or ""):gsub("[:;,|]", ""):gsub("^%s+", ""):gsub("%s+$", "")
        if v ~= "" then ns.db.shareLabel = v end
        self:SetText(ns.db.shareLabel or ""); self:ClearFocus()
    end
    meBox:SetScript("OnEnterPressed", SaveName)
    meBox:SetScript("OnEditFocusLost", SaveName)
    meBox:SetScript("OnEscapePressed", function(self) self:SetText(ns.db.shareLabel or ""); self:ClearFocus() end)
    meBox:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Your name for the people you share with", 1, 1, 1)
        GameTooltip:AddLine("Shown on their tooltips, like \"Dave's characters\". Press Enter to save.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    meBox:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Online now with Stashwise: one click to share
    local avHead = UI.Text(page, "GameFontNormal", "Online now with Stashwise")
    avHead:SetPoint("TOPLEFT", 10, -46)
    local status = UI.Text(page, "GameFontHighlightSmall")
    status:SetPoint("TOPLEFT", 10, -168)
    local function Ask(name)
        local ok, err = ns:RequestShare(name)
        status:SetText(ok and ("|cff7fff7fAsked " .. name .. ". They'll get a pop-up to say yes.|r") or ("|cffff6060" .. err .. "|r"))
        return ok
    end
    local avail = UI.List(page, 24, function(row)
        row.name = UI.Text(row, "GameFontHighlight")
        row.name:SetPoint("LEFT", 8, 0)
        row.info = UI.Text(row, "GameFontDisableSmall")
        row.info:SetPoint("LEFT", 200, 0)
        row.share = UI.Button(row, "Share", 80, 20, function(self)
            if row.item and row.item.name and Ask(row.item.name) then self:SetText("Asked"); self:Disable() end
        end)
        row.share:SetPoint("RIGHT", -6, 0)
    end, function(row, it)
        if it.empty then
            row.name:SetText("|cffaaaaaa" .. it.text .. "|r"); row.info:SetText(""); row.share:Hide()
            return
        end
        row.name:SetText("|cffffd100" .. it.name .. "|r")
        row.info:SetText((it.label ~= it.name and (it.label .. "  ·  ") or "") .. (it.how == "guild" and "guildmate" or "friend"))
        row.share:Show(); row.share:Enable(); row.share:SetText("Share")
    end)
    avail:SetPoint("TOPLEFT", 4, -64)
    avail:SetPoint("RIGHT", -4, 0)
    avail:SetHeight(24 * 3 + 2)

    -- Fallback: someone who isn't in your guild
    local lbl = UI.Text(page, "GameFontDisableSmall", "Not in your guild? Type the character they're on:")
    lbl:SetPoint("TOPLEFT", 10, -150)
    local box = CreateFrame("EditBox", nil, page, "InputBoxTemplate")
    box:SetSize(140, 20)
    box:SetAutoFocus(false)
    box:SetPoint("LEFT", lbl, "RIGHT", 12, 0)
    local share = UI.Button(page, "Ask to share", 100, 20, function()
        if Ask(box:GetText()) then box:SetText(""); box:ClearFocus() end
    end)
    share:SetPoint("LEFT", box, "RIGHT", 6, 0)
    box:SetScript("OnEnterPressed", function() share:Click() end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    local find = UI.Button(page, "Look again", 90, 20, function()
        ns:Announce()
        status:SetText("|cffaaaaaaLooking... guildmates online with Stashwise show up in a few seconds.|r")
    end)
    find:SetPoint("LEFT", share, "RIGHT", 6, 0)

    local head = UI.Text(page, "GameFontNormal", "Sharing with")
    head:SetPoint("TOPLEFT", 10, -184)

    local stopArmed = {}
    local list = UI.List(page, 26, function(row)
        row.name = UI.Text(row, "GameFontHighlight")
        row.name:SetPoint("LEFT", 6, 0)
        row.info = UI.Text(row, "GameFontHighlightSmall")
        row.info:SetPoint("LEFT", 170, 0)
        row.stop = UI.Button(row, "Stop sharing", 100, 20, function(self)
            local acc = row.item and row.item.acc
            if not acc then return end
            if stopArmed[acc] and GetTime() - stopArmed[acc] < 4 then
                stopArmed[acc] = nil
                ns:StopSharing(acc)
                page:Refresh()
            else
                stopArmed[acc] = GetTime()
                self:SetText("Click to confirm")
                C_Timer.After(4, function() if self:IsShown() then self:SetText("Stop sharing") end end)
            end
        end)
        row.stop:SetPoint("RIGHT", -6, 0)
        row.sync = UI.Button(row, "Sync now", 80, 20, function()
            local acc = row.item and row.item.acc
            if not acc then return end
            local ok, who = ns:SyncPartner(acc, true)
            print("|cff7fb8ffStashwise|r " .. (ok and ("Syncing with " .. who .. ".") or "They don't look online right now."))
        end)
        row.sync:SetPoint("RIGHT", row.stop, "LEFT", -4, 0)
    end, function(row, it)
        if it.empty then
            row.name:SetText("|cffaaaaaa" .. it.text .. "|r"); row.info:SetText("")
            row.stop:Hide(); row.sync:Hide()
            return
        end
        row.stop:Show(); row.sync:Show(); row.stop:SetText("Stop sharing")
        local p = it.p
        local who = ns:PartnerOnline(p)
        row.name:SetText("|cffffd100" .. (p.label or "?") .. "|r")
        row.info:SetText(string.format("%s   %d %s   %s",
            who and ("|cff7fff7fonline as " .. who .. "|r") or "|cffaaaaaaoffline|r",
            ns.CountKeys(p.chars or {}), ns.Plural(ns.CountKeys(p.chars or {}), "character", "characters"),
            p.lastSync and ("synced " .. ns.Ago(time() - p.lastSync) .. " ago") or "|cffaaaaaanot synced yet|r"))
    end)
    list:SetPoint("TOPLEFT", 4, -202)
    list:SetPoint("RIGHT", -4, 0)
    list:SetHeight(26 * 2 + 2)

    local count = UI.Check(page, "Count their items in quest pop-ups and crafting",
        function() return ns.db.settings.shareCount ~= false end,
        function(v) ns.db.settings.shareCount = v; ns:Changed("share") end,
        "Their items are marked with their name, so you know to ask them.")
    count:SetPoint("TOPLEFT", 10, -262)
    local asks = UI.Check(page, "Let them ask me for items",
        function() return ns.db.settings.shareAsks ~= false end,
        function(v) ns.db.settings.shareAsks = v end,
        "When they press Ask, you get a pop-up saying what they need and where you have it.")
    asks:SetPoint("TOPLEFT", 390, -262)

    local reqHead = UI.Text(page, "GameFontNormal", "Requests you've received")
    reqHead:SetPoint("TOPLEFT", 10, -298)
    local clear = UI.Button(page, "Clear", 70, 20, function()
        wipe(ns.db.asksIn); page:Refresh()
    end)
    clear:SetPoint("LEFT", reqHead, "RIGHT", 10, 0)
    local reqs = UI.List(page, 22, function(row)
        UI.ItemRowParts(row)
        row.name:SetPoint("RIGHT", -8, 0)
    end, function(row, it)
        if it.empty then
            row.icon:Hide(); row.name:SetText("|cffaaaaaa" .. it.text .. "|r"); row.right:SetText("")
            return
        end
        row.icon:Show()
        row.icon:SetTexture(ns.ItemIcon(it.id))
        local mine = 0
        for _, h in ipairs(ns:Holders(it.id, false)) do if not ns.IsPartnerKey(h.key) then mine = mine + h.total end end
        row.name:SetText(string.format("|cffffd100%s|r (%s) wants %s%s%s. |cffaaaaaaYou have %d.|r",
            it.from or "?", it.char or "?", (it.qty and it.qty > 0) and (it.qty .. " ") or "",
            UI.QualityName(it.id), (it.why and it.why ~= "") and (" for " .. it.why) or "", mine))
        row.right:SetText("|cffaaaaaa" .. ns.Ago(time() - (it.t or time())) .. " ago|r")
    end)
    reqs:SetPoint("TOPLEFT", 4, -316)
    reqs:SetPoint("BOTTOMRIGHT", -4, 4)

    function page:Refresh()
        if not meBox:HasFocus() then meBox:SetText(ns.db.shareLabel or "") end
        local av = ns:AvailableToShare()
        if #av == 0 then av[1] = { empty = true, text = "Nobody else yet. Guildmates who run Stashwise show up here when they're online. Anyone else: type their name above." } end
        avail:SetItems(av)
        local items = {}
        for acc, p in pairs(ns:Partners()) do items[#items + 1] = { acc = acc, p = p } end
        table.sort(items, function(a, b) return (a.p.label or "") < (b.p.label or "") end)
        if #items == 0 then items[1] = { empty = true, text = "Nobody yet. Press Share next to someone above." } end
        list:SetItems(items)
        count:Refresh(); asks:Refresh()
        local r = {}
        for _, a in ipairs(ns.db.asksIn or {}) do r[#r + 1] = a end
        if #r == 0 then r[1] = { empty = true, text = "No requests." } end
        reqs:SetItems(r)
    end
end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
builders.settings = function(page)
    local s = function(k) return function() return ns.db.settings[k] end end
    local set = function(k, after) return function(v) ns.db.settings[k] = v; if after then after(v) end end end
    local checks = {}
    local defs = {
        { "tooltip", "Counts on item tooltips", "Hover any item to see how many each character has and where." },
        { "skipEveryday", "Skip hearthstones and simple tools", "Leaves them off tooltips and the Items tab: Hearthstone, Mining Pick, Skinning Knife, Blacksmith Hammer, Fishing Pole, Arclight Spanner, Flint and Tinder. Searching the Items tab still finds them." },
        { "questPopup", "Pop-up when a quest needs items you already have", "Shown once per quest when you accept it, and at login." },
        { "questOthers", "Pop-up when another character's quest needs something you hold", "Shown at login, once per quest." },
        { "questLogMarks", "Bag mark in the quest log", "A small bag next to quests whose items are stored on your characters." },
        { "craftPanel", "Panel beside the profession window", "Counts with everyone's materials, what's missing, and profit." },
        { "recipeTips", "Recipe tips on tooltips", "Recipe scrolls say which of your characters should learn them; crafted items say who can make them." },
        { "junkGuard", "Warn at vendors about grey items you're keeping", "Sell All Junk sells every grey item; this warns you first. With BetterBags, its Auto Sell also skips anything you're keeping." },
        { "keepNeeded", "Keep Darkmoon Faire and reputation items", "Leaves what the Darkmoon Faire takes, and what a reputation you're working on takes, off your vendor list. With BetterBags, its Auto Sell and Destroy skip them too. Needs the Last Watch add-on, 1.30 or newer." },
        { "auctionTips", "Auctions on item tooltips", "What you have listed and for how much, how the last one went, and if it's on your vendor list." },
        { "vendorRemind", "Name vendor list items at vendors", "Under the vendor window, lists what's in your bags from your vendor list. It never sells anything itself." },
        { "upgradeWhites", "Include white (common) gear in upgrades", "Useful at low levels; noisy later." },
        { "minimap", "Minimap button", nil, function(v) if ns.minimapButton then ns.minimapButton:SetShown(v) end end },
        { "backpackButton", "Stashwise tab on your backpack", nil, function() if ns.UpdateBackpackButton then ns.UpdateBackpackButton() end end },
    }
    local y = -8
    for _, d in ipairs(defs) do
        local cb = UI.Check(page, d[2], s(d[1]), set(d[1], d[4]), d[3])
        cb:SetPoint("TOPLEFT", 10, y)
        checks[#checks + 1] = cb
        y = y - 21
    end
    local lbl = UI.Text(page, "GameFontHighlight", "Show upgrades a character can use within")
    lbl:SetPoint("TOPLEFT", 16, y - 6)
    local drop = UI.Dropdown(page, 110, function()
        return { { text = "now only", value = 0 }, { text = "3 levels", value = 3 }, { text = "5 levels", value = 5 },
            { text = "10 levels", value = 10 } }
    end, s("upgradeSoonLevels"), set("upgradeSoonLevels"))
    drop:SetPoint("LEFT", lbl, "RIGHT", 10, 0)

    -- The guild bank character: Last Watch puts everything it holds on lastwatch.gg's Guild Bank page.
    local bankLbl = UI.Text(page, "GameFontHighlight", "Guild bank character")
    bankLbl:SetPoint("TOPLEFT", 16, y - 42)
    local bankDrop = UI.Dropdown(page, 190, function()
        local out = { { text = "None", value = false } }
        for _, key in ipairs(SortedCharKeys()) do out[#out + 1] = { text = ns:CharLabel(key, true), value = key } end
        return out
    end, function() return ns.db.settings.guildBank or false end, function(v)
        ns.db.settings.guildBank = v or nil
        ns:Info("api", v and ("Guild bank character set to " .. tostring(v) .. ".") or "Guild bank character cleared.")
        if StashwiseAPI and StashwiseAPI._Notify then StashwiseAPI._Notify("picked") end
    end)
    bankDrop:SetPoint("LEFT", bankLbl, "RIGHT", 10, 0)
    local bankHint = UI.Text(page, "GameFontDisableSmall",
        "With the Last Watch add-on, this character's bags, bank, mail and gold go on the Guild Bank page of lastwatch.gg.\nLog in on it and open its bank once so the bank is counted too.")
    bankHint:SetPoint("TOPLEFT", bankLbl, "BOTTOMLEFT", 0, -8)
    bankHint:SetJustifyH("LEFT")
    local hint = UI.Text(page, "GameFontDisableSmall",
        "Open Stashwise from the tab on your backpack, the minimap button, the AddOns button by the minimap,\nor a key you set in Options > Keybindings > Stashwise.")
    hint:SetPoint("BOTTOMLEFT", 10, 8)
    function page:Refresh()
        for _, cb in ipairs(checks) do cb:Refresh() end
        drop:Refresh()
        bankDrop:Refresh()
    end
end

---------------------------------------------------------------------------
-- Debug
---------------------------------------------------------------------------
local LEVEL_COLOR = { DEBUG = "|cff888888", INFO = "|cffdddddd", WARN = "|cffffb040", ERROR = "|cffff5050" }

builders.debug = function(page)
    local run = UI.Button(page, "Run self-test", 120, 22, function() ns.RunSelfTest(); page:Refresh() end)
    run:SetPoint("TOPLEFT", 8, -4)
    local rescan = UI.Button(page, "Re-read now", 110, 22, function()
        ns:ScanCharacter(); ns:ScanEquipped(); ns:ScanBags()
        if ns.bankOpen then ns:ScanBank() end
        if ns.mailOpen then ns:ScanMail() end
        ns:RefreshQuests()
        ns:Info("debug", "Re-read everything on request.")
        page:Refresh()
    end)
    rescan:SetPoint("LEFT", run, "RIGHT", 6, 0)
    local copy = UI.Button(page, "Show report", 110, 22, function() ns.ShowReport() end)
    copy:SetPoint("LEFT", rescan, "RIGHT", 6, 0)
    local clear = UI.Button(page, "Clear log", 90, 22, function()
        wipe(ns.log); ns.errorCount = 0; page:Refresh()
    end)
    clear:SetPoint("LEFT", copy, "RIGHT", 6, 0)
    local showDebug = UI.Check(page, "Detail", function() return page.showDebug end,
        function(v) page.showDebug = v; page:Refresh() end, "Also show the detailed lines, not just events, warnings and errors.")
    showDebug:SetPoint("LEFT", clear, "RIGHT", 10, 0)
    local chat = UI.Check(page, "Errors in chat", function() return ns.db.settings.debugChat end,
        function(v) ns.db.settings.debugChat = v end, "Also print warnings and errors to your chat window.")
    chat:SetPoint("LEFT", showDebug.label, "RIGHT", 10, 0)

    local results = UI.Text(page, "GameFontHighlightSmall")
    results:SetPoint("TOPLEFT", 10, -34)
    results:SetPoint("RIGHT", -10, 0)
    results:SetSpacing(2)

    local list = UI.List(page, 16, function(row)
        row.text = UI.Text(row, "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", 4, 0)
        row.text:SetPoint("RIGHT", -4, 0)
        row.text:SetWordWrap(false)
        row:SetScript("OnEnter", function(self)
            if not self.item then return end
            GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
            GameTooltip:AddLine(self.item.msg, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, e)
        row.text:SetText(string.format("|cff777777%s|r %s%s|r |cff7fb8ff[%s]|r %s%s", e.t or "", LEVEL_COLOR[e.lvl] or "",
            e.lvl, e.cat, e.old and "|cff888888(before reload) |r" or "", (e.msg or ""):gsub("\n.*", " ...")))
    end)
    list:SetPoint("BOTTOMRIGHT", -4, 6)

    function page:Refresh()
        chat:Refresh(); showDebug:Refresh()
        results:SetText(ns.SelfTestText and ns.SelfTestText(true) or "")
        list:ClearAllPoints()
        list:SetPoint("TOPLEFT", results, "BOTTOMLEFT", -6, -8)
        list:SetPoint("BOTTOMRIGHT", -4, 6)
        local items = {}
        for i = #ns.log, 1, -1 do
            local e = ns.log[i]
            if page.showDebug or e.lvl ~= "DEBUG" then items[#items + 1] = e end
        end
        list:SetItems(items)
    end
    ns.OnLogAdded = function()
        if page:IsShown() then ns:Debounce("debugpage", 0.3, function() page:Refresh() end) end
    end
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local function SelectTab(key)
    current = key
    for k, p in pairs(pages) do p:SetShown(k == key) end
    for k, t in pairs(tabs) do
        if k == key then t:LockHighlight(); t.sel:Show() else t:UnlockHighlight(); t.sel:Hide() end
    end
    local p = pages[key]
    if p and p.Refresh then ns.Try("ui:" .. key, p.Refresh, p) end
end

local function Build()
    local f = CreateFrame("Frame", "StashwiseFrame", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(760, 500)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, rel, x, y = self:GetPoint()
        ns.db.window.point, ns.db.window.rel, ns.db.window.x, ns.db.window.y = point, rel, x, y
    end)
    local w = ns.db.window
    if w.point then f:SetPoint(w.point, UIParent, w.rel or w.point, w.x or 0, w.y or 0)
    else f:SetPoint("CENTER") end

    local title = f.TitleText or f.title
    if not title then
        title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        title:SetPoint("TOP", 0, -5)
    end
    title:SetText("Stashwise  |cffaaaaaa" .. ns.version .. "|r")

    local x = 12
    for _, def in ipairs(PAGE_ORDER) do
        local t = CreateFrame("Button", nil, f)
        t:SetHeight(24)
        local label = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label:SetPoint("CENTER")
        label:SetText(def.label)
        t:SetFontString(label)
        t:SetWidth(label:GetStringWidth() + 18)
        t:SetPoint("TOPLEFT", x, -28)
        x = x + t:GetWidth() + 2
        local bg = t:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(1, 1, 1, 0.05)
        local hl = t:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 0.82, 0, 0.12)
        t.sel = t:CreateTexture(nil, "ARTWORK")
        t.sel:SetPoint("BOTTOMLEFT"); t.sel:SetPoint("BOTTOMRIGHT")
        t.sel:SetHeight(2)
        t.sel:SetColorTexture(1, 0.82, 0, 0.9)
        t:SetScript("OnClick", function() SelectTab(def.key) end)
        tabs[def.key] = t

        local p = CreateFrame("Frame", nil, f)
        p:SetPoint("TOPLEFT", 8, -56)
        p:SetPoint("BOTTOMRIGHT", -8, 8)
        p:Hide()
        pages[def.key] = p
        ns.Try("ui:" .. def.key, builders[def.key], p)
    end

    f:SetScript("OnShow", function() SelectTab(current) end)
    f:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "StashwiseFrame") end

    ns:OnChange(function()
        if f:IsShown() and current ~= "settings" and current ~= "debug" then
            local p = pages[current]
            if p and p.Refresh then p:Refresh() end
        end
    end)
    return f
end

function ns.ToggleWindow()
    if not ns.db then return end
    frame = frame or Build()
    frame:SetShown(not frame:IsShown())
end

function ns.OpenTab(key)
    if not ns.db then return end
    frame = frame or Build()
    current = key
    if frame:IsShown() then SelectTab(key) else frame:Show() end
end

---------------------------------------------------------------------------
-- Tab on Blizzard's backpack, sitting on its top edge.
---------------------------------------------------------------------------
local bagTab
local function BuildBagTab()
    local b = CreateFrame("Button", "StashwiseBagTab", UIParent, "BackdropTemplate")
    b:SetSize(104, 22)
    if b.SetBackdrop then
        b:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 10,
            insets = { left = 2, right = 2, top = 2, bottom = 2 } })
        b:SetBackdropBorderColor(0.85, 0.7, 0.3, 1)
    end
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("LEFT", 5, 0)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_10")
    local label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("LEFT", icon, "RIGHT", 5, 0)
    label:SetText("Stashwise")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", 3, -3); hl:SetPoint("BOTTOMRIGHT", -3, 3)
    hl:SetColorTexture(1, 0.82, 0, 0.15)
    b:SetScript("OnClick", function() ns.ToggleWindow() end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Stashwise")
        GameTooltip:AddLine("Every character's bags, bank and mail.", 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:Hide()
    return b
end

local function VisibleBag()
    local better = ns.BB.Backpack()
    if better then return better:IsShown() and better or nil, true end
    local combined = ContainerFrameCombinedBags
    if combined and combined:IsShown() then return combined end
    local one = ContainerFrame1
    if one and one:IsShown() then return one end
end

function ns.UpdateBackpackButton()
    if not ns.db then return end
    local bag, better = VisibleBag()
    if not bag or not ns.db.settings.backpackButton then
        if bagTab then bagTab:Hide() end
        return
    end
    bagTab = bagTab or BuildBagTab()
    bagTab:SetParent(bag)
    bagTab:SetFrameStrata(bag:GetFrameStrata())
    bagTab:SetFrameLevel(bag:GetFrameLevel() + 10)
    if better then
        ns.BB.Place(bagTab, bag, "RIGHT", -10)
    else
        ns.BB.Unplace(bagTab)
        bagTab:ClearAllPoints()
        bagTab:SetPoint("BOTTOMRIGHT", bag, "TOPRIGHT", -10, -2)
    end
    bagTab:Show()
    ns.backpackAnchor = bag:GetName() or (better and "BetterBags" or "bag")
end

ns:WhenReady(function()
    local function hook(f)
        if f and f.HookScript and not f.stashwiseHooked then
            f.stashwiseHooked = true
            f:HookScript("OnShow", function() ns.Try("bagtab", ns.UpdateBackpackButton) end)
            f:HookScript("OnHide", function() C_Timer.After(0, function() ns.Try("bagtab", ns.UpdateBackpackButton) end) end)
            return true
        end
    end
    local any = hook(ContainerFrameCombinedBags)
    any = hook(ContainerFrame1) or any
    ns.backpackHooked = (any or ns.backpackHooked) and true or false
    if not ns.backpackHooked then ns:Warn("bagtab", "Couldn't find Blizzard's backpack window; use the minimap button instead.") end
end)

---------------------------------------------------------------------------
-- Minimap button
---------------------------------------------------------------------------
local function PlaceMinimap(b)
    local a = math.rad(ns.db.settings.minimapAngle or 200)
    local r = (Minimap:GetWidth() / 2) + 6
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

ns:WhenReady(function()
    if not Minimap then return end
    local b = CreateFrame("Button", "StashwiseMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    local icon = b:CreateTexture(nil, "BACKGROUND")
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", 6, -5)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_10")
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" then ns.OpenTab("settings") else ns.ToggleWindow() end
    end)
    b:SetScript("OnDragStart", function(self) self.dragging = true end)
    b:SetScript("OnDragStop", function(self) self.dragging = false end)
    b:SetScript("OnUpdate", function(self)
        if not self.dragging then return end
        local mx, my = Minimap:GetCenter()
        local cx, cy = GetCursorPosition()
        local s = Minimap:GetEffectiveScale()
        ns.db.settings.minimapAngle = math.deg(math.atan2(cy / s - my, cx / s - mx))
        PlaceMinimap(self)
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Stashwise")
        GameTooltip:AddLine("Click: open    Right-click: settings    Drag: move", 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    PlaceMinimap(b)
    b:SetShown(ns.db.settings.minimap)
    ns.minimapButton = b
end)

---------------------------------------------------------------------------
-- Options > AddOns > Stashwise
---------------------------------------------------------------------------
ns:WhenReady(function()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
    local p = CreateFrame("Frame")
    local t = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    t:SetPoint("TOPLEFT", 16, -16)
    t:SetText("Stashwise")
    local d = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    d:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -8)
    d:SetText("All of Stashwise's settings live in its own window.")
    local b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    b:SetSize(160, 26)
    b:SetPoint("TOPLEFT", d, "BOTTOMLEFT", 0, -12)
    b:SetText("Open Stashwise")
    b:SetScript("OnClick", function()
        if SettingsPanel and SettingsPanel:IsShown() and HideUIPanel then HideUIPanel(SettingsPanel) end
        ns.OpenTab("settings")
    end)
    local cat = Settings.RegisterCanvasLayoutCategory(p, "Stashwise")
    Settings.RegisterAddOnCategory(cat)
end)

BINDING_HEADER_STASHWISE = "Stashwise"
BINDING_NAME_STASHWISE_TOGGLE = "Open or close Stashwise"
