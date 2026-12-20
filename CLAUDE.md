# Nursi

Native macOS menu bar app (`mac/`) and its static site (`site/`). No dependencies. Commands are in `README.md`.

- `AwakeState` (Core) makes every decision and is pure. Put new behavior there with a test, not in `Engine`.
- `Engine` is the only place that connects `Sensors` (what macOS reports) to `PowerControl` (what Nursi asks for).
- Folders are synchronized groups in the Xcode project: new files need no project edits.
- The closed-lid setting survives the process that set it. `nursi guard-lid` resets it if the app dies; keep that path working.
- Never poll for something macOS sends an event for. Start a sensor only when a rule uses it: some ask for permission.
- `NSPopover` grows upward off the screen when its content changes. Use `PanelWindow`.
- The app uses Apple's own design: system font, native controls, the person's accent color. No custom fonts or button styles.
- Brand lamp gold `#FFB81F` (dark text `#1C1503` on it, never white) is for the app icon and the site only.
- Numbers on the site are measured. Measure again when they may have changed, with no Nursi window open.
- The site follows the `product-ui` skill (Evre's marketing page). Its body font is the system's: Timeless can't be in a public repository.
- The site's command builder (`site/script.js`) writes `nursi` commands. Change it together with `mac/Core/Arguments.swift`.
- Screenshots in `site/img` are the real app with sample data, in light and dark. Retake them when the app's look changes.
