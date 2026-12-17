# Nursi

Native macOS menu bar app (`mac/`) and its static site (`site/`). No dependencies. Commands are in `README.md`.

- `AwakeState` (Core) makes every decision and is pure. Put new behavior there with a test, not in `Engine`.
- `Engine` is the only place that connects `Sensors` (what macOS reports) to `PowerControl` (what Nursi asks for).
- Folders are synchronized groups in the Xcode project: new files need no project edits.
- The closed-lid setting survives the process that set it. `nursi guard-lid` resets it if the app dies; keep that path working.
- Never poll for something macOS sends an event for. Start a sensor only when a rule uses it: some ask for permission.
- `NSPopover` grows upward off the screen when its content changes. Use `PanelWindow`.
- The Timeless font is licensed and gitignored; text falls back to the system font without it.
- Numbers on the site are measured. Measure again when they may have changed.
