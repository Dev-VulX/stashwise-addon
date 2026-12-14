-- Stashwise: small UI building blocks shared by the window.
local _, ns = ...
local UI = {}
ns.UI = UI

UI.GOLD = { 1, 0.82, 0 }
UI.BLUE = "|cff7fb8ff"

function UI.Text(parent, template, text)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
    fs:SetJustifyH("LEFT")
    if text then fs:SetText(text) end
    return fs
end

function UI.Button(parent, text, width, height, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width or 110, height or 24)
    b:SetText(text)
    if onClick then b:SetScript("OnClick", function(self, btn) ns.Try("ui", onClick, self, btn) end) end
    return b
end

function UI.Check(parent, label, get, set, tip)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    local text = cb.Text or cb.text
    if not text then
        text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        text:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    end
    text:SetText(label)
    cb.label = text
    cb.Refresh = function(self) self:SetChecked(get() and true or false) end
    cb:SetScript("OnClick", function(self) ns.Try("ui", set, self:GetChecked() and true or false) end)
    if tip then
        cb:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(label)
            GameTooltip:AddLine(tip, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    cb:Refresh()
    return cb
end

function UI.Search(parent, width, onChange, hintText)
    local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    e:SetSize(width or 200, 22)
    e:SetAutoFocus(false)
    e:SetMaxLetters(60)
    local hint = UI.Text(e, "GameFontDisableSmall", hintText or "Search items...")
    hint:SetPoint("LEFT", 4, 0)
    e:SetScript("OnTextChanged", function(self)
        hint:SetShown(self:GetText() == "")
        ns.Try("ui", onChange, self:GetText())
    end)
    e:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return e
end

-- A drop-down: a button that opens Blizzard's own menu (or cycles if the
-- menu system is missing). items() returns { {text=, value=}, ... }.
function UI.Dropdown(parent, width, items, getValue, onSelect)
    local b = UI.Button(parent, "", width or 150, 22)
    local arrow = b:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(12, 12)
    arrow:SetPoint("RIGHT", -6, 0)
    arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    arrow:SetRotation(-math.pi / 2)
    local function textFor(v)
        for _, it in ipairs(items()) do if it.value == v then return it.text end end
        return "?"
    end
    b.Refresh = function(self) self:SetText(textFor(getValue())) end
    b:SetScript("OnClick", function(self)
        local list = items()
        if MenuUtil and MenuUtil.CreateContextMenu then
            MenuUtil.CreateContextMenu(self, function(_, root)
                for _, it in ipairs(list) do
                    root:CreateRadio(it.text, function() return getValue() == it.value end, function()
                        ns.Try("ui", onSelect, it.value)
                        self:Refresh()
                    end)
                end
            end)
        else
            local cur, nextIndex = getValue(), 1
            for i, it in ipairs(list) do if it.value == cur then nextIndex = i % #list + 1 end end
            ns.Try("ui", onSelect, list[nextIndex].value)
            self:Refresh()
        end
    end)
    b:Refresh()
    return b
end

-- A virtual list: only visible rows exist; mouse wheel and a draggable
-- thumb scroll it. make(row) builds a row once; fill(row, item) fills it.
function UI.List(parent, rowHeight, make, fill)
    local list = CreateFrame("Frame", nil, parent)
    list.rowHeight = rowHeight
    list.items = {}
    list.offset = 0
    list.rows = {}

    local track = CreateFrame("Frame", nil, list)
    track:SetWidth(8)
    track:SetPoint("TOPRIGHT", 0, 0)
    track:SetPoint("BOTTOMRIGHT", 0, 0)
    local tbg = track:CreateTexture(nil, "BACKGROUND")
    tbg:SetAllPoints()
    tbg:SetColorTexture(1, 1, 1, 0.06)
    local thumb = CreateFrame("Button", nil, track)
    thumb:SetWidth(8)
    local tt = thumb:CreateTexture(nil, "ARTWORK")
    tt:SetAllPoints()
    tt:SetColorTexture(1, 0.82, 0, 0.45)
    list.track, list.thumb = track, thumb

    local function visibleCount()
        return math.max(1, math.floor((list:GetHeight() or 0) / rowHeight))
    end
    local function maxOffset()
        return math.max(0, #list.items - visibleCount())
    end

    function list:Layout()
        local n = visibleCount()
        for i = 1, n do
            local row = self.rows[i]
            if not row then
                row = CreateFrame("Button", nil, self)
                row:SetHeight(rowHeight)
                row:SetPoint("TOPLEFT", 0, -(i - 1) * rowHeight)
                row:SetPoint("RIGHT", track, "LEFT", -4, 0)
                local hl = row:CreateTexture(nil, "HIGHLIGHT")
                hl:SetAllPoints()
                hl:SetColorTexture(1, 0.82, 0, 0.10)
                if i % 2 == 0 then
                    local stripe = row:CreateTexture(nil, "BACKGROUND")
                    stripe:SetAllPoints()
                    stripe:SetColorTexture(1, 1, 1, 0.03)
                end
                row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                ns.Try("ui", make, row)
                self.rows[i] = row
            end
        end
        for i = n + 1, #self.rows do self.rows[i]:Hide() end
        self.visible = n
    end

    function list:Update()
        if not self.visible then self:Layout() end
        self.offset = math.min(self.offset, maxOffset())
        for i = 1, self.visible do
            local row = self.rows[i]
            local item = self.items[self.offset + i]
            if item then
                row.item = item
                ns.Try("ui", fill, row, item)
                row:Show()
            else
                row.item = nil
                row:Hide()
            end
        end
        local total = #self.items
        if total <= self.visible then
            thumb:Hide()
        else
            local h = track:GetHeight()
            local th = math.max(20, h * self.visible / total)
            thumb:SetHeight(th)
            local pos = (h - th) * (self.offset / maxOffset())
            thumb:ClearAllPoints()
            thumb:SetPoint("TOP", track, "TOP", 0, -pos)
            thumb:Show()
        end
    end

    function list:SetItems(items)
        self.items = items or {}
        self:Update()
    end

    function list:Scroll(delta)
        self.offset = math.max(0, math.min(maxOffset(), self.offset - delta * 3))
        self:Update()
    end

    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(self, delta) self:Scroll(delta) end)
    list:SetScript("OnSizeChanged", function(self) self:Layout(); self:Update() end)

    thumb:RegisterForDrag("LeftButton")
    thumb:SetScript("OnDragStart", function(self) self.dragging = true end)
    thumb:SetScript("OnDragStop", function(self) self.dragging = false end)
    thumb:SetScript("OnUpdate", function(self)
        if not self.dragging then return end
        local _, cy = GetCursorPosition()
        cy = cy / (track:GetEffectiveScale() or 1)
        local top, bottom = track:GetTop(), track:GetBottom()
        if not top or not bottom or top == bottom then return end
        local frac = (top - cy) / (top - bottom)
        list.offset = math.floor(math.max(0, math.min(1, frac)) * maxOffset() + 0.5)
        list:Update()
    end)
    return list
end

-- Item row helpers used by several pages.
function UI.ItemRowParts(row)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(row:GetHeight() - 4, row:GetHeight() - 4)
    row.icon:SetPoint("LEFT", 4, 0)
    row.name = UI.Text(row, "GameFontHighlight")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetWordWrap(false)
    row.right = UI.Text(row, "GameFontHighlightSmall")
    row.right:SetPoint("RIGHT", -6, 0)
    row.right:SetJustifyH("RIGHT")
    row.mid = UI.Text(row, "GameFontHighlightSmall")
    row.mid:SetWordWrap(false)
    row:SetScript("OnEnter", function(self)
        local it = self.item
        if not it then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if it.link then GameTooltip:SetHyperlink(it.link)
        elseif it.id then GameTooltip:SetHyperlink("item:" .. it.id)
        elseif it.tip then GameTooltip:AddLine(it.tip, 1, 1, 1, true) end
        if it.extraTip then GameTooltip:AddLine(it.extraTip, 0.5, 0.72, 1, true) end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- A small "Ask" button: sends a sharing partner a request for an item.
function UI.AskButton(parent, width)
    local b = UI.Button(parent, "Ask", width or 44, 18, function(self)
        local a = self.ask
        if a then ns:AskPartner(a.acc, a.id, a.qty, a.forWhat) end
    end)
    b:SetScript("OnEnter", function(self)
        local a = self.ask
        if not a then return end
        local p = ns:Partners()[a.acc]
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Ask " .. (p and p.label or "them") .. " for this", 1, 1, 1)
        GameTooltip:AddLine("They get a pop-up saying what you need and which of their characters has it."
            .. ((p and not ns:PartnerOnline(p)) and " They're offline, so it waits until they log in." or ""), 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    function b:SetAsk(acc, id, qty, forWhat)
        if acc and id then
            self.ask = { acc = acc, id = id, qty = qty, forWhat = forWhat }
            self:Show()
        else
            self.ask = nil
            self:Hide()
        end
    end
    b:Hide()
    return b
end

function UI.QualityName(itemID, link)
    local name, _, quality = ns.GetItemInfo(link or itemID)
    name = name or ns:ItemName(itemID)
    local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if not quality then ns.RequestItem(itemID) end
    return (c and c.hex or "|cffffffff") .. name .. "|r", name
end

function UI.InsertLink(link)
    if not link then return end
    if ChatEdit_InsertLink and ChatEdit_InsertLink(link) then return end
    if ChatFrameUtil and ChatFrameUtil.InsertLink then ChatFrameUtil.InsertLink(link) end
end
