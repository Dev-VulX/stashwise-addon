-- Dev-VulX shared look: tells Skin.lua which of this add-on's windows to style, and logs to this
-- add-on's recent activity (the add-on errors window). Same file in every Dev-VulX add-on.
local ADDON = ...
local PREFIXES = {
  ["LastWatch-Guild"] = { "LastWatch", "DevVulx" },
  Stashwise  = { "Stashwise", "DevVulx" },
  Tendwell   = { "Tendwell", "DevVulx" },
  Handiwork  = { "Handiwork", "DevVulx" },
  SeeYouSoon = { "SeeYouSoon", "DevVulx" },
  ChatScribe = { "DevVulx" },
}
local K = _G.DevVulxSkin
if not K or not K.Register then return end
pcall(K.Register, ADDON, PREFIXES[ADDON] or { "DevVulx" }, nil, function(msg)
  local R = _G.DevVulxErrors
  if R and R.Note then pcall(R.Note, ADDON, msg) end
end)
