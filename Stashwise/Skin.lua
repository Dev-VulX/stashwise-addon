-- Dev-VulX shared look (Skin.lua). The same file ships in every Dev-VulX add-on (Last Watch, Tendwell,
-- Stashwise, Handiwork, See You Soon, Chat Scribe); the newest copy loaded wins, like the error recorder.
--
-- It gives the add-ons' own windows the BetterBags look: deep blue-purple panels with a thin pale edge
-- and a soft glow along the top, big gold titles, flat outlined buttons, square check boxes, flat text
-- boxes, thin scroll bars with no arrows and a plain X to close. Delete, Remove and Clear buttons get a
-- red edge.
--
-- Left alone on purpose: anything secure or protected, action and class bars, item and spell buttons,
-- minimap buttons, Blizzard's own party frames, and anything during combat (it waits until combat ends).
-- Nothing here changes what a button does, only how it looks. Every step is wrapped, so a problem lands
-- in the add-on errors list and the window keeps working.

local VERSION = 1
local K = _G.DevVulxSkin
if K and (K.version or 0) >= VERSION then return end
K = K or {}
_G.DevVulxSkin = K
K.version = VERSION
K.prefixes = K.prefixes or {}     -- window names to skin, by prefix -> add-on that asked
K.skip = K.skip or {}             -- exact names never to skin
K.logs = K.logs or {}             -- add-on -> function(msg) for its recent activity
K.queue = K.queue or {}

local C = {
  bg     = { 0.055, 0.060, 0.170, 0.96 },   -- deep blue-purple panel
  bg2    = { 0.090, 0.095, 0.250, 0.96 },   -- buttons and boxes, a shade lighter
  glow   = { 0.36, 0.40, 0.95, 0.30 },      -- the soft glow along the top
  edge   = { 0.52, 0.60, 0.92, 0.75 },      -- thin pale edge
  gold   = { 1.00, 0.82, 0.36, 1 },         -- titles and accents
  text   = { 0.95, 0.91, 0.80, 1 },         -- cream button text
  hover  = { 0.20, 0.22, 0.48, 0.95 },
  red    = { 0.92, 0.36, 0.46, 0.95 },      -- Delete, Remove, Clear
}
K.colors = C
local WHITE = "Interface\\Buttons\\WHITE8x8"

local function Log(owner, msg)
  local f = owner and K.logs[owner]
  if f then pcall(f, msg) end
end

local function Safe(owner, what, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then
    Log(owner, "[skin] couldn't style " .. tostring(what) .. ": " .. tostring(err))
    local R = _G.DevVulxErrors
    if R and R.Record then pcall(R.Record, "error", "skin (" .. tostring(owner) .. ") " .. tostring(what) .. ": " .. tostring(err)) end
  end
  return ok
end

local function Protected(f)
  if not f or not f.IsProtected then return false end
  local ok, p = pcall(f.IsProtected, f)
  return ok and p
end

local function Hide(t) if t and t.SetAlpha then t:SetAlpha(0) end end

-- A flat fill and a 1-pixel edge drawn with plain textures (works on any frame).
local function Box(f, fill, edge, layer)
  if f.__dvBox then return f.__dvBox end
  local b = {}
  b.fill = f:CreateTexture(nil, layer or "BACKGROUND", nil, -8)
  b.fill:SetTexture(WHITE); b.fill:SetAllPoints(f)
  b.fill:SetVertexColor(unpack(fill))
  local function Line(p1, p2, w, h)
    local t = f:CreateTexture(nil, "BORDER", nil, 7)
    t:SetTexture(WHITE); t:SetVertexColor(unpack(edge))
    t:SetPoint(p1); t:SetPoint(p2)
    if w then t:SetWidth(1) else t:SetHeight(1) end
    return t
  end
  b.top = Line("TOPLEFT", "TOPRIGHT", nil, true)
  b.bottom = Line("BOTTOMLEFT", "BOTTOMRIGHT", nil, true)
  b.left = Line("TOPLEFT", "BOTTOMLEFT", true)
  b.right = Line("TOPRIGHT", "BOTTOMRIGHT", true)
  function b:Edge(r, g, bl, a) for _, k in ipairs({ "top", "bottom", "left", "right" }) do self[k]:SetVertexColor(r, g, bl, a) end end
  f.__dvBox = b
  return b
end

-- Blizzard's window art, under any of the names the templates use.
local ART = { "NineSlice", "Bg", "TitleBg", "TopTileStreaks", "PortraitContainer", "portrait", "TopLeftCorner",
  "TopRightCorner", "TopBorder", "BotLeftCorner", "BotRightCorner", "BottomBorder", "LeftBorder", "RightBorder",
  "InsetBg", "BorderFrame", "Border" }

local function CleanArt(f)
  for _, k in ipairs(ART) do
    local r = f[k]
    if r then
      if r.Hide and r.GetObjectType and r:GetObjectType() ~= "Texture" and r:GetObjectType() ~= "FontString" then r:Hide() else Hide(r) end
    end
  end
  if f.Inset then
    Hide(f.Inset.Bg)
    if f.Inset.NineSlice then f.Inset.NineSlice:Hide() end
    for _, k in ipairs({ "InsetBorderTop", "InsetBorderBottom", "InsetBorderLeft", "InsetBorderRight", "InsetBorderTopLeft",
      "InsetBorderTopRight", "InsetBorderBottomLeft", "InsetBorderBottomRight" }) do Hide(f.Inset[k]) end
  end
end

local function Title(f)
  local t = f.TitleText or (f.TitleContainer and f.TitleContainer.TitleText) or f.title or f.Title
  if t and t.SetFont and t.GetObjectType and t:GetObjectType() == "FontString" then
    local font = (GameFontNormalLarge and GameFontNormalLarge:GetFont()) or STANDARD_TEXT_FONT
    t:SetFont(font, 17, "")
    t:SetTextColor(unpack(C.gold))
    t:SetShadowOffset(1, -1); t:SetShadowColor(0, 0, 0, 0.9)
  end
end

local function CloseX(b)
  if not b or b.__dvSkin or Protected(b) then return end
  b.__dvSkin = true
  Hide(b:GetNormalTexture()); Hide(b:GetPushedTexture()); Hide(b:GetHighlightTexture()); Hide(b:GetDisabledTexture())
  if b.Border then Hide(b.Border) end
  local x = b:CreateFontString(nil, "OVERLAY")
  x:SetFont(STANDARD_TEXT_FONT, 16, "")
  x:SetPoint("CENTER", 0, 0); x:SetText("×"); x:SetTextColor(0.92, 0.92, 0.96)
  b:HookScript("OnEnter", function() x:SetTextColor(unpack(C.gold)) end)
  b:HookScript("OnLeave", function() x:SetTextColor(0.92, 0.92, 0.96) end)
end

function K.Window(f, owner)
  if not f or Protected(f) then return end
  if not f.__dvSkin then
    f.__dvSkin = true
    CleanArt(f)
    -- A window drawn with a backdrop keeps it, just invisible (and kept invisible if it's set again).
    local BD = { "Center", "TopEdge", "BottomEdge", "LeftEdge", "RightEdge", "TopLeftCorner", "TopRightCorner",
      "BottomLeftCorner", "BottomRightCorner" }
    local function NoBackdrop(self) for _, k in ipairs(BD) do Hide(self[k]) end end
    if f.SetBackdrop then NoBackdrop(f); hooksecurefunc(f, "SetBackdrop", NoBackdrop) end
    local b = Box(f, C.bg, C.edge)
    local g = f:CreateTexture(nil, "BACKGROUND", nil, -7)
    g:SetTexture(WHITE); g:SetPoint("TOPLEFT", 1, -1); g:SetPoint("TOPRIGHT", -1, -1); g:SetHeight(60)
    if g.SetGradient and CreateColor then
      g:SetGradient("VERTICAL", CreateColor(C.bg[1], C.bg[2], C.bg[3], 0), CreateColor(unpack(C.glow)))
    else
      g:SetVertexColor(C.glow[1], C.glow[2], C.glow[3], 0.12)
    end
    b.glow = g
    Title(f)
    CloseX(f.CloseButton or (f.TitleContainer and f.TitleContainer.CloseButton))
    Log(owner, "[skin] styled " .. (f.GetName and f:GetName() or "a window"))
  end
  K.Walk(f, owner)
end

-- Buttons ---------------------------------------------------------------------------------------
local DANGER = { "delete", "remove", "clear", "wipe", "reset", "stop sharing", "kick" }

local function IsPanelButton(b)
  if b.Left and b.Middle and b.Right then return true end
  local n = b.GetNormalTexture and b:GetNormalTexture()
  local tex = n and n.GetTexture and n:GetTexture()
  return type(tex) == "string" and tex:lower():find("panel%-button") ~= nil
end

function K.Button(b)
  if b.__dvSkin or Protected(b) then return end
  b.__dvSkin = true
  for _, k in ipairs({ "Left", "Middle", "Right", "LeftSeparator", "RightSeparator" }) do Hide(b[k]) end
  Hide(b:GetNormalTexture()); Hide(b:GetPushedTexture()); Hide(b:GetHighlightTexture()); Hide(b:GetDisabledTexture())
  local box = Box(b, C.bg2, C.edge, "BACKGROUND")
  local label = (b.GetText and b:GetText() or ""):lower()
  local danger = false
  for _, w in ipairs(DANGER) do if label:find(w, 1, true) then danger = true end end
  if danger then box:Edge(unpack(C.red)) end
  local fs = b.GetFontString and b:GetFontString()
  if fs then fs:SetTextColor(unpack(C.text)) end
  b:HookScript("OnEnter", function() box.fill:SetVertexColor(unpack(C.hover)) end)
  b:HookScript("OnLeave", function() box.fill:SetVertexColor(unpack(C.bg2)) end)
  b:HookScript("OnDisable", function() if fs then fs:SetTextColor(0.5, 0.5, 0.55) end end)
  b:HookScript("OnEnable", function() if fs then fs:SetTextColor(unpack(C.text)) end end)
  if b.IsEnabled and not b:IsEnabled() and fs then fs:SetTextColor(0.5, 0.5, 0.55) end
end

-- Tabs: flat text, a gold line under the one you're on.
function K.Tab(t)
  if t.__dvSkin or Protected(t) then return end
  t.__dvSkin = true
  for _, k in ipairs({ "Left", "Middle", "Right", "LeftActive", "MiddleActive", "RightActive", "LeftDisabled",
    "MiddleDisabled", "RightDisabled", "LeftHighlight", "MiddleHighlight", "RightHighlight" }) do Hide(t[k]) end
  Hide(t:GetHighlightTexture())
  local line = t:CreateTexture(nil, "OVERLAY")
  line:SetTexture(WHITE); line:SetVertexColor(unpack(C.gold)); line:SetHeight(2)
  line:SetPoint("BOTTOMLEFT", 8, 4); line:SetPoint("BOTTOMRIGHT", -8, 4)
  t.__dvLine = line
  local function Update()
    -- The game disables the tab you're on.
    local on = t.IsEnabled and not t:IsEnabled()
    line:SetShown(on)
    local fs = t.GetFontString and t:GetFontString()
    if fs then if on then fs:SetTextColor(unpack(C.gold)) else fs:SetTextColor(unpack(C.text)) end end
  end
  t:HookScript("OnEnable", Update); t:HookScript("OnDisable", Update); t:HookScript("OnShow", Update)
  Update()
end

-- Check boxes and radio buttons: a square box, gold fill when on.
function K.Check(c)
  if c.__dvSkin or Protected(c) then return end
  c.__dvSkin = true
  Hide(c:GetNormalTexture()); Hide(c:GetPushedTexture()); Hide(c:GetHighlightTexture()); Hide(c:GetDisabledCheckedTexture())
  local s = math.min(c:GetHeight() > 0 and c:GetHeight() or 22, 22) - 8
  local holder = CreateFrame("Frame", nil, c)
  holder:SetSize(s, s); holder:SetPoint("CENTER", c, "CENTER", 0, 0)
  holder:SetFrameLevel(c:GetFrameLevel())
  Box(holder, C.bg2, C.edge, "BACKGROUND")
  local chk = c:GetCheckedTexture()
  if chk then
    chk:SetTexture(WHITE); chk:SetVertexColor(unpack(C.gold))
    chk:ClearAllPoints(); chk:SetPoint("TOPLEFT", holder, "TOPLEFT", 3, -3); chk:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -3, 3)
    if chk.SetDesaturated then chk:SetDesaturated(false) end
  end
  c:HookScript("OnEnter", function() holder.__dvBox:Edge(unpack(C.gold)) end)
  c:HookScript("OnLeave", function() holder.__dvBox:Edge(unpack(C.edge)) end)
end

-- Text boxes: flat, with an edge.
function K.Edit(e)
  if e.__dvSkin or Protected(e) then return end
  e.__dvSkin = true
  for _, k in ipairs({ "Left", "Middle", "Right", "Mid" }) do Hide(e[k]) end
  local holder = CreateFrame("Frame", nil, e)
  holder:SetPoint("TOPLEFT", -5, 0); holder:SetPoint("BOTTOMRIGHT", 0, 0)
  holder:SetFrameLevel(math.max(0, e:GetFrameLevel() - 1))
  Box(holder, { 0.03, 0.035, 0.11, 0.95 }, C.edge, "BACKGROUND")
  e:HookScript("OnEditFocusGained", function() holder.__dvBox:Edge(unpack(C.gold)) end)
  e:HookScript("OnEditFocusLost", function() holder.__dvBox:Edge(unpack(C.edge)) end)
end

-- Scroll bars: thin, no arrows.
function K.Scroll(sf)
  local sb = sf.ScrollBar or (sf.GetName and sf:GetName() and _G[sf:GetName() .. "ScrollBar"])
  if not sb or sb.__dvSkin or Protected(sb) then return end
  sb.__dvSkin = true
  for _, k in ipairs({ "ScrollUpButton", "ScrollDownButton", "Back", "Forward" }) do
    local a = sb[k] or (sb.GetName and sb:GetName() and _G[sb:GetName() .. k])
    if a then a:SetAlpha(0); if a.EnableMouse then a:EnableMouse(false) end end
  end
  for _, r in ipairs({ sb:GetRegions() }) do
    if r.GetObjectType and r:GetObjectType() == "Texture" and r ~= (sb.GetThumbTexture and sb:GetThumbTexture()) then r:SetAlpha(0) end
  end
  local thumb = sb.GetThumbTexture and sb:GetThumbTexture()
  if thumb then thumb:SetTexture(WHITE); thumb:SetVertexColor(C.edge[1], C.edge[2], C.edge[3], 0.8); thumb:SetWidth(5) end
  local track = sb.Track
  if track then
    for _, r in ipairs({ track:GetRegions() }) do r:SetAlpha(0) end
    local t = track.Thumb
    if t then
      for _, r in ipairs({ t:GetRegions() }) do r:SetAlpha(0) end
      local f = t:CreateTexture(nil, "ARTWORK"); f:SetTexture(WHITE); f:SetVertexColor(C.edge[1], C.edge[2], C.edge[3], 0.8)
      f:SetPoint("TOP"); f:SetPoint("BOTTOM"); f:SetWidth(5)
    end
  end
end

-- Walk a window and everything in it. Skips secure/protected frames and anything with icons
-- (item, spell and action buttons keep Blizzard's look).
local function Visit(f, owner, depth)
  if depth > 12 or not f or f.__dvNoSkin or Protected(f) then return end
  local kind = f.GetObjectType and f:GetObjectType()
  if kind == "CheckButton" then
    if not (f.icon or f.Icon) then Safe(owner, "a check box", K.Check, f) end
  elseif kind == "Button" then
    local name = f.GetName and f:GetName()
    if name and name:find("Tab%d+$") or (f.LeftActive and f.RightActive) then Safe(owner, "a tab", K.Tab, f)
    elseif name and name:find("CloseButton") then Safe(owner, "a close button", CloseX, f)
    elseif IsPanelButton(f) then Safe(owner, "a button", K.Button, f) end
  elseif kind == "EditBox" then
    if f.Left or f.Middle or f.Right or f.Mid then Safe(owner, "a text box", K.Edit, f) end
  elseif kind == "ScrollFrame" then
    Safe(owner, "a scroll bar", K.Scroll, f)
  end
  if f.CloseButton and not f.CloseButton.__dvSkin then Safe(owner, "a close button", CloseX, f.CloseButton) end
  for _, child in ipairs({ f:GetChildren() }) do Visit(child, owner, depth + 1) end
end

function K.Walk(f, owner)
  if not f then return end
  if InCombatLockdown and InCombatLockdown() then K.queue[f] = owner or true; return end
  Visit(f, owner, 0)
end

-- Style a window now and every time it opens (rows and pop-ups made later get styled too).
function K.Hook(f, owner)
  if not f or f.__dvHooked or Protected(f) then return end
  f.__dvHooked = true
  Safe(owner, f.GetName and f:GetName() or "a window", K.Window, f, owner)
  f:HookScript("OnShow", function(self)
    K.Walk(self, owner)
    if C_Timer then C_Timer.After(0.1, function() K.Walk(self, owner) end) end
  end)
end

-- An add-on says which of its windows to style (by name prefix), and where to log.
function K.Register(owner, prefixes, skip, log)
  for _, p in ipairs(prefixes or {}) do K.prefixes[p] = owner end
  for _, n in ipairs(skip or {}) do K.skip[n] = true end
  if log then K.logs[owner] = log end
  -- Windows that already exist
  for p in pairs(K.prefixes) do
    for _, n in ipairs(K.known or {}) do
      if n:sub(1, #p) == p and _G[n] then K.Hook(_G[n], K.prefixes[p]) end
    end
  end
  Log(owner, "[skin] working (look version " .. VERSION .. ")")
end

local function OwnerOf(name)
  if type(name) ~= "string" or K.skip[name] then return nil end
  if name:find("Bar$") or name:find("Bar%d") or name:find("Strip") or name:find("Button$") or name:find("MinimapButton") then return nil end
  for p, owner in pairs(K.prefixes) do
    if name:sub(1, #p) == p then return owner end
  end
end

if not K.hooked then
  K.hooked = true
  K.known = {}
  hooksecurefunc("CreateFrame", function(kind, name, parent)
    if kind ~= "Frame" or type(name) ~= "string" or parent ~= UIParent then return end
    K.known[#K.known + 1] = name
    local owner = OwnerOf(name)
    if not owner then return end
    -- Wait a moment so the add-on finishes building the window first.
    C_Timer.After(0, function() local f = _G[name]; if f then K.Hook(f, owner) end end)
  end)
  local ev = CreateFrame("Frame")
  ev:RegisterEvent("PLAYER_REGEN_ENABLED")
  ev:SetScript("OnEvent", function()
    local q = K.queue; K.queue = {}
    for f, owner in pairs(q) do K.Walk(f, owner ~= true and owner or nil) end
  end)
end
