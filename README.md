# DockMode

Dock your MacBook to an external monitor and the desk sets itself up: natural scrolling
turns off, and four apps snap to the four corners. Unplug and it all reverts.

A single [Hammerspoon](https://www.hammerspoon.org/) config, event-driven, no polling.

## What it does

On external-display **connect**:
- **Disables natural scrolling** live (so a mouse feels right), reversed instantly on unplug.
- **Tiles four apps into the corners** of the external screen, launching any that are not open.

On **disconnect**: scrolling goes back to normal, and every visible window is sent back to
native full-screen (each app on its own Space) — the state they were in before docking.

Manual re-tile anytime: **Cmd+Alt+Ctrl+T**.

## Install

```bash
brew install --cask hammerspoon
```

Drop `init.lua` into `~/.hammerspoon/` (or, if you already have a Hammerspoon config,
paste the pieces you want or `require` this file). Launch Hammerspoon, grant it
**Accessibility** (System Settings, Privacy and Security, Accessibility), and enable
"Launch at login". That is it.

## Configure

Edit the top of `init.lua`:

```lua
local CORNERS = {
  { app = "Slack",          x = 0, y = 0 },  -- top-left
  { app = "Warp",           x = 1, y = 0 },  -- top-right
  { app = "Brave Browser",  x = 0, y = 1 },  -- bottom-left
  { app = "Google Chrome",  x = 1, y = 1 },  -- bottom-right
}
local FLIP_HORIZONTAL = false  -- also reverse horizontal scroll?
```

`x`: 0 left, 1 right. `y`: 0 top, 1 bottom. Each window becomes a quarter of the screen.
The config auto-reloads when you save it.

## How it works (the interesting parts)

Three things made this stubborn, and the fixes are the reason it is worth reading:

1. **Native full-screen windows cannot be tiled.** A window in macOS full-screen lives on
   its own Space, and `window:setFrame` silently no-ops while the window reports the whole
   display. The tiler takes each window out of full-screen first (`setFullScreen(false)`),
   then places it on a later retry. It also retries for a few seconds (windows are briefly
   un-queryable while macOS shuffles them onto the newly-connected display) and reopens a
   window for a running app that has none (for example Chrome with all windows closed).

2. **Scroll inversion depends on the write order of the deltas.** Disabling natural
   scrolling live is done with an `hs.eventtap` on the scroll wheel that negates the scroll
   deltas. The catch: a scroll event carries three vertical deltas (line, pixel, and
   fixed-point), and **writing the line delta first recomputes and clobbers the pixel
   deltas**. Trackpad smooth-scrolling is driven by the pixel deltas, so naive code flips
   the line delta (mouse wheels invert) while the trackpad stays natural. The fix is to
   read all three first, then write fixed-point and pixel **before** the line delta.

3. **Restoring full-screen on undock has to be sequential.** `setFullScreen(true)` moves a
   window onto a brand-new Space and switches focus there, which orphans every other window
   (macOS only lets you drive the *active* Space). Full-screening the whole set in a loop
   therefore only ever catches the first one. The fix is to do it one at a time: go to the
   desktop Space, full-screen a window, jump back to the desktop, full-screen the next, with
   pauses for the Space-switch animations.

Display detection is name-based (anything that is not the built-in panel counts as
external), so it works in clamshell mode too.

## Notes

- Natural scrolling is a single global setting, so disabling it affects the trackpad as
  well as a mouse while you are docked.
- Setup takes a couple of seconds on connect (waiting out the display settle plus the
  full-screen-exit animations plus retries). That is intended.
- Those apps leave their dedicated full-screen Spaces to be tiled. Unavoidable if you want
  them in the corners.
- On disconnect, the full-screen restore sweeps the **primary desktop** Space one window at
  a time (a Space-switch per window), so it takes a couple of seconds for several apps.
  Windows on a secondary desktop Space or another display are left as they are.

## Licence

MIT, see [LICENSE](LICENSE).
