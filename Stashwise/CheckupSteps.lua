-- Stashwise: its part of the add-on checkup (Checkup.lua runs it).
-- Every feature, tried one at a time. Nothing here moves items, mails anything or whispers anyone:
-- moving full stacks to the bank only ever happens from your own click.

local _, ns = ...
local CU = _G.DevVulxCheckup
if not CU then return end

local function Count(t) return ns.CountKeys(t) end
local function Shown(f) return f and f.IsShown and f:IsShown() end

local function Steps()
  local S = {}
  local function Add(name, fn, opts)
    local st = { name = name, fn = fn }
    for k, v in pairs(opts or {}) do st[k] = v end
    S[#S + 1] = st
  end
  local wasOpen

  Add("Saved data loaded", function()
    if not ns.db then return false, "StashwiseDB isn't loaded" end
    if ns.persistStatus and ns.persistStatus:find("WARNING") then return false, ns.persistStatus end
    return Count(ns.db.chars) .. " characters, " .. tostring(ns.persistStatus or "")
  end)
  Add("This character's details", function()
    ns:ScanCharacter()
    local me = ns:Me()
    return "level " .. tostring(me.level) .. " " .. tostring(me.classFile) .. ", " .. ns.FormatMoney(me.gold or 0)
  end)
  Add("Read your bags", function()
    ns:ScanBags()
    local me = ns:Me()
    return Count(me.bags) .. " kinds of items, " .. tostring(me.bagFree) .. "/" .. tostring(me.bagSlots) .. " free"
  end)
  Add("Read what you're wearing", function() ns:ScanEquipped(); return #(ns:Me().gear or {}) .. " gear pieces known" end)
  Add("Read your bank", function()
    if not ns.bankOpen then return "SKIP", "only while your bank is open (stand at a banker and run it again to include it)" end
    ns:ScanBank()
    return Count(ns:Me().bank) .. " kinds of items"
  end)
  Add("Read your mailbox", function()
    if not Shown(_G.MailFrame) then return "SKIP", "only while a mailbox is open" end
    ns:ScanMail()
    return Count(ns:Me().mail) .. " kinds of items"
  end)
  Add("Everything, every character (index)", function()
    local idx = ns:Index()
    local hs = ns:Count(6948, true)
    ns:Holders(6948, true)
    return Count(idx) .. " kinds of items across your characters; Hearthstones: " .. tostring(hs) ..
      (ns:IsEveryday(6948) and " (left off tooltips)" or " (shown on tooltips)")
  end)
  Add("Quest items your characters hold", function()
    ns:ReadQuestNeeds()
    ns:RefreshQuests()
    local mine = ns:MyQuestMatches() or {}
    local others = ns:OthersNeedFromMe() or {}
    return #(ns:Me().quests or {}) .. " quest needs; " .. Count(mine) .. " found on other characters, " .. Count(others) .. " others need from you"
  end)
  Add("Recipes you can teach or hand out", function()
    ns:RecipeIndex()
    return Count(ns:RecipesToHandOut()) .. " recipes"
  end)
  Add("Gear upgrades for your other characters", function()
    local list, pending = ns:FindUpgrades()
    return Count(list) .. " upgrades" .. ((pending and pending ~= 0) and (", " .. tostring(pending) .. " items still loading") or "")
  end)
  Add("Greys you're keeping", function() return Count(ns:KeptGreysInBags()) .. " kept" end)
  Add("Kept for the Darkmoon Faire and reputations", function() return ns.NeededStatus() end)
  Add("Full stacks (counted, not moved)", function() return #ns:FullStacksInBags() .. " full stacks in your bags" end)
  Add("Prices", function()
    local v = ns.VendorPrice(2589)
    local ah = ns.HasAuctionator() and ns.AHPrice(2589)
    ns.UnitValue(2589)
    return "Linen Cloth vendor " .. tostring(v) .. ", auction " .. (ns.HasAuctionator() and tostring(ah) or "(Auctionator not installed)")
  end)
  Add("Your auctions (counted, nothing posted)", function()
    if not ns.AU.ready then return false, ns.AU.status or "not started" end
    ns:CheckVendorList()
    return ns:AuctionStatus()
  end)
  Add("Auction mail", function()
    if not Shown(_G.MailFrame) then return "SKIP", "only while a mailbox is open" end
    local found, new = ns:ReadAuctionMail()
    return tostring(found or 0) .. " auction letters, " .. tostring(new or 0) .. " new"
  end)
  Add("Vendor list items in your bags", function() return #ns:VendorListInBags() .. " kinds of items" end)
  Add("Profession window panel", function()
    local adapter, name = ns.CraftAdapter()
    if not adapter then return "SKIP", "only while a profession window is open" end
    ns.RefreshCraftPanel(true)
    ns:ScanRecipes()
    return "attached to " .. tostring(name)
  end)
  Add("Sharing with friends' accounts", function()
    local n = Count(ns:Partners())
    local avail = ns:AvailableToShare() or {}
    return n .. " sharing partners, " .. Count(avail) .. " others online with Stashwise; sent " .. ns.share.sent ..
      ", received " .. ns.share.recv .. ", waits " .. ns.share.throttled
  end)
  Add("Guild bank door for Last Watch", function()
    local API = _G.StashwiseAPI
    if not API then return false, "StashwiseAPI missing" end
    local key = API.GuildBankKey()
    local gb = API.GuildBank()
    return "picked: " .. tostring(key or "none") .. ", here now: " .. tostring(API.IsGuildBankHere()) ..
      ", " .. #(API.Characters() or {}) .. " characters" .. (gb and (", " .. #gb.items .. " kinds of items on it") or "")
  end)
  Add("Sales for other add-ons", function() return #_G.StashwiseAPI.Sales() .. " sales to share" end)
  Add("Self-test", function()
    local results = ns.RunSelfTest()
    local bad = {}
    for _, r in ipairs(results) do if not r.ok and not r.optional then bad[#bad + 1] = r.label end end
    if #bad > 0 then return false, "problems: " .. table.concat(bad, ", ") end
    return #results .. " checks fine"
  end)
  Add("Report builds", function() return #ns.BuildReport() .. " characters" end)
  Add("BetterBags", function()
    if not ns.BB.Addon() then return "SKIP", "not installed" end
    if not ns.BB.Backpack() then return false, ns.BB.Status() end
    return ns.BB.Status()
  end)
  Add("Backpack tab", function() ns.UpdateBackpackButton() end)
  Add("Bank full-stacks button", function() ns.UpdateBankButton() end)
  Add("Window opens", function()
    wasOpen = Shown(_G.StashwiseFrame)
    ns.OpenTab("items")
    if not Shown(_G.StashwiseFrame) then return false, "it didn't open" end
  end, { wait = 0.3 })
  for _, t in ipairs({ { "items", "Items" }, { "chars", "Characters" }, { "quests", "Quests" }, { "recipes", "Recipes" },
                       { "upgrades", "Upgrades" }, { "worth", "Worth" }, { "auctions", "Auctions" }, { "sharing", "Sharing" }, { "settings", "Settings" },
                       { "debug", "Debug" } }) do
    Add("Tab: " .. t[2], function() ns.OpenTab(t[1]) end, { wait = 0.4 })
  end
  Add("Window back the way it was", function()
    ns.OpenTab("items")
    if not wasOpen and _G.StashwiseFrame then _G.StashwiseFrame:Hide() end
  end)
  Add("Log saved", function() ns:SaveLog() end)
  return S
end

CU.Register({
  id = "Stashwise", title = "Stashwise", order = 3, addon = "Stashwise",
  version = function() return ns.version end,
  steps = Steps,
  store = function() if not ns.db then return nil end ns.db.checkup = ns.db.checkup or {}; return ns.db.checkup end,
  errorMark = function() return ns.errorCount or 0 end,
  errorsSince = function(mark)
    local out = {}
    for _, e in ipairs(ns.log) do
      if e.serial and e.serial > mark then out[#out + 1] = "[" .. tostring(e.cat) .. "] " .. tostring(e.msg) end
    end
    return out
  end,
  busy = function()
    local n = ns.ShareQueueSize and ns.ShareQueueSize() or 0
    if n > 0 then return true, n .. " sharing messages waiting" end
  end,
  report = function() return ns.BuildReport() end,
  onUncaught = function(msg) ns:Error("uncaught", "%s", msg) end,
  onBlocked = function(text) ns:Error("blocked", "%s", text) end,
  frames = { { "StashwiseFrame", -28, -1 }, { "StashwiseReport", -28, -1 } },
})
