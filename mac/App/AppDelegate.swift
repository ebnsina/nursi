import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var panel: PanelWindow?
    private var settingsWindow: NSWindow?
    private var signals: [DispatchSourceSignal] = []
    private var engine: Engine { .shared }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        ControlServer.start()
        followState()
        followHotKeys()
        // `kill` and log out should restore normal sleep just like Quit does.
        for number in [SIGTERM, SIGINT, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            signals.append(source)
        }
    }

    func applicationWillTerminate(_ notification: Notification) { engine.quit() }

    /// Opening the app again is the way in when the menu bar is full and the icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.option) == true {
            engine.toggle()
            if engine.problem != nil { showPanel() }
        } else if let panel {
            panel.close()
        } else {
            showPanel()
        }
    }

    private func showPanel() {
        guard panel == nil, let button = item.button, let window = button.window, let screen = window.screen else { return }
        let content = PanelView(engine: engine) { [weak self] in
            self?.panel?.close()
            self?.showSettings()
        }
        let panel = PanelWindow(below: window.convertToScreen(button.frame), on: screen.frame, content: content) { [weak self] in
            // Views exist only while they are visible, which keeps memory low the rest of the time.
            self?.panel = nil
            self?.engine.problem = nil
        }
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
    }

    private func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(engine: engine)))
            window.title = "Nursi"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 640, height: 560))
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { settingsWindow = nil }

    private func followState() {
        let awake = withObservationTracking { engine.state.wanted != nil } onChange: { [weak self] in
            Task { @MainActor in self?.followState() }
        }
        let label = awake ? "Nursi: keeping this Mac awake" : "Nursi: this Mac is free to sleep"
        item.button?.image = CupGlyph.menuBarImage(full: awake, label: label)
        item.button?.toolTip = label
    }

    private func followHotKeys() {
        let (toggle, display) = withObservationTracking { (engine.settings.toggleKey, engine.settings.displayKey) } onChange: { [weak self] in
            Task { @MainActor in self?.followHotKeys() }
        }
        let refused = HotKeys.register([
            (toggle, { Engine.shared.toggle() }),
            (display, {
                var options = Engine.shared.settings.options
                options.displayOn.toggle()
                Engine.shared.setOptions(options)
            }),
        ])
        if let first = refused.first {
            engine.problem = "Another app already uses \(first.label). Choose a different shortcut in Settings."
        }
    }
}
