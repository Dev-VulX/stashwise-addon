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
--   * version 2: each add-on's recent activity (its debug log) is saved with the errors, so the lead-up
--     to a problem is there too; errors you haven't looked at yet get a notice again at your next login;
--     and the list is always reachable without typing anything: Escape > Options > AddOns > Add-on errors
--
-- One limit no add-on can get around: the game writes saved files only when you log out, exit or /reload.
-- If the game itself crashes and closes, that session's errors and logs are lost for every add-on.
--
-- Whichever copy loads first sets things up; the others just add their add-on to the list.

local ADDON = ...
local VERSION = 2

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
local MAX_TRAIL = 150   -- lines of recent activity kept per add-on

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
        old.seen = nil   -- it happened again, so it's news again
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

  -- Recent activity (each add-on's debug log lines), saved with the errors so the lead-up to a problem is kept.
  R.pendTrail = R.pendTrail or {}
  function R.Note(addon, text)
    if not addon or not R.mine[addon] then return end
    local line = tostring(text or ""):gsub("|", "/"):sub(1, 300)
    if not line:find("^%d%d%-%d%d ") and not line:find("^%d%d:%d%d") then line = Stamp() .. "  " .. line end
    local t = Store(addon)
    if not t then
      local q = R.pendTrail[addon] or {}; R.pendTrail[addon] = q
      q[#q + 1] = line; if #q > MAX_TRAIL then table.remove(q, 1) end
      return
    end
    t.trail = t.trail or {}
    local tr = t.trail
    tr[#tr + 1] = line
    while #tr > MAX_TRAIL do table.remove(tr, 1) end
  end

  -- How many of your add-ons' errors haven't been looked at yet, and from which add-ons.
  function R.Unseen()
    local n, from = 0, {}
    for _, e in ipairs(R.All()) do
      if not e.notMine and not e.seen then n = n + 1; from[R.Nice(e.addon)] = true end
    end
    return n, from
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
      if t then t.list = {}; t.trail = {} end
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
    local q = R.pendTrail and R.pendTrail[addon]
    if q then R.pendTrail[addon] = nil; for _, line in ipairs(q) do R.Note(addon, line) end end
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
      local ok = Button(t, "OK", 76, function() t:Hide(); for _, e in ipairs(R.All()) do if not e.notMine then e.seen = true end end end)
      ok:SetPoint("BOTTOMRIGHT", -12, 10)
      R.toast = t
    end
    local who = Names()
    if R.fromLastTime then
      R.fromLastTime = nil
      t.text:SetText("|cffffd100" .. R.newCount .. (R.newCount == 1 and " error" or " errors") .. "|r from last time (" .. who .. ")\nwere saved and haven't been looked at yet.")
    elseif R.newCount <= 1 then
      t.text:SetText("|cffffd100" .. who .. "|r ran into an error.\nIt's saved, so it can be fixed.")
    else
      t.text:SetText("|cffffd100" .. R.newCount .. " new errors|r (" .. who .. ").\nAll saved, so they can be fixed.")
    end
    t:Show()
  end

  local function Report()
    local lines = {}
    local all = R.All()
    local game = GetBuildInfo and select(1, GetBuildInfo()) or "?"
    lines[#lines + 1] = "Errors saved by Dave's add-ons (game version " .. game .. ", " .. date("%Y-%m-%d %H:%M") .. ")"
    lines[#lines + 1] = ""
    if #all == 0 then lines[#lines + 1] = "No errors saved. Everything's running clean."; lines[#lines + 1] = "" end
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
    -- What each add-on was doing just before (its last 30 log lines).
    for _, owner in ipairs(R.order) do
      local t = Store(owner)
      local tr = t and t.trail
      if tr and #tr > 0 then
        lines[#lines + 1] = "Recent activity: " .. R.Nice(owner) .. " " .. (AddonVersion(owner) or "")
        for i = math.max(1, #tr - 29), #tr do lines[#lines + 1] = "  " .. tr[i] end
        lines[#lines + 1] = ""
      end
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
    for _, e in ipairs(R.All()) do e.seen = true end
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

-- Version 2: at login, a notice about errors not looked at yet; an Options > AddOns page with a button;
-- and a line in each add-on's activity when you log in and out. Set up once, by whichever copy gets here first.
if not R.loginHooked and CreateFrame then
  R.loginHooked = true
  local f = CreateFrame("Frame")
  f:RegisterEvent("PLAYER_LOGIN")
  f:RegisterEvent("PLAYER_LOGOUT")
  f:SetScript("OnEvent", function(_, event)
    local X = _G.DevVulxErrors
    if event == "PLAYER_LOGOUT" then
      for _, a in ipairs(X.order) do pcall(X.Note, a, "--- logged out (saved)") end
      return
    end
    local game = GetBuildInfo and select(1, GetBuildInfo()) or "?"
    for _, a in ipairs(X.order) do pcall(X.Note, a, "--- logged in, game " .. game) end
    -- The options page: Escape > Options > AddOns > Add-on errors.
    pcall(function()
      if X.panel or not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
      local p = CreateFrame("Frame")
      local title = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
      title:SetPoint("TOPLEFT", 16, -16); title:SetText("Add-on errors")
      local txt = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      txt:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10); txt:SetWidth(560); txt:SetJustifyH("LEFT")
      txt:SetText("Last Watch, Tendwell, Stashwise, Handiwork, See You Soon and Chat Scribe save every error they hit, "
        .. "with what each add-on was doing just before. It's kept when you log out, exit the game or reload.\n\n"
        .. "Click the button to see them. Copy all puts it all in one box to paste to Claude.")
      local b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
      b:SetSize(160, 26); b:SetPoint("TOPLEFT", txt, "BOTTOMLEFT", 0, -16); b:SetText("Show errors")
      b:SetScript("OnClick", function() if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end; _G.DevVulxErrors.Open() end)
      p.count = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      p.count:SetPoint("LEFT", b, "RIGHT", 12, 0)
      p:SetScript("OnShow", function()
        local n = #_G.DevVulxErrors.All()
        p.count:SetText(n == 0 and "|cff7fdc7fNo errors saved.|r" or (n .. (n == 1 and " error saved." or " errors saved.")))
      end)
      local cat = Settings.RegisterCanvasLayoutCategory(p, "Add-on errors")
      Settings.RegisterAddOnCategory(cat)
      X.panel = p
    end)
    -- Errors from an earlier session nobody has looked at yet: say so once, a little after login.
    if C_Timer then C_Timer.After(10, function()
      local Y = _G.DevVulxErrors
      if not (Y.Unseen and Y.Toast) or (Y.toast and Y.toast:IsShown()) then return end
      local n, from = Y.Unseen()
      if n > 0 then Y.newCount, Y.newFrom, Y.fromLastTime = n, from, true; pcall(Y.Toast) end
    end) end
  end)
end

-- For the add-ons' own catchers: DevVulxErrors.Caught("Stashwise", err)
function R.Caught(addon, err)
  local X = _G.DevVulxErrors
  if X and X.Record then return X.Record("caught", err, debugstack and debugstack(3, 8, 0) or "", addon) end
end
