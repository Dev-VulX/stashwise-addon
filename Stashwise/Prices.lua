-- Stashwise: prices. Auction prices come from Auctionator when it is
-- installed (optional). Without it, vendor prices are used.
local _, ns = ...

local CALLER = "Stashwise"

function ns.HasAuctionator()
    return Auctionator and Auctionator.API and Auctionator.API.v1
        and Auctionator.API.v1.GetAuctionPriceByItemID and true or false
end

-- Auction price in copper, or nil.
function ns.AHPrice(itemID)
    if not itemID or not ns.HasAuctionator() then return nil end
    local ok, price = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, CALLER, itemID)
    if ok and type(price) == "number" and price > 0 then return price end
    if not ok and not ns.ahErrorLogged then
        ns.ahErrorLogged = true
        ns:Warn("prices", "Auctionator price lookup failed: %s", tostring(price))
    end
    return nil
end

function ns.VendorPrice(itemID)
    local sell = select(11, ns.GetItemInfo(itemID))
    return (type(sell) == "number" and sell > 0) and sell or nil
end

-- Best known value of one item: auction price if known, else vendor.
function ns.UnitValue(itemID)
    local ah = ns.AHPrice(itemID)
    if ah then return ah, "ah" end
    local v = ns.VendorPrice(itemID)
    if v then return v, "vendor" end
    return 0, nil
end
