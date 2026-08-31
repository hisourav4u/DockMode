--  External-monitor automation
--  On external display CONNECT:  invert scrolling (non-natural) + tile 4 windows to the corners.
--  On DISCONNECT:                restore natural scrolling + full-screen all open windows.
--  Manual re-tile hotkey:        Cmd+Alt+Ctrl+T
--  Requires Hammerspoon with Accessibility permission.

require("hs.ipc")  -- enables the `hs` command-line (for debugging)

-- ────────────────────────────────────────────────────────────────────────────
-- CONFIG — edit these. x: 0=left 1=right.  y: 0=top 1=bottom.  Each = quarter screen.
-- ────────────────────────────────────────────────────────────────────────────
local CORNERS = {
  { app = "Slack",          x = 0, y = 0 },  -- top-left
  { app = "Warp",           x = 1, y = 0 },  -- top-right
  { app = "Brave Browser",  x = 0, y = 1 },  -- bottom-left
  { app = "Google Chrome",  x = 1, y = 1 },  -- bottom-right
}
local FLIP_HORIZONTAL = false  -- also reverse horizontal scroll?

-- ────────────────────────────────────────────────────────────────────────────
local function isBuiltin(s)
  local n = s:name() or ""
  return n:find("Built%-in") ~= nil or n == "Color LCD"
end
local function externalScreen()
  for _, s in ipairs(hs.screen.allScreens()) do
    if not isBuiltin(s) then return s end
  end
  return nil
end

-- Scroll inversion via an event tap (live; no logout needed).
local P = hs.eventtap.event.properties
-- Flip one axis. Read all three deltas first, then write fixed-point + pixel BEFORE
-- the line delta (writing the line delta recomputes/clobbers the pixel deltas).
local function flipAxis(e, dProp, ptProp, fxProp)
  local d  = e:getProperty(dProp)
  local pt = e:getProperty(ptProp)
  local fx = e:getProperty(fxProp)
  e:setProperty(fxProp, -fx)
  e:setProperty(ptProp, -pt)
  e:setProperty(dProp,  -d)
end
scrollFlip = hs.eventtap.new({ hs.eventtap.event.types.scrollWheel }, function(e)
  flipAxis(e, P.scrollWheelEventDeltaAxis1, P.scrollWheelEventPointDeltaAxis1, P.scrollWheelEventFixedPtDeltaAxis1)
  if FLIP_HORIZONTAL then
    flipAxis(e, P.scrollWheelEventDeltaAxis2, P.scrollWheelEventPointDeltaAxis2, P.scrollWheelEventFixedPtDeltaAxis2)
  end
  return false
end)
scrollInverted = false  -- global, inspectable via `hs -c`
local function setScroll(invert)
  if invert then scrollFlip:start() else scrollFlip:stop() end
  scrollInverted = invert
end

-- Tile the 4 apps into corners of the external screen. Retries until each app has
-- a window (they get moved between displays for a moment on connect), and reopens
-- a window for a running app that has none (e.g. Chrome with all windows closed).
function tileCorners()  -- global so it's callable from the hotkey and `hs -c`
  if not externalScreen() then hs.alert.show("No external screen to tile on"); return end
  for _, c in ipairs(CORNERS) do
    if not hs.application.find(c.app) then hs.application.open(c.app) end
  end
  local tries = 0
  local function attempt()
    tries = tries + 1
    local s = externalScreen(); if not s then return end
    local f = s:frame(); local w, h = f.w / 2, f.h / 2
    local pending = false
    for _, c in ipairs(CORNERS) do
      local app = hs.application.find(c.app)
      local win = app and (app:mainWindow() or app:allWindows()[1])
      if win then
        if win:isFullScreen() then
          win:setFullScreen(false)   -- leave native full-screen; place on a later attempt
          pending = true
        else
          win:setFrame({ x = f.x + c.x * w, y = f.y + c.y * h, w = w, h = h })
        end
      else
        if app and #app:allWindows() == 0 then hs.application.open(c.app) end  -- reopen a window
        pending = true
      end
    end
    if pending and tries < 12 then hs.timer.doAfter(0.6, attempt) end
  end
  attempt()
end

-- Put every visible standard window back into native full-screen (green-button; each app on
-- its own Space) when we drop back to the built-in display — the state they were in before
-- docking pulled them out to tile.
--
-- Native full-screen is unavoidably sequential: setFullScreen(true) moves the window to a new
-- Space and switches focus there, which orphans every other window (macOS can only drive the
-- active Space). So we full-screen one window, jump back to the desktop Space, then do the
-- next — one at a time, with pauses for the Space-switch animation.
local function desktopSpace()
  local uuid = hs.screen.primaryScreen():getUUID()
  for _, sid in ipairs(hs.spaces.spacesForScreen(uuid) or {}) do
    if hs.spaces.spaceType(sid) == "user" then return sid end
  end
end
function fullscreenAll()  -- global so it's callable from `hs -c`
  if not hs.spaces then hs.alert.show("hs.spaces unavailable"); return end
  local desktop = desktopSpace()
  if not desktop then return end
  hs.spaces.gotoSpace(desktop)
  hs.timer.doAfter(0.6, function()
    local wins = {}
    for _, w in ipairs(hs.window.allWindows()) do
      if w:isStandard() and w:isVisible() and not w:isMinimized() and not w:isFullScreen() then
        wins[#wins + 1] = w
      end
    end
    local i = 0
    local function step()
      i = i + 1
      local w = wins[i]
      if not w then hs.spaces.gotoSpace(desktop); return end  -- done: land back on the desktop
      if w:isFullScreen() then step(); return end
      w:focus()
      w:setFullScreen(true)
      hs.timer.doAfter(1.3, function()          -- wait out the full-screen animation
        hs.spaces.gotoSpace(desktop)            -- return so the next window is reachable
        hs.timer.doAfter(0.7, step)
      end)
    end
    step()
  end)
end

-- React to display changes.
local externalOn = nil
function onDisplayChange()  -- global for debugging
  local ext = externalScreen() ~= nil
  if ext == externalOn then return end
  externalOn = ext
  if ext then
    setScroll(true)
    hs.timer.doAfter(1.5, tileCorners)  -- let the display + windows settle
    hs.alert.show("🖥  External display: scrolling inverted + tiling")
  else
    setScroll(false)
    hs.timer.doAfter(1.0, fullscreenAll)  -- let windows migrate back, then full-screen them
    hs.alert.show("💻  Back to built-in: scrolling normal + windows full-screen")
  end
end

local screenWatcher = hs.screen.watcher.new(onDisplayChange)
screenWatcher:start()
onDisplayChange()

hs.hotkey.bind({ "cmd", "alt", "ctrl" }, "T", tileCorners)

-- auto-reload when this file is saved
hs.pathwatcher.new(os.getenv("HOME") .. "/.hammerspoon/", function(paths)
  for _, p in ipairs(paths) do if p:sub(-4) == ".lua" then hs.reload(); return end end
end):start()

hs.alert.show("Automation loaded — Accessibility: " .. tostring(hs.accessibilityState()))
