-- Add-on checkup. Shared by Last Watch, Tendwell and Stashwise: the same file ships in all three.
-- Whichever add-on loads first sets it up; a newer copy of this file replaces an older one.
--
-- Every window of the three add-ons has a small "Test all" button. It opens the checkup window and
-- starts right away: it goes through every feature of every installed add-on, one at a time:
--   * plain checks run a quarter of a second apart
--   * anything that talks to the server (the guild roster, add-on messages) waits its turn: at least
--     4 seconds after the last one, and only once every add-on's send queue is empty, so the game
--     never throttles you or drops you
--   * it pauses while you're in combat and carries on afterwards
-- Errors are caught three ways: a step breaking, errors an add-on records while the step runs (or
-- just after), and the game blocking an action. The whole report is saved into each add-on's own
-- saved file, so any one of those files carries everything. "Save for Claude" reloads to write them.

local V = 2   -- 2: the Debug button became "Test all" and starts the run straight away
local C = _G.DevVulxCheckup
if C and (C.v or 0) >= V then return end
C = C or {}
C.v = V
C.suites = C.suites or {}
C.buttons = C.buttons or {}
C.unseen = C.unseen or 0
_G.DevVulxCheckup = C

local STEP_GAP = 0.25      -- seconds between plain checks
local SERVER_GAP = 4       -- seconds between checks that talk to the server
local MAX_QUEUE_WAIT = 90  -- never wait longer than this for send queues to empty
local HISTORY = 10         -- past runs kept in each saved file

local GOLD = { 0.83, 0.69, 0.22 }
local NAVY = { 0.04, 0.07, 0.14, 0.97 }
local COLOR = { OK = "7fff7f", FAIL = "ffb040", ERROR = "ff5050", BLOCKED = "ff5050", SKIP = "8c8c8c" }

---------------------------------------------------------------------------
-- Add-ons sign up here.
-- suite = { id, title, order, version, addon (folder name), steps() -> list, store() -> table in its saved data,
--           errorMark() -> number, errorsSince(mark) -> { "text", ... }, busy() -> bool, why,
--           report() -> its own detailed report text (optional), onUncaught(msg) (optional),
--           frames = { { "GlobalFrameName", x, y }, ... } windows that get a Test all button }
-- A step = { name, fn, server = true (talks to the server), wait = seconds to watch for late errors,
--            check = function() return ok, detail end (run after the wait) }.
-- fn returns: nothing or a detail string = OK; false, why = FAIL; "SKIP", why = not tried (and why).
---------------------------------------------------------------------------
function C.Register(suite)
  for i, s in ipairs(C.suites) do
    if s.id == suite.id then C.suites[i] = suite; return end
  end
  C.suites[#C.suites + 1] = suite
  table.sort(C.suites, function(a, b) return (a.order or 9) < (b.order or 9) end)
end

local function Call(fn, ...)
  if not fn then return nil end
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
end

local function Plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

---------------------------------------------------------------------------
-- Catching errors and blocked actions
---------------------------------------------------------------------------
local function SuiteForText(msg)
  for _, s in ipairs(C.suites) do
    if s.addon and msg:find("AddOns[/\\]" .. s.addon .. "[/\\]") then return s end
  end
end
local function SuiteForAddon(name)
  for _, s in ipairs(C.suites) do if s.addon == name then return s end end
end

local function Alert()
  C.unseen = C.unseen + 1
  for b in pairs(C.buttons) do if b.dot then b.dot:Show() end end
end

function C.OnError(msg)
  if type(msg) ~= "string" then return end
  local s = SuiteForText(msg)
  if not s then return end
  if s.onUncaught then pcall(s.onUncaught, msg) end
  Alert()
  -- Add-ons that record their own uncaught errors show them through errorsSince; the rest are added here.
  local run = C.run
  if run and run.current and not run.finished and not (s.onUncaught or s.logsUncaught) then
    run.current.caught = run.current.caught or {}
    table.insert(run.current.caught, "[" .. s.title .. ", not caught] " .. msg)
  end
end

if not C.errHooked and seterrorhandler and geterrorhandler then
  C.errHooked = true
  local old = geterrorhandler()
  seterrorhandler(function(msg, ...)
    if _G.DevVulxCheckup and _G.DevVulxCheckup.OnError then pcall(_G.DevVulxCheckup.OnError, msg) end
    if old then return old(msg, ...) end
  end)
end

function C.OnBlocked(event, addon, fn)
  local s = SuiteForAddon(addon)
  if not s then return end
  Alert()
  local text = "the game blocked " .. tostring(fn or "?") .. " (" .. tostring(event) .. ")"
  if s.onBlocked then pcall(s.onBlocked, text) end
  local run = C.run
  if run and run.current and not run.finished then
    run.current.blocked = run.current.blocked or {}
    table.insert(run.current.blocked, "[" .. s.title .. "] " .. text)
  end
end

if not C.blockFrame then
  C.blockFrame = CreateFrame("Frame")
  pcall(C.blockFrame.RegisterEvent, C.blockFrame, "ADDON_ACTION_BLOCKED")
  pcall(C.blockFrame.RegisterEvent, C.blockFrame, "ADDON_ACTION_FORBIDDEN")
  C.blockFrame:SetScript("OnEvent", function(_, event, addon, fn)
    if _G.DevVulxCheckup and _G.DevVulxCheckup.OnBlocked then pcall(_G.DevVulxCheckup.OnBlocked, event, addon, fn) end
  end)
end

---------------------------------------------------------------------------
-- The run
---------------------------------------------------------------------------
local function Busy()
  for _, s in ipairs(C.suites) do
    local b, why = Call(s.busy)
    if b then return true, s.title .. ": " .. tostring(why or "still sending") end
  end
  return false
end

local function Marks()
  local m = {}
  for _, s in ipairs(C.suites) do m[s.id] = Call(s.errorMark) or 0 end
  return m
end

local function Begin(step)
  step.marks = Marks()
  step.started = GetTime()
  local t0 = debugprofilestop and debugprofilestop()
  local ok, a, b = xpcall(step.fn, function(e) return tostring(e) .. "\n" .. (debugstack and debugstack(2, 8, 0) or "") end)
  if t0 then step.ms = debugprofilestop() - t0 end
  if not ok then step.status, step.detail = "ERROR", a
  elseif a == false then step.status, step.detail = "FAIL", b and tostring(b) or nil
  elseif a == "SKIP" then step.status, step.detail = "SKIP", b and tostring(b) or nil
  else
    step.status = "OK"
    if type(a) == "string" or type(a) == "number" then step.detail = tostring(a) end
  end
end

local function Finish(step)
  if step.check and step.status == "OK" then
    local ok, good, detail = pcall(step.check)
    if not ok then step.status, step.detail = "ERROR", tostring(good)
    elseif good == false then step.status, step.detail = "FAIL", detail and tostring(detail) or step.detail
    elseif type(detail) == "string" then step.detail = detail end
  end
  -- Errors the add-ons recorded while this step ran (or in the few moments after).
  for _, s in ipairs(C.suites) do
    local list = Call(s.errorsSince, step.marks[s.id] or 0)
    for _, text in ipairs(list or {}) do
      step.caught = step.caught or {}
      table.insert(step.caught, "[" .. s.title .. "] " .. text)
    end
  end
  if step.blocked and step.status ~= "ERROR" then step.status = "BLOCKED" end
  if step.caught and (step.status == "OK" or step.status == "SKIP") then step.status = "ERROR" end
  step.marks = nil
end

local function Line(step, colored)
  local tag = step.status or "..."
  local t = string.format("%-7s %s", tag, step.name)
  if step.detail and step.detail ~= "" then
    local d = tostring(step.detail)
    if step.status == "ERROR" or step.status == "FAIL" then d = d:gsub("\n", "\n            ") else d = d:gsub("\n", " ") end
    t = t .. "  -  " .. d
  end
  if step.ms and step.ms >= 50 then t = t .. string.format("  (%d ms)", step.ms) end
  for _, e in ipairs(step.caught or {}) do t = t .. "\n            caught: " .. tostring(e):gsub("\n", "\n            ") end
  for _, e in ipairs(step.blocked or {}) do t = t .. "\n            " .. e end
  if colored then
    return "|cff" .. (COLOR[tag] or "ffffff") .. Plain(t):gsub("\n", "|r\n|cff" .. (COLOR[tag] or "ffffff")) .. "|r"
  end
  return Plain(t)
end

local function Counts(run)
  local c = { OK = 0, FAIL = 0, ERROR = 0, BLOCKED = 0, SKIP = 0, total = 0 }
  for _, st in ipairs(run.steps) do
    if st.status then c[st.status] = (c[st.status] or 0) + 1; c.total = c.total + 1 end
  end
  return c
end

local function Versions()
  local out = {}
  for _, s in ipairs(C.suites) do out[#out + 1] = s.title .. " " .. tostring(Call(s.version) or s.version or "?") end
  return table.concat(out, ", ")
end

local function Elapsed(sec)
  sec = math.floor(sec or 0)
  if sec < 60 then return sec .. "s" end
  return math.floor(sec / 60) .. "m " .. (sec % 60) .. "s"
end

function C.ReportText(run, colored)
  run = run or C.run
  if not run then return "" end
  local out = {}
  local function Add(t) out[#out + 1] = t end
  local c = Counts(run)
  local bad = c.FAIL + c.ERROR + c.BLOCKED
  Add("ADD-ON CHECKUP  ·  " .. run.when .. "  ·  " .. (run.finished and ("took " .. Elapsed(run.took)) or "running"))
  Add("Game: " .. run.game .. "  ·  character " .. run.who)
  Add("Add-ons: " .. run.versions)
  Add(string.format("Result: %d of %d checks done  ·  %d OK  ·  %d problems  ·  %d skipped", c.total, #run.steps, c.OK, bad, c.SKIP))
  if run.stopped then Add("Stopped early: " .. run.stopped) end
  if (run.combatWait or 0) > 0 then Add("Paused " .. Elapsed(run.combatWait) .. " for combat.") end
  if (run.queueWait or 0) > 0 then Add("Waited " .. Elapsed(run.queueWait) .. " for send queues to empty (so the game wouldn't throttle you).") end
  if bad > 0 then
    Add("")
    Add("PROBLEMS")
    for _, st in ipairs(run.steps) do
      if st.status == "FAIL" or st.status == "ERROR" or st.status == "BLOCKED" then Add("  [" .. st.suite .. "] " .. Line(st, colored)) end
    end
  end
  local suite
  for _, st in ipairs(run.steps) do
    if st.suite ~= suite then
      suite = st.suite
      Add("")
      Add(colored and ("|cffd4af37" .. suite:upper() .. "|r") or suite:upper())
    end
    if st.status then Add("  " .. Line(st, colored)) end
  end
  if run.finished and not colored then
    for _, s in ipairs(C.suites) do
      local r = Call(s.report)
      if r and r ~= "" then
        Add("")
        Add("==================== " .. s.title:upper() .. " DETAILED REPORT ====================")
        Add(Plain(r))
      end
    end
  end
  return table.concat(out, "\n")
end

local function SaveRun(run)
  local text = C.ReportText(run, false)
  local c = Counts(run)
  local entry = { when = run.when, took = run.took, total = c.total, ok = c.OK, fail = c.FAIL, error = c.ERROR,
                  blocked = c.BLOCKED, skip = c.SKIP, versions = run.versions, stopped = run.stopped }
  for _, s in ipairs(C.suites) do
    local st = Call(s.store)
    if type(st) == "table" then
      st.text, st.when = text, run.when
      st.history = st.history or {}
      table.insert(st.history, 1, entry)
      while #st.history > HISTORY do table.remove(st.history) end
    end
    if s.onDone then pcall(s.onDone, entry) end
  end
  run.text = text
end

local driver = C.driver or CreateFrame("Frame")
C.driver = driver
driver:Hide()

local function Done(why)
  local run = C.run
  if not run or run.finished then return end
  run.finished = true
  run.current = nil
  run.stopped = why
  run.took = GetTime() - run.t0
  driver:Hide()
  SaveRun(run)
  local c = Counts(run)
  local bad = c.FAIL + c.ERROR + c.BLOCKED
  DEFAULT_CHAT_FRAME:AddMessage("|cffd4af37Add-on checkup:|r " .. (why and ("stopped (" .. why .. "). ") or "done. ") ..
    c.OK .. " OK, " .. (bad > 0 and ("|cffff6060" .. bad .. " problems|r") or "no problems") ..
    ". Click |cffd4af37Save for Claude|r in the checkup window to write the report to your saved files.")
  if C.frame then C.frame:Show(); C.Refresh() end
  if PlaySound and SOUNDKIT and SOUNDKIT.READY_CHECK then pcall(PlaySound, SOUNDKIT.READY_CHECK) end
end

local function Tick()
  local run = C.run
  if not run or run.finished then driver:Hide(); return end
  local now = GetTime()

  if run.phase == "settle" then
    if now < run.settleUntil then return end
    local st = run.current
    Finish(st)
    if st.server then run.lastServer = GetTime() end
    run.current, run.phase, run.lastEnd = nil, "next", GetTime()
    if C.frame and C.frame:IsShown() then C.AppendLine(st) end
    return
  end

  -- Next step.
  if InCombatLockdown and InCombatLockdown() then
    run.combatWait = (run.combatWait or 0) + (now - (run.lastTick or now))
    run.status = "Paused: you're in combat. It carries on by itself afterwards."
    run.lastTick = now; C.Status(); return
  end
  run.lastTick = now
  local nextStep = run.steps[run.i + 1]
  if not nextStep then Done(); return end
  if now - (run.lastEnd or 0) < STEP_GAP then return end
  if nextStep.server then
    if now - (run.lastServer or 0) < SERVER_GAP then
      run.status = "Spacing out server messages..."; C.Status(); return
    end
    local busy, why = Busy()
    if busy then
      run.queueStart = run.queueStart or now
      if now - run.queueStart < MAX_QUEUE_WAIT then
        run.status = "Waiting for the send queue to empty (" .. why .. ")..."; C.Status(); return
      end
    end
    if run.queueStart then run.queueWait = (run.queueWait or 0) + (now - run.queueStart); run.queueStart = nil end
  end
  run.i = run.i + 1
  run.current = nextStep
  run.status = "[" .. nextStep.suite .. "] " .. nextStep.name
  C.Status()
  Begin(nextStep)
  run.phase = "settle"
  run.settleUntil = GetTime() + (nextStep.wait or 0.15)
end
driver:SetScript("OnUpdate", function()
  local ok, err = pcall(Tick)
  if not ok then
    local run = C.run
    if run and run.current then run.current.status, run.current.detail = "ERROR", "checkup itself broke here: " .. tostring(err) end
    pcall(Done, "the checkup itself hit an error")
  end
end)

function C.Running() return C.run and not C.run.finished end

function C.Start()
  if C.Running() then return end
  local steps = {}
  for _, s in ipairs(C.suites) do
    local ok, list = pcall(s.steps)
    if not ok then
      steps[#steps + 1] = { suite = s.title, name = "List this add-on's checks", fn = function() error(list, 0) end }
    else
      for _, st in ipairs(list or {}) do
        st.suite = s.title
        steps[#steps + 1] = st
      end
    end
  end
  local v, build, _, iface = "?", "?", nil, "?"
  if GetBuildInfo then v, build, _, iface = GetBuildInfo() end
  local guild, rank
  if GetGuildInfo then guild, rank = GetGuildInfo("player") end
  C.run = { steps = steps, i = 0, phase = "next", t0 = GetTime(), when = date("%Y-%m-%d %H:%M:%S"),
            game = tostring(v) .. " build " .. tostring(build) .. " interface " .. tostring(iface),
            who = tostring(UnitName("player")) .. " (level " .. tostring(UnitLevel("player")) .. ")" ..
                  (guild and (" in <" .. guild .. ">, " .. tostring(rank)) or ", no guild"),
            versions = Versions(), status = "Starting..." }
  C.unseen = 0
  for b in pairs(C.buttons) do if b.dot then b.dot:Hide() end end
  driver:Show()
  if C.frame then C.frame.box:SetText(""); C.frame.lines = {}; C.Refresh() end
end

function C.Stop() if C.Running() then Done("you clicked Stop") end end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local BT = BackdropTemplateMixin and "BackdropTemplate" or nil

local function Skin(f, bg, edge, size)
  if not f.SetBackdrop then return end
  f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                  edgeSize = size or 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  f:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
  f:SetBackdropBorderColor(edge[1], edge[2], edge[3], 1)
end

local function Button(parent, label, width, onClick, tip)
  local b = CreateFrame("Button", nil, parent, BT)
  b:SetSize(width, 26)
  Skin(b, { 0.08, 0.12, 0.22, 1 }, GOLD, 12)
  b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  b.label:SetPoint("CENTER")
  b.label:SetText(label)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.15)
  hl:SetPoint("TOPLEFT", 3, -3); hl:SetPoint("BOTTOMRIGHT", -3, 3)
  b:SetScript("OnClick", function(self)
    if PlaySound and SOUNDKIT then pcall(PlaySound, SOUNDKIT.IG_MAINMENU_OPTION) end
    local ok, err = pcall(onClick, self)
    if not ok then DEFAULT_CHAT_FRAME:AddMessage("|cffd4af37Add-on checkup:|r that button hit a problem: " .. tostring(err)) end
  end)
  b.tip = tip
  b:SetScript("OnEnter", function(self)
    if self.tip then GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText(self.tip, 1, 1, 1, 1, true); GameTooltip:Show() end
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  function b:SetEnabledLook(on)
    if on then self:Enable(); self.label:SetTextColor(GOLD[1] + 0.15, GOLD[2] + 0.15, GOLD[3] + 0.1)
    else self:Disable(); self.label:SetTextColor(0.45, 0.45, 0.45) end
  end
  return b
end

local function MakeWindow()
  local f = CreateFrame("Frame", "DevVulxCheckupFrame", UIParent, BT)
  f:SetSize(760, 580)
  f:SetPoint("CENTER")
  f:SetFrameStrata("DIALOG")
  f:SetToplevel(true)
  Skin(f, NAVY, GOLD, 16)
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:SetClampedToScreen(true)
  tinsert(UISpecialFrames, "DevVulxCheckupFrame")

  local icon = f:CreateTexture(nil, "ARTWORK")
  icon:SetTexture("Interface\\Icons\\INV_Misc_Spyglass_03")
  icon:SetSize(38, 38); icon:SetPoint("TOPLEFT", 18, -14)
  icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
  title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 12, -1)
  title:SetTextColor(GOLD[1] + 0.1, GOLD[2] + 0.1, GOLD[3])
  title:SetText("Add-on checkup")
  f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 1, -4)
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -6, -6)

  local how = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  how:SetPoint("TOPLEFT", 22, -68); how:SetPoint("RIGHT", -22, 0)
  how:SetJustifyH("LEFT"); how:SetSpacing(3)
  how:SetText("|cffd4af37Test all|r tries every feature, one at a time, spaced out so the game never throttles you. " ..
    "It takes a couple of minutes and pauses in combat. Your chat, guild and mail are left alone.\n" ..
    "When it's done, click |cffd4af37Save for Claude|r. The game reloads and writes the report into " ..
    "|cffffffffWTF\\Account\\<account>\\SavedVariables|r. Send any one of |cffffffffLastWatch.lua|r, " ..
    "|cffffffffTendwell.lua|r or |cffffffffStashwise.lua|r: each holds the whole report.")

  -- Progress
  local bar = CreateFrame("StatusBar", nil, f, BT)
  bar:SetPoint("TOPLEFT", 22, -138); bar:SetPoint("RIGHT", -22, 0); bar:SetHeight(16)
  bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  bar:SetStatusBarColor(GOLD[1], GOLD[2], GOLD[3])
  bar:SetMinMaxValues(0, 1); bar:SetValue(0)
  local bbg = bar:CreateTexture(nil, "BACKGROUND")
  bbg:SetAllPoints(); bbg:SetColorTexture(0, 0, 0, 0.5)
  f.bar = bar
  f.barText = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.barText:SetPoint("CENTER")
  f.status = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  f.status:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6); f.status:SetPoint("RIGHT", -22, 0)
  f.status:SetJustifyH("LEFT")

  -- Results
  local panel = CreateFrame("Frame", nil, f, BT)
  panel:SetPoint("TOPLEFT", 18, -180); panel:SetPoint("BOTTOMRIGHT", -18, 58)
  Skin(panel, { 0, 0, 0, 0.55 }, GOLD, 12)
  local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 10, -10); scroll:SetPoint("BOTTOMRIGHT", -30, 10)
  local box = CreateFrame("EditBox", nil, scroll)
  box:SetMultiLine(true); box:SetAutoFocus(false); box:SetMaxLetters(0)
  box:SetFontObject(ChatFontSmall or ChatFontNormal)
  box:SetWidth(680)
  box:SetScript("OnEscapePressed", function() f:Hide() end)
  box:SetScript("OnTextChanged", function(self, user) if user then self:SetText(f.shown or "") end end)
  scroll:SetScrollChild(box)
  f.box, f.scroll, f.lines = box, scroll, {}

  f.run = Button(f, "Test all", 150, function()
    if C.Running() then C.Stop() else C.Start() end
  end, "Goes through every feature of every installed add-on, one at a time. Click again to stop.")
  f.run:SetPoint("BOTTOMLEFT", 18, 18)
  f.save = Button(f, "Save for Claude", 150, function()
    if C.Running() then return end
    if ReloadUI then ReloadUI() end
  end, "Reloads the game so it writes the report into your saved files. Then attach one of them to the chat.")
  f.save:SetPoint("LEFT", f.run, "RIGHT", 8, 0)
  f.copy = Button(f, "Select all", 110, function()
    f.shown = C.run and C.run.finished and (C.run.text or C.ReportText(C.run, false)) or f.box:GetText()
    f.box:SetText(f.shown); f.box:SetFocus(); f.box:HighlightText()
  end, "Selects the whole report (plain text). Then press Ctrl+C to copy it.")
  f.copy:SetPoint("BOTTOMRIGHT", -18, 18)
  f.last = Button(f, "Last saved report", 150, function()
    for _, s in ipairs(C.suites) do
      local st = Call(s.store)
      if type(st) == "table" and st.text then f.shown = st.text; f.box:SetText(st.text); f.scroll:SetVerticalScroll(0); return end
    end
    f.shown = "No checkup has been saved yet."; f.box:SetText(f.shown)
  end, "Shows the report from the last checkup that was saved (before your last reload).")
  f.last:SetPoint("RIGHT", f.copy, "LEFT", -8, 0)

  f:SetScript("OnShow", function()
    C.unseen = 0
    for b in pairs(C.buttons) do if b.dot then b.dot:Hide() end end
  end)
  return f
end

function C.Status()
  local f = C.frame
  if not (f and f:IsShown()) then return end
  local run = C.run
  if not run then
    f.bar:SetValue(0); f.barText:SetText("")
    f.status:SetText("Ready. Installed: " .. Versions())
    return
  end
  local total = math.max(1, #run.steps)
  f.bar:SetValue(run.i / total)
  f.barText:SetText(run.i .. " / " .. #run.steps)
  if run.finished then
    local c = Counts(run)
    local bad = c.FAIL + c.ERROR + c.BLOCKED
    f.status:SetText((run.stopped and ("Stopped (" .. run.stopped .. "). ") or "Done in " .. Elapsed(run.took) .. ". ") ..
      "|cff7fff7f" .. c.OK .. " OK|r  ·  " .. (bad > 0 and ("|cffff5050" .. bad .. " problems|r") or "no problems") ..
      "  ·  " .. c.SKIP .. " skipped.  Click Save for Claude.")
  else
    f.status:SetText(run.status or "")
  end
end

function C.AppendLine(st)
  local f = C.frame
  if not f then return end
  f.lines[#f.lines + 1] = "[" .. st.suite .. "] " .. Line(st, true)
  f.shown = table.concat(f.lines, "\n")
  f.box:SetText(f.shown)
  local range = f.scroll:GetVerticalScrollRange()
  f.scroll:SetVerticalScroll(range or 0)
end

function C.Refresh()
  local f = C.frame
  if not f then return end
  f.sub:SetText("Installed: " .. Versions())
  local running = C.Running()
  f.run.label:SetText(running and "Stop" or "Test all")
  f.save:SetEnabledLook(not running)
  f.copy:SetEnabledLook(true)
  local run = C.run
  if run and run.finished then
    f.shown = C.ReportText(run, true)
    f.box:SetText(f.shown)
    f.scroll:SetVerticalScroll(0)
  elseif run then
    f.lines = {}
    for _, st in ipairs(run.steps) do if st.status then f.lines[#f.lines + 1] = "[" .. st.suite .. "] " .. Line(st, true) end end
    f.shown = table.concat(f.lines, "\n")
    f.box:SetText(f.shown)
  else
    f.shown = "Click Test all to start."
    f.box:SetText(f.shown)
  end
  C.Status()
end

function C.Show()
  C.frame = C.frame or MakeWindow()
  C.frame:Show()
  C.Refresh()
end

function C.Toggle()
  if C.frame and C.frame:IsShown() then C.frame:Hide() else C.Show() end
end

-- Keep the window's buttons and status in step while a run goes.
if not C.ticker then
  C.ticker = C_Timer.NewTicker(0.5, function()
    local c = _G.DevVulxCheckup
    if c and c.frame and c.frame:IsShown() and c.Refresh and c.Running and c.run then
      c.frame.run.label:SetText(c.Running() and "Stop" or "Test all")
      c.frame.save:SetEnabledLook(not c.Running())
      c.Status()
    end
  end)
end

---------------------------------------------------------------------------
-- "Test all" buttons on every window
---------------------------------------------------------------------------
-- A small gold-edged "Test all" button: opens the checkup and starts the full test straight away
-- (if one is already running, it just shows it). A red dot shows when an add-on hit an error since you last looked.
function C.AddButton(parent, point, x, y)
  if not parent or parent.dvxDebug then return parent and parent.dvxDebug end
  local b = CreateFrame("Button", nil, parent, BT)
  b:SetSize(66, 20)
  Skin(b, { 0.08, 0.12, 0.22, 1 }, GOLD, 10)
  b:SetFrameLevel((parent:GetFrameLevel() or 1) + 10)
  b:SetPoint(point or "TOPRIGHT", parent, point or "TOPRIGHT", x or -34, y or -8)
  local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  fs:SetPoint("CENTER"); fs:SetText("Test all")
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.2)
  hl:SetPoint("TOPLEFT", 2, -2); hl:SetPoint("BOTTOMRIGHT", -2, 2)
  b.dot = b:CreateTexture(nil, "OVERLAY")
  b.dot:SetSize(7, 7); b.dot:SetPoint("TOPRIGHT", -2, -2)
  b.dot:SetColorTexture(0.95, 0.2, 0.2, 1)
  if C.unseen == 0 then b.dot:Hide() end
  b:SetScript("OnClick", function()
    if PlaySound and SOUNDKIT then pcall(PlaySound, SOUNDKIT.IG_MAINMENU_OPTION) end
    local c = _G.DevVulxCheckup
    c.Show()
    if not c.Running() then c.Start() end
  end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Test all", 1, 0.82, 0)
    GameTooltip:AddLine("Tests every feature of Last Watch, Tendwell and Stashwise, one at a time, spaced out so the game " ..
      "never throttles you. Pauses in combat. Your chat, guild and mail are left alone. Then save one report to send to Claude.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  parent.dvxDebug = b
  C.buttons[b] = true
  return b
end

-- Windows that are built later (when first opened) get their button as soon as they exist.
if not C.sweeper then
  C.sweeper = C_Timer.NewTicker(2, function()
    local c = _G.DevVulxCheckup
    if not c then return end
    for _, s in ipairs(c.suites) do
      for _, w in ipairs(s.frames or {}) do
        local f = _G[w[1]]
        if type(f) == "table" and f.GetObjectType and not f.dvxDebug then pcall(c.AddButton, f, w[4] or "TOPRIGHT", w[2], w[3]) end
      end
    end
  end)
end

SLASH_DEVVULXCHECKUP1 = "/checkup"
SlashCmdList.DEVVULXCHECKUP = function() _G.DevVulxCheckup.Show() end
