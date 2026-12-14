-- Stashwise: professions and recipes on every character.
--
--   * Each time a profession window opens, Stashwise writes down every recipe that
--     character knows (what it makes and what it takes).
--   * Recipe scrolls (Recipe:, Pattern:, Plans:, Formula:, Schematic:, Manual:) sitting
--     on any character get a home: the character who has that profession, has the skill
--     for it, and doesn't know it yet. Shown on the tooltip and in the Recipes tab.
--   * Crafted items say who can make them.
local _, ns = ...

local RECIPE_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Recipe) or 9

---------------------------------------------------------------------------
-- Reading recipes from the open profession window
---------------------------------------------------------------------------
local function Norm(s)
    if not s then return nil end
    return (s:lower():gsub("[%p]", ""):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", ""))
end
ns.RecipeNorm = Norm

-- The name and skill of the profession whose window is open.
local function OpenProfession(adapterName)
    if adapterName == "Professions window" and C_TradeSkillUI then
        local info = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
        if info and info.professionName then
            return info.professionName, info.skillLevel, info.maxSkillLevel
        end
    end
    if adapterName == "Craft window" then
        local name, rank, max
        if GetCraftDisplaySkillLine then name, rank, max = GetCraftDisplaySkillLine() end
        if not name and GetCraftName then name = GetCraftName() end
        return name, rank, max
    end
    if GetTradeSkillLine then
        local name, rank, max = GetTradeSkillLine()
        if name and name ~= "UNKNOWN" then return name, rank, max end
    end
end

function ns:ScanRecipes()
    if not self.CraftAdapter then return end
    local adapter, adapterName = self.CraftAdapter()
    if not adapter then return end
    local prof, rank, max = OpenProfession(adapterName)
    if not prof then
        self:Debug("recipes", "Couldn't tell which profession is open.")
        return
    end
    -- Linked or guild profession windows show someone else's recipes: skip those.
    if C_TradeSkillUI and adapterName == "Professions window" then
        if (C_TradeSkillUI.IsTradeSkillLinked and C_TradeSkillUI.IsTradeSkillLinked())
            or (C_TradeSkillUI.IsTradeSkillGuild and C_TradeSkillUI.IsTradeSkillGuild()) then return end
    elseif IsTradeSkillLinked and IsTradeSkillLinked() then
        return
    end
    local me = self:Me()
    me.recipes = me.recipes or {}
    local book = me.recipes[prof] or { list = {} }
    local before = 0
    for _ in pairs(book.list) do before = before + 1 end
    local added = 0
    for _, id in ipairs(adapter.All()) do
        local ok, r = pcall(adapter.Recipe, id)
        if ok and r and r.name then
            local key = Norm(r.name)
            if not book.list[key] then added = added + 1 end
            local reag = {}
            for _, rg in ipairs(r.reagents or {}) do reag[rg.itemID] = rg.qty end
            book.list[key] = { name = r.name, product = r.product, makes = r.makes, reagents = reag }
            if r.product then self:RememberItem(r.product) end
        end
    end
    book.rank, book.max, book.t = rank, max, time()
    me.recipes[prof] = book
    -- keep the profession list's rank in step
    for _, p in ipairs(me.profs or {}) do
        if p.name == prof and rank then p.rank, p.max = rank, max or p.max end
    end
    self.recipeIndex = nil
    if added > 0 or before == 0 then
        self:Info("recipes", "%s: %d recipes (%d new).", prof, before + added, added)
        self:Changed("recipes")
    end
end

---------------------------------------------------------------------------
-- Looking things up
---------------------------------------------------------------------------
-- recipe name -> { prof, name, product, knownBy = { charKey = true } }
-- product itemID -> { list of { key, prof, name } }
function ns:RecipeIndex()
    if self.recipeIndex then return self.recipeIndex end
    local byName, byProduct = {}, {}
    for key, c in pairs(self.db.chars) do
        for prof, book in pairs(c.recipes or {}) do
            for nkey, r in pairs(book.list or {}) do
                local e = byName[nkey]
                if not e then
                    e = { prof = prof, name = r.name, product = r.product, makes = r.makes, reagents = r.reagents, knownBy = {} }
                    byName[nkey] = e
                end
                e.knownBy[key] = true
                if r.product then
                    byProduct[r.product] = byProduct[r.product] or {}
                    table.insert(byProduct[r.product], { key = key, prof = prof, name = r.name })
                end
            end
        end
    end
    self.recipeIndex = { byName = byName, byProduct = byProduct }
    return self.recipeIndex
end
ns:OnChange(function() ns.recipeIndex = nil end)

-- A character's skill in a profession, or nil if they don't have it.
local function SkillIn(c, prof)
    for _, p in ipairs(c.profs or {}) do
        if p.name == prof then return p.rank or 0, p.max end
    end
end

local PREFIXES = { "Recipe", "Pattern", "Plans", "Formula", "Schematic", "Manual", "Design", "Technique" }

-- What a recipe scroll teaches: profession, recipe name, skill needed (when the tooltip says).
local reqCache = {}
function ns:RecipeItemInfo(itemID)
    local _, _, subType, _, _, classID = self.GetItemInfoInstant(itemID)
    if classID ~= RECIPE_CLASS or not subType then return nil end
    local name = self:ItemName(itemID)
    local taught = name
    for _, p in ipairs(PREFIXES) do
        local rest = name:match("^" .. p .. "%s*:%s*(.+)$")
        if rest then taught = rest; break end
    end
    if taught == name and not name:find(":") then
        -- books and unusual scrolls: no recipe name to match
        taught = nil
    end
    local req = reqCache[itemID]
    if req == nil and C_TooltipInfo and C_TooltipInfo.GetItemByID then
        local ok, data = pcall(C_TooltipInfo.GetItemByID, itemID)
        req = false
        if ok and data and data.lines then
            for _, line in ipairs(data.lines) do
                local text = line.leftText
                local n = type(text) == "string" and text:match("^Requires " .. subType:gsub("%p", "%%%0") .. " %((%d+)%)")
                if n then req = tonumber(n); break end
            end
        end
        reqCache[itemID] = req
    end
    return { prof = subType, taught = taught, key = Norm(taught), req = req or nil }
end

-- Who a recipe scroll is for.
-- Returns: list of { key, status = "learn" | "later" | "known", rank, need }
function ns:RecipeTargets(itemID)
    local info = self:RecipeItemInfo(itemID)
    if not info then return nil end
    local idx = self:RecipeIndex()
    local e = info.key and idx.byName[info.key]
    local out = {}
    for key, c in pairs(self.db.chars) do
        local rank = SkillIn(c, info.prof)
        if rank then
            local status
            if e and e.knownBy[key] then
                status = "known"
            elseif info.req and rank < info.req then
                status = "later"
            else
                status = "learn"
            end
            local readBook = c.recipes and c.recipes[info.prof] ~= nil
            out[#out + 1] = { key = key, status = status, rank = rank, need = info.req, unread = not readBook }
        end
    end
    local order = { learn = 1, later = 2, known = 3 }
    table.sort(out, function(a, b)
        if order[a.status] ~= order[b.status] then return order[a.status] < order[b.status] end
        return a.rank > b.rank
    end)
    return out, info
end

---------------------------------------------------------------------------
-- Tooltip lines
---------------------------------------------------------------------------
function ns:AddRecipeTooltip(tooltip, itemID)
    if not ns.db.settings.recipeTips then return end
    local targets, info = self:RecipeTargets(itemID)
    if targets then
        tooltip:AddLine(" ")
        if #targets == 0 then
            tooltip:AddLine("|cff7fb8ffStashwise:|r |cffaaaaaanone of your characters has " .. info.prof .. "|r")
        end
        for i, t in ipairs(targets) do
            if i > 6 then break end
            local right
            if t.status == "learn" then
                right = "|cff7fff7fcan learn|r"
                if t.unread then right = "|cff7fff7fcan learn?|r" end
            elseif t.status == "later" then
                right = "|cffffd100at " .. t.need .. " (has " .. t.rank .. ")|r"
            else
                right = "|cff888888already knows|r"
            end
            tooltip:AddDoubleLine((i == 1 and "|cff7fb8ffStashwise:|r " or "  ") .. ns:CharLabel(t.key), right)
        end
        if targets[1] and targets[1].unread then
            tooltip:AddLine("|cffaaaaaa? = open " .. info.prof .. " on that character once so Stashwise can see what it knows|r", 1, 1, 1, true)
        end
        tooltip:Show()
        return
    end
    -- Crafted items: who can make them
    local makers = self:RecipeIndex().byProduct[itemID]
    if makers and #makers > 0 then
        local names = {}
        for i, m in ipairs(makers) do
            if i > 4 then names[#names + 1] = "+" .. (#makers - 4); break end
            names[#names + 1] = ns:CharLabel(m.key)
        end
        tooltip:AddLine("|cff7fb8ffMade by|r " .. table.concat(names, ", ") .. " |cffaaaaaa(" .. makers[1].prof .. ")|r", 1, 1, 1, true)
        tooltip:Show()
    end
end

---------------------------------------------------------------------------
-- Recipe scrolls waiting to go to someone
---------------------------------------------------------------------------
-- Every recipe scroll on any of your characters, with where it should go.
function ns:RecipesToHandOut()
    local out = {}
    for id, e in pairs(self:Index()) do
        local mine = {}
        for key, b in pairs(e.by) do
            if not self.IsPartnerKey(key) then
                local n = b.total - (b.equip or 0)
                if n > 0 then mine[#mine + 1] = { key = key, n = n, bank = b.bank or 0, mail = b.mail or 0 } end
            end
        end
        if #mine > 0 then
            local targets, info = self:RecipeTargets(id)
            if targets then
                local best = targets[1]
                local holderKeys = {}
                for _, h in ipairs(mine) do holderKeys[h.key] = true end
                local verdict
                if not best then
                    verdict = "nobody"
                elseif best.status == "learn" then
                    verdict = holderKeys[best.key] and "learnHere" or "send"
                elseif best.status == "later" then
                    verdict = "later"
                else
                    verdict = "known"
                end
                out[#out + 1] = { id = id, name = self:ItemName(id), prof = info.prof, req = info.req,
                    holders = mine, targets = targets, best = best, verdict = verdict }
            end
        end
    end
    local order = { send = 1, learnHere = 2, later = 3, known = 4, nobody = 5 }
    table.sort(out, function(a, b)
        if order[a.verdict] ~= order[b.verdict] then return order[a.verdict] < order[b.verdict] end
        if a.prof ~= b.prof then return a.prof < b.prof end
        return a.name < b.name
    end)
    return out
end

---------------------------------------------------------------------------
-- When to read
---------------------------------------------------------------------------
for _, ev in ipairs({ "TRADE_SKILL_SHOW", "CRAFT_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_UPDATE", "CRAFT_UPDATE",
    "NEW_RECIPE_LEARNED" }) do
    ns:On(ev, "recipes", function()
        ns:Debounce("recipescan", 1, function() ns.Try("recipes", ns.ScanRecipes, ns) end)
    end)
end
