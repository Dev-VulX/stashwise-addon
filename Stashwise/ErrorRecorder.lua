-- Error recorder, shared by all of Dave's add-ons (Last Watch, Tendwell, Stashwise, Handiwork,
-- See You Soon, Chat Scribe). The same file ships in each one and loads first, so it catches
-- errors even while the rest of the add-on is still loading.
--
-- What it does:
--   * every error from any of these add-ons is written down: which add-on and version, the message,
--     where in the code, when it first and last happened, and how many times
--   * errors these add-ons catch themselves (so they never show a red box) are written down too
--   * the game blocking one of them ("action blocked") is written down too
--   * errors from other add-ons are kept as well (marked "not yours"), in case they're the cause
--   * it's saved in each add-on's own file in WTF\Account\<account>\SavedVariables when you log out
--     or /reload, so nothing is lost when the game closes
--   * a small notice pops up the first time a new error happens, with a button to see them all
--
-- Whichever copy loads first sets things up; the others just add their add-on to the list.

local ADDON = ...
local VERSION = 1

local R = _G.DevVulxErrors
if type(R) ~= "table" then
  R = { pending = {}, loaded = {}, order = {}, svNames = {}, toasted = {}, newCount = 0, newFrom = {} }
  _G.DevVulxErrors = R
end

local MINE = { ["Stashwise"] = true, ["Tendwell"] = true, ["Handiwork"] = true, ["SeeYouSoon"] = true,
               ["ChatScribe"] = true, ["LastWatch-Guild"] = true }
R.mine = R.mine or {}
for k in pairs(MINE) do R.mine[k] = true end
R.mine[ADDON] = true
R.svNames[ADDON] = (ADDON:gsub("[^%w]", "")) .. "Errors"   -- e.g. StashwiseErrors, LastWatchGuildErrors

local NICE = { ["LastWatch-Guild"] = "Last Watch", ["SeeYouSoon"] = "See You Soon", ["ChatScribe"] = "Chat Scribe" }
local MAX_MINE, MAX_OTHER = 100, 30

if (R.version or 0) <= VERSION then
  R.version = VERSION

  function R.Nice(addon) return NICE[addon] or addon or "?" end

  local function AddonVersion(addon)
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    if not get or not addon then return nil end
    local ok, v = pcall(get, addon, "Version")
    return ok and v or nil
  end

  -- Which add-on an error came from: the add-on named in the message (where it broke) wins;
  -- only if the message names none, the stack is searched, one of Dave's beating any other.
  function R.Whose(...)
    for i = 1, select("#", ...) do
      local text = select(i, ...)
      if type(text) == "string" then
        local first
        for name in text:gmatch("[Aa]dd[Oo]ns[/\\]([^/\\:%]]+)[/\\]") do
          if R.mine[name] then return name end
          first = first or name
        end
        if first then return first end
      end
    end
    return nil
  end

  -- The saved table for one of Dave's add-ons (only once the game has loaded its saved data).
  local function Store(addon)
    local sv = addon and R.svNames[addon]
    if not sv or not R.loaded[addon] then return nil end
    local t = _G[sv]
    if type(t) ~= "table" then t = {}; _G[sv] = t end
    t.list = t.list or {}
    return t
  end

  local function Stamp() return date("%m-%d %H:%M:%S") end

  local function Put(owner, e)
    local t = Store(owner)
    if not t then R.pending[#R.pending + 1] = { owner = owner, e = e }; return end
    local list = t.list
    for _, old in ipairs(list) do
      if old.addon == e.addon and old.msg == e.msg then
        -- the same error reported twice at once (once caught, once by the game) is one time, not two
        if not (old.lastAt and e.at and math.abs(e.at - old.lastAt) < 1) then old.count = (old.count or 1) + 1 end
        old.last, old.lastAt = e.first, e.at
        old.stack = old.stack ~= "" and old.stack or e.stack
        return
      end
    end
    list[#list + 1] = e
    local cap = e.notMine and MAX_OTHER or MAX_MINE
    local n = 0
    for _, x in ipairs(list) do if (x.notMine and true or false) == (e.notMine and true or false) then n = n + 1 end end
    if n > cap then
      for i, x in ipairs(list) do
        if (x.notMine and true or false) == (e.notMine and true or false) then table.remove(list, i); break end
      end
    end
  end

  -- kind: "error" (the game's red box), "caught" (an add-on caught it itself), "blocked" (the game
  -- stopped an action). hint: the add-on reporting it, when it says so itself.
  function R.Record(kind, msg, stack, hint)
    if R.busy then return end
    R.busy = true
    local ok = pcall(function()
      msg = tostring(msg or "?")
      stack = type(stack) == "string" and stack or ""
      local who = (hint and R.mine[hint] and hint) or R.Whose(msg, stack) or hint
      local mine = who and R.mine[who] or false
      local owner = mine and who or R.order[1]
      local e = {
        addon = who or "game or unknown add-on", kind = kind, msg = msg:sub(1, 800), stack = stack:sub(1, 1500),
        version = AddonVersion(who), first = Stamp(), last = Stamp(), count = 1,
        at = GetTime and GetTime() or nil, notMine = not mine or nil,
      }
      e.lastAt = e.at
      if owner then Put(owner, e) else R.pending[#R.pending + 1] = { e = e } end
      if mine then
        local key = who .. "\001" .. e.msg
        if not R.toasted[key] then
          R.toasted[key] = true
          R.newCount = R.newCount + 1
          R.newFrom[R.Nice(who)] = true
          if R.Toast then pcall(R.Toast) end
        end
      end
      if R.window and R.window:IsShown() and R.Fill then pcall(R.Fill) end
    end)
    R.busy = false
    return ok
  end

  -- Everything recorded, newest first: { addon, entry }.
  function R.All()
    local out = {}
    for _, owner in ipairs(R.order) do
      local t = Store(owner)
      for _, e in ipairs(t and t.list or {}) do out[#out + 1] = e end
    end
    for _, p in ipairs(R.pending) do out[#out + 1] = p.e end
    table.sort(out, function(a, b)
      if (a.notMine and 1 or 0) ~= (b.notMine and 1 or 0) then return not a.notMine end
      return (a.last or "") > (b.last or "")
    end)
    return out
  end

  function R.ClearAll()
    for _, owner in ipairs(R.order) do
      local t = Store(owner)
      if t then t.list = {} end
    end
    R.pending, R.toasted, R.newCount, R.newFrom = {}, {}, 0, {}
  end

  local function Flush(addon)
    local keep = {}
    for _, p in ipairs(R.pending) do
      local owner = p.owner or R.order[1]
      if owner and R.loaded[owner] then Put(owner, p.e) else keep[#keep + 1] = p end
    end
    R.pending = keep
    local t = Store(addon)
    if t then
      local game = GetBuildInfo and select(1, GetBuildInfo()) or "?"
      t.lastSession = { at = date("%Y-%m-%d %H:%M:%S"), version = AddonVersion(addon), game = game }
    end
  end
  R.Flush = Flush

  ---------------------------------------------------------------------------
  -- The notice and the window
  ---------------------------------------------------------------------------
  local function Backdrop(f, r, g, b)
    if not f.SetBackdrop then return end
    f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
                    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14,
                    insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    f:SetBackdropColor(0.06, 0.05, 0.04, 0.96)
    f:SetBackdropBorderColor(r or 0.8, g or 0.65, b or 0.3, 1)
  end

  local function Button(parent, text, w, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
  end

  local function Names()
    local n = {}
    for k in pairs(R.newFrom) do n[#n + 1] = k end
    table.sort(n)
    return table.concat(n, ", ")
  end

  function R.Toast()
    local t = R.toast
    if not t then
      t = CreateFrame("Frame", "DevVulxErrorNotice", UIParent, "BackdropTemplate")
      t:SetSize(360, 78)
      t:SetPoint("TOP", UIParent, "TOP", 0, -120)
      t:SetFrameStrata("DIALOG")
      t:SetClampedToScreen(true)
      t:EnableMouse(true)
      t:SetMovable(true)
      t:RegisterForDrag("LeftButton")
      t:SetScript("OnDragStart", t.StartMoving)
      t:SetScript("OnDragStop", t.StopMovingOrSizing)
      Backdrop(t, 0.85, 0.3, 0.25)
      local icon = t:CreateTexture(nil, "ARTWORK")
      icon:SetSize(28, 28)
      icon:SetPoint("TOPLEFT", 12, -12)
      icon:SetTexture("Interface\\Icons\\INV_Misc_Note_02")
      t.text = t:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      t.text:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, 0)
      t.text:SetPoint("RIGHT", -12, 0)
      t.text:SetJustifyH("LEFT")
      local show = Button(t, "Show errors", 110, function() t:Hide(); R.Open() end)
      show:SetPoint("BOTTOMRIGHT", -96, 10)
      local ok = Button(t, "OK", 76, function() t:Hide() end)
      ok:SetPoint("BOTTOMRIGHT", -12, 10)
      R.toast = t
    end
    local who = Names()
    if R.newCount <= 1 then
      t.text:SetText("|cffffd100" .. who .. "|r ran into an error.\nIt's saved, so it can be fixed.")
    else
      t.text:SetText("|cffffd100" .. R.newCount .. " new errors|r (" .. who .. ").\nAll saved, so they can be fixed.")
    end
    t:Show()
  end

  local function Report()
    local lines = {}
    local all = R.All()
    if #all == 0 then return "No errors saved. Everything's running clean." end
    local game = GetBuildInfo and select(1, GetBuildInfo()) or "?"
    lines[#lines + 1] = "Errors saved by Dave's add-ons (game version " .. game .. ", " .. date("%Y-%m-%d %H:%M") .. ")"
    lines[#lines + 1] = ""
    for _, e in ipairs(all) do
      local head = R.Nice(e.addon) .. (e.version and (" " .. e.version) or "")
        .. (e.notMine and "  (not yours)" or "")
        .. "  ·  " .. (e.kind == "caught" and "caught by the add-on" or e.kind == "blocked" and "blocked by the game" or "error")
        .. "  ·  " .. (e.count or 1) .. (e.count == 1 and " time" or " times")
        .. "  ·  first " .. tostring(e.first) .. ", last " .. tostring(e.last)
      lines[#lines + 1] = head
      lines[#lines + 1] = e.msg
      if e.stack and e.stack ~= "" then lines[#lines + 1] = e.stack end
      lines[#lines + 1] = ""
    end
    return (table.concat(lines, "\n"):gsub("|", "||"))
  end

  function R.Fill()
    local w = R.window
    if not w then return end
    local all = R.All()
    local mine, other = 0, 0
    for _, e in ipairs(all) do if e.notMine then other = other + 1 else mine = mine + 1 end end
    w.summary:SetText(mine == 0 and other == 0 and "|cff7fdc7fNo errors saved.|r"
      or ("|cffffd100" .. mine .. "|r from your add-ons" .. (other > 0 and ("  ·  " .. other .. " from other add-ons") or "")))
    w.box:SetText(Report())
    w.box:SetCursorPosition(0)
  end

  function R.Open()
    local w = R.window
    if not w then
      w = CreateFrame("Frame", "DevVulxErrorWindow", UIParent, "BackdropTemplate")
      w:SetSize(640, 440)
      w:SetPoint("CENTER")
      w:SetFrameStrata("DIALOG")
      w:SetClampedToScreen(true)
      w:EnableMouse(true)
      w:SetMovable(true)
      w:RegisterForDrag("LeftButton")
      w:SetScript("OnDragStart", w.StartMoving)
      w:SetScript("OnDragStop", w.StopMovingOrSizing)
      Backdrop(w)
      tinsert(UISpecialFrames, "DevVulxErrorWindow")   -- Escape closes it

      local title = w:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
      title:SetPoint("TOPLEFT", 16, -14)
      title:SetText("Errors from your add-ons")
      local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
      close:SetPoint("TOPRIGHT", -4, -4)

      w.summary = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      w.summary:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
      local help = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
      help:SetPoint("TOPLEFT", w.summary, "BOTTOMLEFT", 0, -4)
      help:SetPoint("RIGHT", -16, 0)
      help:SetJustifyH("LEFT")
      help:SetText("These are also saved in each add-on's file in WTF\\Account\\(your account)\\SavedVariables. "
        .. "To send them: press Copy all, then Ctrl+C, and paste it to Claude.")

      local scroll = CreateFrame("ScrollFrame", "DevVulxErrorScroll", w, "UIPanelScrollFrameTemplate")
      scroll:SetPoint("TOPLEFT", help, "BOTTOMLEFT", 0, -10)
      scroll:SetPoint("BOTTOMRIGHT", -34, 48)
      local box = CreateFrame("EditBox", nil, scroll)
      box:SetMultiLine(true)
      box:SetAutoFocus(false)
      box:SetFontObject(ChatFontNormal)
      box:SetWidth(580)
      box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
      box:SetScript("OnTextChanged", function(self, user) if user then R.Fill() end end)   -- read-only
      scroll:SetScrollChild(box)
      w.box = box

      local copy = Button(w, "Copy all", 100, function() box:SetFocus(); box:HighlightText() end)
      copy:SetPoint("BOTTOMLEFT", 14, 14)
      local clear = Button(w, "Clear all", 100, function()
        if w.confirm then w.confirm = nil; R.ClearAll(); R.Fill(); w.clear:SetText("Clear all"); return end
        w.confirm = true
        w.clear:SetText("Sure? Click")
        C_Timer.After(4, function() if w.confirm then w.confirm = nil; w.clear:SetText("Clear all") end end)
      end)
      clear:SetPoint("LEFT", copy, "RIGHT", 8, 0)
      w.clear = clear
      local done = Button(w, "Close", 90, function() w:Hide() end)
      done:SetPoint("BOTTOMRIGHT", -14, 14)
      R.window = w
    end
    R.newCount, R.newFrom = 0, {}
    if R.toast then R.toast:Hide() end
    w:Show()
    R.Fill()
  end

  ---------------------------------------------------------------------------
  -- Listening (set up once, by whichever copy loads first)
  ---------------------------------------------------------------------------
  if not R.hooked and seterrorhandler and geterrorhandler then
    R.hooked = true
    local old = geterrorhandler()
    seterrorhandler(function(msg, ...)
      local stack = debugstack and debugstack(3, 12, 0) or ""
      pcall(function() _G.DevVulxErrors.Record("error", msg, stack) end)
      if old then return old(msg, ...) end
    end)
  end

  if not R.events then
    R.events = CreateFrame("Frame")
    R.events:RegisterEvent("ADDON_LOADED")
    pcall(R.events.RegisterEvent, R.events, "ADDON_ACTION_BLOCKED")
    pcall(R.events.RegisterEvent, R.events, "ADDON_ACTION_FORBIDDEN")
    R.events:SetScript("OnEvent", function(_, event, a, b)
      local X = _G.DevVulxErrors
      if event == "ADDON_LOADED" then
        if X.svNames[a] and not X.loaded[a] then
          X.loaded[a] = true
          X.order[#X.order + 1] = a
          pcall(X.Flush, a)
        end
      elseif a and X.mine[a] then
        X.Record("blocked", "The game blocked " .. tostring(b or "an action") .. " (" .. event .. ")", "", a)
      end
    end)
  end
end

-- For the add-ons' own catchers: DevVulxErrors.Caught("Stashwise", err)
function R.Caught(addon, err)
  local X = _G.DevVulxErrors
  if X and X.Record then return X.Record("caught", err, debugstack and debugstack(3, 8, 0) or "", addon) end
end
