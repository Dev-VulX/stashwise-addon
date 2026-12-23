-- Stashwise: "Bank full stacks". Only when you press the button at the bank:
-- every full stack in your bags goes to the bank, partial stacks stay in your
-- bags so they can keep filling. Quest items, ammo and anything in a quiver
-- or other special bag are left alone.
local _, ns = ...

local function MaxStack(itemID)
    local max = select(8, ns.GetItemInfo(itemID))
    return tonumber(max) or 0
end

local function BagType(bag)
    local ok, _, t = pcall(C_Container.GetContainerNumFreeSlots, bag)
    return ok and t or 0
end

local function QuestItems()
    local set = {}
    local me = ns:Me()
    for _, need in ipairs(me.quests or {}) do
        local id = need.itemID or ns:FindItemIDByName(need.name)
        if id then set[id] = true end
    end
    return set
end

function ns:FullStacksInBags()
    local out = {}
    if not (C_Container and C_Container.GetContainerItemInfo) then return out end
    local quests = QuestItems()
    for _, bag in ipairs(ns.BagIDs()) do
        if BagType(bag) == 0 then
            for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if info and info.itemID and not info.isLocked and not quests[info.itemID] then
                    local _, _, _, equipLoc = ns.GetItemInfoInstant(info.itemID)
                    local max = MaxStack(info.itemID)
                    if max > 1 and (info.stackCount or 0) >= max and equipLoc ~= "INVTYPE_AMMO" then
                        out[#out + 1] = { bag = bag, slot = slot, id = info.itemID }
                    end
                end
            end
        end
    end
    return out
end

local function EmptyBankSlots()
    local out = {}
    for _, bag in ipairs(ns.BankIDs()) do
        local n = C_Container.GetContainerNumSlots(bag) or 0
        if n > 0 and BagType(bag) == 0 then
            for slot = 1, n do
                if not C_Container.GetContainerItemInfo(bag, slot) then
                    out[#out + 1] = { bag = bag, slot = slot }
                end
            end
        end
    end
    return out
end

local function Pickup(bag, slot)
    if C_Container.PickupContainerItem then C_Container.PickupContainerItem(bag, slot)
    elseif PickupContainerItem then PickupContainerItem(bag, slot) end
end

local function MoveOne(src, dst)
    Pickup(src.bag, src.slot)
    Pickup(dst.bag, dst.slot)
    if CursorHasItem and CursorHasItem() then
        ClearCursor()
        return false
    end
    return true
end

local queue, moving, perClick = nil, false, false
local button

local function Finish(moved, reason)
    moving = false
    queue = nil
    if reason then ns:Warn("bank", "%s", reason) end
    ns:Info("bank", "Moved %d full %s to the bank.", moved, ns.Plural(moved, "stack", "stacks"))
    if ns.UpdateBankButton then ns.UpdateBankButton() end
end

local function Step(moved)
    if not ns.bankOpen then return Finish(moved, "Bank closed before all stacks were moved.") end
    if InCombatLockdown and InCombatLockdown() then return Finish(moved, "Stopped: you entered combat.") end
    local stacks = ns:FullStacksInBags()
    if #stacks == 0 then return Finish(moved) end
    local empty = EmptyBankSlots()
    if #empty == 0 then
        if UIErrorsFrame then UIErrorsFrame:AddMessage("Stashwise: your bank is full.", 1, 0.4, 0.3) end
        return Finish(moved, "Bank is full.")
    end
    local src = stacks[1]
    if not MoveOne(src, empty[1]) then return Finish(moved, "The game refused the move.") end
    -- check the item really left the bag; if not, the client wants one click per move
    C_Timer.After(0.35, function()
        ns.Try("bank", function()
            local still = C_Container.GetContainerItemInfo(src.bag, src.slot)
            if still and still.itemID == src.id and not still.isLocked then
                if moved == 0 and not perClick then
                    perClick = true
                    ns:Warn("bank", "Automatic moves are blocked here; switching to one stack per click.")
                end
                return Finish(moved)
            end
            if perClick then return Finish(moved + 1) end
            Step(moved + 1)
        end)
    end)
end

function ns.BankFullStacks()
    if moving or not ns.bankOpen then return end
    if InCombatLockdown and InCombatLockdown() then return end
    moving = true
    ns:Info("bank", "Banking full stacks%s.", perClick and " (one per click)" or "")
    Step(0)
    if ns.UpdateBankButton then ns.UpdateBankButton() end
end

---------------------------------------------------------------------------
-- Button: a tab sitting on top of the bank window (Blizzard's or BetterBags').
---------------------------------------------------------------------------
local function Build(parent)
    local b = CreateFrame("Button", "StashwiseBankButton", parent, "BackdropTemplate")
    b:SetSize(170, 22)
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
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.label:SetPoint("LEFT", icon, "RIGHT", 5, 0)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", 3, -3); hl:SetPoint("BOTTOMRIGHT", -3, 3)
    hl:SetColorTexture(1, 0.82, 0, 0.15)
    b:SetScript("OnClick", function() ns.Try("bank", ns.BankFullStacks) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Bank full stacks")
        GameTooltip:AddLine("Moves every full stack from your bags to the bank. Partial stacks stay in your bags so they can keep filling.", 1, 1, 1, true)
        GameTooltip:AddLine("Left alone: items your quests need, ammo, and anything in a quiver or special bag.", 0.7, 0.7, 0.7, true)
        if perClick then GameTooltip:AddLine("This client allows one stack per click.", 1, 0.6, 0.3, true) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

function ns.UpdateBankButton()
    if not button then return end
    if not ns.bankOpen then button:Hide(); return end
    local n = #ns:FullStacksInBags()
    if moving then
        button.label:SetText("Moving...")
    elseif n == 0 then
        button.label:SetText("|cffaaaaaaNo full stacks in bags|r")
    else
        button.label:SetText(string.format("Bank full stacks (%d)", n))
    end
    button:SetWidth(button.label:GetStringWidth() + 36)
    button:Show()
end

local function Attach()
    local better = ns.BB.Bank()
    local bank = better or BankFrame
    if not bank then
        ns:Warn("bank", "Couldn't find a bank window for the full-stacks button.")
        return
    end
    button = button or Build(bank)
    button:SetParent(bank)
    button:SetFrameLevel(bank:GetFrameLevel() + 10)
    if better then
        ns.BB.Place(button, bank, "LEFT", 10)
    else
        ns.BB.Unplace(button)
        button:ClearAllPoints()
        button:SetPoint("BOTTOMLEFT", bank, "TOPLEFT", 60, -2)
    end
    ns.bankButtonAnchor = better and "BetterBags' bank window" or "Blizzard's bank window"
    ns.UpdateBankButton()
end

ns:On("BANKFRAME_OPENED", "bank", function() C_Timer.After(0.4, function() ns.Try("bank", Attach) end) end)
ns:On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "bank", function(_, kind)
    local PIT = Enum and Enum.PlayerInteractionType
    if PIT and kind == PIT.Banker then C_Timer.After(0.4, function() ns.Try("bank", Attach) end) end
end)
ns:On("BAG_UPDATE_DELAYED", "bank", function()
    if button and button:IsShown() and not moving then ns:Debounce("bankbutton", 0.3, ns.UpdateBankButton) end
end)
ns:On("BANKFRAME_CLOSED", "bank", function() if button then button:Hide() end end)
