# CombatLogActivity

A small WoW Forever addon that shows whether combat logging is on.

- **Minimap icon.** A note icon with a green check when logging is on, and greyed out with a red X when it is off. A yellow `?` means the state is unknown. Hover over it for the current state and the last change. Drag it to move it around the minimap.
- **Chat warning on every change**, with what made the change:
  ```
  [CombatLogActivity] Combat logging turned ON by addon Details.
  [CombatLogActivity] Combat logging turned OFF by the /combatlog command.
  [CombatLogActivity] Combat logging turned ON by a script ("LoggingCombat(true)").
  [CombatLogActivity] Combat logging turned OFF by you (CombatLogActivity window).
  [CombatLogActivity] Combat logging turned ON by an unknown source.
  ```
- **Window.** Click the icon, or type `/cla`, to open a small window with a button that turns logging on or off. Press Esc or click the X to close it.

## Install

1. Copy this folder into `World of Warcraft\_forever_\Interface\AddOns\`. The folder must be named exactly `CombatLogActivity` and contain `CombatLogActivity.toc`. A GitHub "Download ZIP" unpacks as `CombatLogActivity-main`, so rename it.
2. Restart the game, or `/reload` if it was already installed.

The `.toc` declares interface `16001` (WoW Forever 1.60.1). If a later Forever patch changes that number, the addon list will call it out of date. Tick "Load out of date AddOns" or update the number.

## How it works

The game's `LoggingCombat()` function is **rate limited to about 5 calls per 10 seconds, shared by every addon and the `/combatlog` command**, and plain checks count too. Polling it would interfere with other addons and with `/combatlog`, so this addon does not poll:

- It **hooks** `LoggingCombat` with `hooksecurefunc`, so it hears about every change made through the normal function as it happens, and costs nothing toward the limit. Inside the hook it reads the call stack (`debugstack`) to name the caller:
  - **`addon <Name>`**: another addon's folder.
  - **`the /combatlog command`**: Blizzard's chat code, whether typed or in a macro.
  - **`a script ("…")`**: `/run`, a macro, or code an addon built at runtime.
- It **checks the real state** once at load, 3 seconds after each loading screen, and when you open the window (at most once every 5 seconds). These checks catch changes the hook cannot see.
- **"an unknown source"** means one of those checks found a change the hook never saw. Usually this is an addon that loaded before this one and kept its own copy of `LoggingCombat`. It could also be the game client itself.
- **The toggle button** waits 3 seconds after each click so repeated clicks cannot use up the shared limit.

## Files

- `CombatLogActivity.toc`: addon metadata
- `Core.lua`: everything else
