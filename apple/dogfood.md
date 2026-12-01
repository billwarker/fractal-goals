# iPhone Dogfood Log (W5)

Real-device testing log for Fractal Goals on iPhone (primary target: **iPhone 12**, 390×844pt, 3×,
safe area 47pt top / 34pt bottom). Install a Debug build with `apple/scripts/device-install.sh`.

Review this log at the start of each W4 screen pass. Every confirmed bug should become a surface recipe,
UI journey, or parity backlog item so it cannot regress.

## Real-device checklist

Check these on hardware (simulators hide or soften them):
- [ ] **Safe areas & notch (390×844):** header clears the status bar, docked footers/composers clear the home indicator.
- [ ] **Keyboard avoidance:** text fields and note composers stay visible above the software keyboard and dismiss cleanly.
- [ ] **Scroll & first-load performance:** no hitching in Goals tree, Sessions list, Notes timeline, or Programs calendar.
- [ ] **Real-network sync & offline queue:** edits made offline or on flaky cellular queue, survive relaunch, and sync cleanly on reconnect.

## Issue log

| Date | Screen | Device / iOS | What happened | Severity | Guard (recipe / journey / backlog) |
|---|---|---|---|---|---|
| _YYYY-MM-DD_ | _e.g. Session Detail_ | _iPhone 12 / iOS 18.x_ | _Short factual description of what went wrong and how to reproduce._ | _P0 / P1 / P2_ | _e.g. `surface_recipes.json#...`, `JourneyTests`, or `open`_ |
