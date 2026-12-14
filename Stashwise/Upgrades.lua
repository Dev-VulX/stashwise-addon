-- Stashwise: gear sitting on one character that another could wear.
-- Bound items only count for the character who owns them.
local _, ns = ...

-- Weapon subclasses each class can use (classic rules).
local WEAPONS = {
    WARRIOR = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 },
    PALADIN = { 0, 1, 4, 5, 6, 7, 8 },
    HUNTER  = { 0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18 },
    ROGUE   = { 2, 3, 4, 7, 13, 15, 16, 18 },
    PRIEST  = { 4, 10, 15, 19 },
    SHAMAN  = { 0, 1, 4, 5, 10, 13, 15 },
    MAGE    = { 7, 10, 15, 19 },
    WARLOCK = { 7, 10, 15, 19 },
    DRUID   = { 4, 5, 6, 10, 13, 15 },
}
local weaponSet = {}
for class, list in pairs(WEAPONS) do
    weaponSet[class] = {}
    for _, s in ipairs(list) do weaponSet[class][s] = true end
end

local LEATHER = { WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, SHAMAN = true, DRUID = true }

-- Armor subclass -> can this class (at this level) wear it?
local function CanWearArmor(class, level, sub)
    if sub == 0 or sub == 1 then return true end           -- misc (rings, necks, trinkets), cloth
    if sub == 2 then return LEATHER[class] end
    if sub == 3 then
        if class == "WARRIOR" or class == "PALADIN" then return true end
        if class == "HUNTER" or class == "SHAMAN" then return level >= 40 end
        return false
    end
    if sub == 4 then return (class == "WARRIOR" or class == "PALADIN") and level >= 40 end
    if sub == 6 then return class == "WARRIOR" or class == "PALADIN" or class == "SHAMAN" end
    if sub == 7 then return class == "PALADIN" end
    if sub == 8 then return class == "DRUID" end
    if sub == 9 then return class == "SHAMAN" end
    return false
end

local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 },
    INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
    INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}
local SLOT_NAMES = { "Head", "Neck", "Shoulder", "Shirt", "Chest", "Waist", "Legs", "Feet", "Wrist", "Hands",
    "Ring", "Ring", "Trinket", "Trinket", "Back", "Main hand", "Off hand", "Ranged", "Tabard" }

local function ItemLevel(link)
    local f = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
    local lvl = f and f(link)
    if not lvl then lvl = select(4, ns.GetItemInfo(link)) end
    return lvl or 0
end

-- Can this character use this item? Returns ok, minLevel.
function ns.CanUse(c, link)
    local _, _, quality, _, minLevel, _, _, _, equipLoc, _, _, classID, subID = ns.GetItemInfo(link)
    if not equipLoc then return nil end -- not cached yet
    if not SLOTS[equipLoc] then return false end
    if quality == 0 then return false end
    if quality == 1 and not ns.db.settings.upgradeWhites then return false end
    local class = c.classFile
    if not class then return false end
    local level = c.level or 1
    if classID == 2 then
        if not (weaponSet[class] and weaponSet[class][subID]) then return false end
    elseif classID == 4 then
        if not CanWearArmor(class, math.max(level, minLevel or 0), subID) then return false end
    else
        return false
    end
    if equipLoc == "INVTYPE_RELIC" then
        -- librams, idols and totems are already class-locked by subclass
    end
    return true, minLevel or 0, equipLoc
end

-- All upgrades across the account.
function ns:FindUpgrades()
    local out, pendingLoad = {}, 0
    local soon = self.db.settings.upgradeSoonLevels or 3
    for wearerKey, wearer in pairs(self.db.chars) do
        if wearer.classFile and wearer.equipped then
            for holderKey, holder in pairs(self.db.chars) do
                for _, g in ipairs(holder.gear or {}) do
                    if g.link and (holderKey == wearerKey or not g.bound) then
                        local ok, minLevel, equipLoc = ns.CanUse(wearer, g.link)
                        if ok == nil then
                            pendingLoad = pendingLoad + 1
                            ns.RequestItem(g.id)
                        elseif ok and minLevel <= (wearer.level or 1) + soon then
                            local ilvl = ItemLevel(g.link)
                            local worstSlot, worstLvl
                            for _, slot in ipairs(SLOTS[equipLoc]) do
                                local cur = wearer.equipped[slot]
                                local l = cur and ItemLevel(cur) or 0
                                if not worstLvl or l < worstLvl then worstSlot, worstLvl = slot, l end
                            end
                            -- A two-hander replaces the main hand; don't flag it over a 1h + shield setup
                            -- unless it clearly beats the main hand.
                            if worstLvl and ilvl > worstLvl then
                                out[#out + 1] = {
                                    wearer = wearerKey, holder = holderKey, where = g.where, link = g.link, id = g.id,
                                    ilvl = ilvl, oldLvl = worstLvl, slot = SLOT_NAMES[worstSlot] or "?",
                                    minLevel = minLevel, now = minLevel <= (wearer.level or 1),
                                }
                            end
                        end
                    end
                end
            end
        end
    end
    -- Keep only the best item per wearer and slot.
    local best = {}
    for _, u in ipairs(out) do
        local k = u.wearer .. ":" .. u.slot
        if not best[k] or u.ilvl > best[k].ilvl then best[k] = u end
    end
    -- Gear your characters can craft (from the recipes Stashwise has read), when it beats
    -- both what they wear and anything already in storage for that slot.
    local crafted = {}
    if self.RecipeIndex then
        for _, r in pairs(self:RecipeIndex().byName) do
            local pid = r.product
            if pid then
                local link = select(2, ns.GetItemInfo(pid))
                local bindType = select(14, ns.GetItemInfo(pid))
                for wearerKey, wearer in pairs(self.db.chars) do
                    if wearer.classFile and wearer.equipped and link then
                        -- bind-on-pickup crafts only help the character who makes them
                        local makers = {}
                        for key in pairs(r.knownBy) do
                            if bindType ~= 1 or key == wearerKey then makers[#makers + 1] = key end
                        end
                        local ok, minLevel, equipLoc = ns.CanUse(wearer, link)
                        if ok == nil then
                            pendingLoad = pendingLoad + 1
                            ns.RequestItem(pid)
                        elseif ok and #makers > 0 and minLevel <= (wearer.level or 1) + soon then
                            local ilvl = ItemLevel(link)
                            local worstSlot, worstLvl
                            for _, slot in ipairs(SLOTS[equipLoc]) do
                                local cur = wearer.equipped[slot]
                                local l = cur and ItemLevel(cur) or 0
                                if not worstLvl or l < worstLvl then worstSlot, worstLvl = slot, l end
                            end
                            local slotName = SLOT_NAMES[worstSlot] or "?"
                            local stored = best[wearerKey .. ":" .. slotName]
                            if worstLvl and ilvl > worstLvl and not (stored and stored.ilvl >= ilvl) then
                                table.sort(makers, function(a, b)
                                    if (a == wearerKey) ~= (b == wearerKey) then return a == wearerKey end
                                    return a < b
                                end)
                                -- how many could be made with everyone's materials, and what's short
                                local canMake, short = nil, {}
                                for rid, qty in pairs(r.reagents or {}) do
                                    local have = self:Count(rid, false, true)
                                    local k = math.floor(have / math.max(1, qty))
                                    canMake = canMake and math.min(canMake, k) or k
                                    if have < qty then short[#short + 1] = { id = rid, n = qty - have } end
                                end
                                local u = {
                                    wearer = wearerKey, crafted = true, makers = makers, prof = r.prof, recipe = r.name,
                                    link = link, id = pid, ilvl = ilvl, oldLvl = worstLvl, slot = slotName,
                                    minLevel = minLevel, now = minLevel <= (wearer.level or 1),
                                    canMake = canMake or 0, short = short,
                                }
                                local names = {}
                                for _, m in ipairs(makers) do
                                    local mc = self.db.chars[m]
                                    names[#names + 1] = mc and mc.name or m
                                end
                                local need = {}
                                for _, sh in ipairs(short) do need[#need + 1] = sh.n .. " " .. self:ItemName(sh.id) end
                                u.extraTip = string.format("Crafted: %s (%s), made by %s. %s", r.name, r.prof, table.concat(names, ", "),
                                    #need > 0 and ("Still need " .. table.concat(need, ", ") .. ".")
                                    or "Your characters have the materials between them.")
                                local k = wearerKey .. ":" .. slotName
                                if not crafted[k] or u.ilvl > crafted[k].ilvl then crafted[k] = u end
                            end
                        end
                    end
                end
            end
        end
    end
    local list = {}
    for _, u in pairs(best) do list[#list + 1] = u end
    for _, u in pairs(crafted) do list[#list + 1] = u end
    table.sort(list, function(a, b)
        if a.now ~= b.now then return a.now end
        if a.wearer ~= b.wearer then return a.wearer < b.wearer end
        return (a.ilvl - a.oldLvl) > (b.ilvl - b.oldLvl)
    end)
    if pendingLoad > 0 then self:Debug("upgrades", "%d items still loading from the server.", pendingLoad) end
    return list, pendingLoad
end
