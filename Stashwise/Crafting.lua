-- Stashwise: a panel beside Blizzard's profession window showing how many
-- you could craft with every character's materials, who holds them, what
-- is still missing, and (with Auctionator) the profit.
local _, ns = ...

---------------------------------------------------------------------------
-- Profession window adapters. Forever may use the modern Professions
-- window or the classic trade skill window, so both are supported.
---------------------------------------------------------------------------
local Modern, Classic, Craft = {}, {}, {}

function Modern.Frame() return ProfessionsFrame end
function Modern.Usable()
    return ProfessionsFrame and C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic and true or false
end
function Modern.Selected()
    local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
    local form = page and page.SchematicForm
    if not form then return nil end
    local info = (form.GetRecipeInfo and form:GetRecipeInfo()) or form.currentRecipeInfo
    return info and info.recipeID
end
function Modern.Recipe(id)
    local s = C_TradeSkillUI.GetRecipeSchematic(id, false)
    if not s then return nil end
    local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
    local r = { id = id, name = s.name, product = s.outputItemID, makes = s.quantityMin or 1, reagents = {} }
    for _, slot in ipairs(s.reagentSlotSchematics or {}) do
        local first = slot.reagents and slot.reagents[1]
        local isBasic = (basic ~= nil and slot.reagentType == basic) or (basic == nil and slot.required)
        if isBasic and first and first.itemID then
            r.reagents[#r.reagents + 1] = { itemID = first.itemID, qty = slot.quantityRequired or 1 }
        end
    end
    return r
end
function Modern.All()
    local out = {}
    for _, id in ipairs(C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetAllRecipeIDs() or {}) do
        local info = C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(id)
        if info and info.learned ~= false then out[#out + 1] = id end
    end
    return out
end
function Modern.Select(id)
    if C_TradeSkillUI.OpenRecipe then C_TradeSkillUI.OpenRecipe(id) end
end

function Classic.Frame() return TradeSkillFrame end
function Classic.Usable() return TradeSkillFrame and GetNumTradeSkills and GetTradeSkillReagentInfo and true or false end
function Classic.Selected() return GetTradeSkillSelectionIndex and GetTradeSkillSelectionIndex() end
local function classicRecipe(i, info, numR, rInfo, rLink, itemLink, numMade)
    local name, kind = info(i)
    if not name or kind == "header" then return nil end
    local r = { id = i, name = name, reagents = {}, makes = 1 }
    for j = 1, (numR(i) or 0) do
        local _, _, count = rInfo(i, j)
        local id = ns.ItemIDFromLink(rLink(i, j))
        if id then r.reagents[#r.reagents + 1] = { itemID = id, qty = count or 1 } end
    end
    r.product = itemLink and ns.ItemIDFromLink(itemLink(i))
    if numMade then r.makes = numMade(i) or 1 end
    return r
end
function Classic.Recipe(i)
    return classicRecipe(i, GetTradeSkillInfo, GetTradeSkillNumReagents, GetTradeSkillReagentInfo,
        GetTradeSkillReagentItemLink, GetTradeSkillItemLink, GetTradeSkillNumMade)
end
function Classic.All()
    local out = {}
    for i = 1, (GetNumTradeSkills() or 0) do out[#out + 1] = i end
    return out
end
function Classic.Select(i)
    if TradeSkillFrame_SetSelection then TradeSkillFrame_SetSelection(i) end
    if TradeSkillFrame_Update then TradeSkillFrame_Update() end
end

function Craft.Frame() return CraftFrame end
function Craft.Usable() return CraftFrame and GetNumCrafts and GetCraftReagentInfo and true or false end
function Craft.Selected() return GetCraftSelectionIndex and GetCraftSelectionIndex() end
function Craft.Recipe(i)
    return classicRecipe(i, GetCraftInfo, GetCraftNumReagents, GetCraftReagentInfo, GetCraftReagentItemLink, GetCraftItemLink)
end
function Craft.All()
    local out = {}
    for i = 1, (GetNumCrafts() or 0) do out[#out + 1] = i end
    return out
end
function Craft.Select(i)
    if CraftFrame_SetSelection then CraftFrame_SetSelection(i) end
    if CraftFrame_Update then CraftFrame_Update() end
end

local adapters = { { name = "Professions window", a = Modern }, { name = "Trade skill window", a = Classic },
    { name = "Craft window", a = Craft } }

local function ActiveAdapter()
    for _, e in ipairs(adapters) do
        local ok, usable = pcall(e.a.Usable)
        if ok and usable then
            local f = e.a.Frame()
            if f and f:IsShown() then return e.a, e.name end
        end
    end
end

function ns.CraftAdapter() return ActiveAdapter() end

---------------------------------------------------------------------------
-- Counting
---------------------------------------------------------------------------
-- How many crafts: from my bags, and from everyone's stash.
function ns:CraftCounts(recipe)
    if not recipe or #recipe.reagents == 0 then return 0, 0 end
    local mine, all = math.huge, math.huge
    local _, myKey = self:Me()
    for _, rg in ipairs(recipe.reagents) do
        local total, _, _, by = self:Count(rg.itemID, false, true)
        local b = by[myKey]
        local bags = b and b.bags or 0
        mine = math.min(mine, math.floor(bags / rg.qty))
        all = math.min(all, math.floor(total / rg.qty))
    end
    return mine, all
end

function ns:RecipeCost(recipe)
    if not ns.HasAuctionator() then return nil end
    local cost = 0
    for _, rg in ipairs(recipe.reagents) do
        local p = ns.AHPrice(rg.itemID) or ns.VendorPrice(rg.itemID)
        if not p then return nil end
        cost = cost + p * rg.qty
    end
    local value = recipe.product and ns.AHPrice(recipe.product)
    return cost, value and value * (recipe.makes or 1) or nil
end

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------
local panel, current, adapter, adapterName
local quantity = 1
local MAX_REAGENTS, MAX_EXTRA = 8, 7

local function Font(parent, template, ...)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    if ... then fs:SetPoint(...) end
    fs:SetJustifyH("LEFT")
    return fs
end

local function BuildPanel()
    local f = CreateFrame("Frame", "StashwiseCraftPanel", UIParent, "BackdropTemplate")
    f:SetSize(320, 420)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local a = self.anchorFrame
        if a and a:GetRight() and self:GetLeft() then
            ns.db.craftPanelOffset = { x = math.floor(self:GetLeft() - a:GetRight() + 0.5),
                y = math.floor(self:GetTop() - a:GetTop() + 0.5) }
            self:ClearAllPoints()
            self:SetPoint("TOPLEFT", a, "TOPRIGHT", ns.db.craftPanelOffset.x, ns.db.craftPanelOffset.y)
            ns:Debug("craft", "Craft panel moved to %d, %d.", ns.db.craftPanelOffset.x, ns.db.craftPanelOffset.y)
        end
    end)
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14,
            insets = { left = 4, right = 4, top = 4, bottom = 4 } })
        f:SetBackdropBorderColor(0.85, 0.7, 0.3, 1)
    end
    f.header = Font(f, "GameFontNormal", "TOPLEFT", 12, -10)
    f.header:SetText("Stashwise  |cffaaaaaaall characters  (drag to move)|r")
    f.recipe = Font(f, "GameFontHighlight", "TOPLEFT", 12, -30)
    f.recipe:SetPoint("RIGHT", -12, 0)
    f.counts = Font(f, "GameFontHighlightSmall", "TOPLEFT", 12, -50)

    f.rows = {}
    for i = 1, MAX_REAGENTS do
        local row = CreateFrame("Button", nil, f)
        row:SetSize(256, 20)
        row:SetPoint("TOPLEFT", 12, -70 - (i - 1) * 21)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(18, 18)
        row.icon:SetPoint("LEFT")
        row.name = Font(row, "GameFontHighlightSmall", "LEFT", row.icon, "RIGHT", 5, 0)
        row.name:SetWidth(120)
        row.name:SetWordWrap(false)
        row.have = Font(row, "GameFontHighlightSmall", "RIGHT", row, "RIGHT", 0, 0)
        row.have:SetJustifyH("RIGHT")
        row:SetScript("OnEnter", function(self)
            if not self.itemID then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink("item:" .. self.itemID)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        f.rows[i] = row
    end

    f.qtyLabel = Font(f, "GameFontNormalSmall")
    f.minus = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.minus:SetSize(24, 20); f.minus:SetText("-")
    f.qty = Font(f, "GameFontHighlight")
    f.qty:SetJustifyH("CENTER"); f.qty:SetWidth(36)
    f.plus = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.plus:SetSize(24, 20); f.plus:SetText("+")
    f.minus:SetScript("OnClick", function() quantity = math.max(1, quantity - (IsShiftKeyDown() and 5 or 1)); ns.RefreshCraftPanel(true) end)
    f.plus:SetScript("OnClick", function() quantity = quantity + (IsShiftKeyDown() and 5 or 1); ns.RefreshCraftPanel(true) end)
    f.shortfall = Font(f, "GameFontHighlightSmall")
    f.shortfall:SetWidth(256)
    f.shortfall:SetSpacing(2)
    f.money = Font(f, "GameFontHighlightSmall")
    f.money:SetWidth(256)
    f.money:SetSpacing(2)

    f.extraHeader = Font(f, "GameFontNormalSmall")
    f.extra = {}
    for i = 1, MAX_EXTRA do
        local b = CreateFrame("Button", nil, f)
        b:SetSize(256, 16)
        b.text = Font(b, "GameFontHighlightSmall", "LEFT", 0, 0)
        b.text:SetWidth(190); b.text:SetWordWrap(false)
        b.num = Font(b, "GameFontHighlightSmall", "RIGHT", 0, 0)
        b.num:SetJustifyH("RIGHT")
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(); hl:SetColorTexture(1, 0.82, 0, 0.12)
        b:SetScript("OnClick", function(self)
            if self.recipeID and adapter then
                ns.Try("craft", adapter.Select, self.recipeID)
                C_Timer.After(0.1, function() ns.RefreshCraftPanel(true) end)
            end
        end)
        f.extra[i] = b
    end

    local elapsed = 0
    f:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.25 then return end
        elapsed = 0
        ns.Try("craft", ns.RefreshCraftPanel)
    end)
    f:Hide()
    return f
end

local lastID, extraCache
local function ComputeExtra()
    local out = {}
    if not adapter then return out end
    local ids = adapter.All()
    for _, id in ipairs(ids) do
        local ok, r = pcall(adapter.Recipe, id)
        if ok and r and #r.reagents > 0 then
            local mine, all = ns:CraftCounts(r)
            if all > mine then out[#out + 1] = { id = id, name = r.name, mine = mine, all = all } end
        end
    end
    table.sort(out, function(a, b) return (a.all - a.mine) > (b.all - b.mine) end)
    return out
end

function ns.RefreshCraftPanel(force)
    if not panel or not panel:IsShown() or not adapter then return end
    local id = adapter.Selected()
    if id == lastID and not force and not panel.dirty then return end
    if id ~= lastID then
        local r0 = id and adapter.Recipe(id)
        local _, all0 = 0, 0
        if r0 then _, all0 = ns:CraftCounts(r0) end
        quantity = math.max(1, all0 or 1)
    end
    lastID = id
    panel.dirty = false
    local r = id and adapter.Recipe(id)
    current = r
    local y = -70
    if not r then
        panel.recipe:SetText("|cffaaaaaaPick a recipe|r")
        panel.counts:SetText("")
        for _, row in ipairs(panel.rows) do row:Hide() end
    else
        local q = r.product and select(3, ns.GetItemInfo(r.product))
        local color = (q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q] and ITEM_QUALITY_COLORS[q].hex) or "|cffffffff"
        panel.recipe:SetText(color .. (r.name or "?") .. "|r")
        local mine, all = ns:CraftCounts(r)
        panel.counts:SetText(string.format("You can make: |cffffffff%d|r     With everyone: |cff7fff7f%d|r", mine, all))
        local _, myKey = ns:Me()
        for i, row in ipairs(panel.rows) do
            local rg = r.reagents[i]
            if rg then
                local total, _, _, by = ns:Count(rg.itemID, false, true)
                local b = by[myKey]
                local bags = b and b.bags or 0
                row.itemID = rg.itemID
                row.icon:SetTexture(ns.ItemIcon(rg.itemID))
                row.name:SetText(rg.qty .. "x " .. ns:ItemName(rg.itemID))
                local enough = total >= rg.qty * quantity
                row.have:SetText(string.format("bags |cffffffff%d|r  all %s%d|r", bags,
                    enough and "|cff7fff7f" or "|cffff6060", total))
                -- Ask a sharing partner when your own characters are short
                local own = 0
                for key, b2 in pairs(by) do
                    if not ns.IsPartnerKey(key) then own = own + b2.total - (b2.equip or 0) end
                end
                local short = rg.qty * quantity - own
                local acc = short > 0 and ns:PartnerHolding(rg.itemID) or nil
                if acc and not row.ask and ns.UI and ns.UI.AskButton then
                    row.ask = ns.UI.AskButton(row, 36)
                    row.ask:SetPoint("LEFT", row, "RIGHT", 4, 0)
                end
                if row.ask then row.ask:SetAsk(acc, rg.itemID, short, r.name) end
                row:Show()
                y = -70 - i * 21
            else
                row:Hide()
            end
        end
    end
    y = y - 6
    -- quantity and shortfall
    panel.qtyLabel:ClearAllPoints(); panel.qtyLabel:SetPoint("TOPLEFT", 12, y - 3)
    panel.qtyLabel:SetText("Plan to make:")
    panel.minus:ClearAllPoints(); panel.minus:SetPoint("TOPLEFT", 110, y)
    panel.qty:ClearAllPoints(); panel.qty:SetPoint("LEFT", panel.minus, "RIGHT", 2, 0)
    panel.plus:ClearAllPoints(); panel.plus:SetPoint("LEFT", panel.qty, "RIGHT", 2, 0)
    panel.qty:SetText(quantity)
    local showQty = r ~= nil
    panel.qtyLabel:SetShown(showQty); panel.minus:SetShown(showQty); panel.plus:SetShown(showQty); panel.qty:SetShown(showQty)
    y = y - 26
    local lines = {}
    if r then
        for _, rg in ipairs(r.reagents) do
            local total = ns:Count(rg.itemID, false, true)
            local missing = rg.qty * quantity - total
            if missing > 0 then
                lines[#lines + 1] = string.format("|cffff6060%d|r %s", missing, ns:ItemName(rg.itemID))
            end
        end
        if #lines > 0 then
            table.insert(lines, 1, "|cffffd100Still to gather:|r")
        else
            lines[1] = "|cff7fff7fYour characters have everything for " .. quantity .. ".|r"
        end
    end
    panel.shortfall:ClearAllPoints(); panel.shortfall:SetPoint("TOPLEFT", 12, y)
    panel.shortfall:SetText(table.concat(lines, "\n"))
    y = y - (r and (panel.shortfall:GetStringHeight() + 8) or 0)

    -- prices
    local mt = {}
    if r and ns.HasAuctionator() then
        local cost, value = ns:RecipeCost(r)
        if cost then mt[#mt + 1] = "Materials (auction): " .. ns.FormatMoney(cost) end
        if value then
            mt[#mt + 1] = "Sells for: " .. ns.FormatMoney(value)
            if cost then
                local profit = value - cost
                mt[#mt + 1] = (profit >= 0 and "|cff7fff7fProfit: " or "|cffff6060Loss: ") .. ns.FormatMoney(math.abs(profit)) .. "|r per craft"
            end
        elseif r.product then
            mt[#mt + 1] = "|cffaaaaaaNo auction price yet for the result. Run a scan in Auctionator.|r"
        end
    elseif r and not ns.HasAuctionator() then
        mt[#mt + 1] = "|cffaaaaaaInstall Auctionator to see costs and profit.|r"
    end
    panel.money:ClearAllPoints(); panel.money:SetPoint("TOPLEFT", 12, y)
    panel.money:SetText(table.concat(mt, "\n"))
    if #mt > 0 then y = y - panel.money:GetStringHeight() - 10 end

    -- recipes that open up with alts' materials
    if force or not extraCache then extraCache = ComputeExtra() end
    panel.extraHeader:ClearAllPoints(); panel.extraHeader:SetPoint("TOPLEFT", 12, y)
    if #extraCache > 0 then
        panel.extraHeader:SetText("More you could make with everyone's materials:")
    else
        panel.extraHeader:SetText("|cffaaaaaaNo extra crafts unlocked by your other characters' materials.|r")
    end
    y = y - 18
    for i, b in ipairs(panel.extra) do
        local e = extraCache[i]
        if e then
            b.recipeID = e.id
            b.text:SetText(e.name or "?")
            b.num:SetText(string.format("%d |cff7fff7f-> %d|r", e.mine, e.all))
            b:ClearAllPoints(); b:SetPoint("TOPLEFT", 12, y)
            b:Show()
            y = y - 17
        else
            b:Hide()
        end
    end
    panel:SetHeight(math.max(200, -y + 14))
end

local function Attach()
    if not ns.db.settings.craftPanel then return end
    local a, name = ActiveAdapter()
    if not a then
        ns:Debug("craft", "Profession window not found yet.")
        return
    end
    adapter, adapterName = a, name
    ns.craftAdapter = name
    panel = panel or BuildPanel()
    local f = a.Frame()
    panel:ClearAllPoints()
    -- Default: clear of the profession window's side tabs. Drag it to move; the spot is remembered.
    local off = ns.db.craftPanelOffset or { x = 44, y = 0 }
    panel:SetPoint("TOPLEFT", f, "TOPRIGHT", off.x, off.y)
    panel.anchorFrame = f
    if not f.stashwiseHooked then
        f.stashwiseHooked = true
        f:HookScript("OnHide", function() if panel then panel:Hide() end end)
        f:HookScript("OnShow", function() C_Timer.After(0.1, function() ns.Try("craft", Attach) end) end)
    end
    lastID = nil
    extraCache = nil
    panel:Show()
    ns.RefreshCraftPanel(true)
    ns:Debug("craft", "Craft panel attached to the %s.", name)
end

for _, ev in ipairs({ "TRADE_SKILL_SHOW", "CRAFT_SHOW" }) do
    ns:On(ev, "craft", function() C_Timer.After(0.2, function() ns.Try("craft", Attach) end) end)
end
for _, ev in ipairs({ "TRADE_SKILL_CLOSE", "CRAFT_CLOSE" }) do
    ns:On(ev, "craft", function() if panel then panel:Hide() end end)
end
for _, ev in ipairs({ "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_UPDATE", "CRAFT_UPDATE" }) do
    ns:On(ev, "craft", function() if panel then panel.dirty = true end end)
end

ns:OnChange(function()
    if panel and panel:IsShown() then
        extraCache = nil
        panel.dirty = true
    end
end)
