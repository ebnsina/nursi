import ServiceManagement
import SwiftUI

/// The settings window, with the toolbar tabs Apple's own apps use.
final class SettingsTabs: NSTabViewController {
    private static let size = NSSize(width: 620, height: 500)

    init(engine: Engine) {
        super.init(nibName: nil, bundle: nil)
        tabStyle = .toolbar
        add("General", "gearshape", GeneralView(engine: engine))
        add("Rules", "list.bullet", RulesView(engine: engine))
        add("History", "clock", HistoryView(engine: engine))
        add("About", "info.circle", AboutView())
    }

    private var becameKey: NSObjectProtocol?

    /// macOS focuses the first control when the window first becomes active, which can be after it appears.
    override func viewDidAppear() {
        super.viewDidAppear()
        guard becameKey == nil, let window = view.window else { return }
        window.startWithoutFocus()
        becameKey = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let token = self.becameKey else { return }
                NotificationCenter.default.removeObserver(token)
                self.view.window?.startWithoutFocus()
            }
        }
    }

    override func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
        super.tabView(tabView, didSelect: item)
        view.window?.startWithoutFocus()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used") }

    private func add(_ title: String, _ symbol: String, _ view: some View) {
        let page = NSHostingController(rootView: view.frame(width: Self.size.width, height: Self.size.height))
        // Without this the window opens at its default width and cuts the page off.
        page.preferredContentSize = Self.size
        page.title = title
        let item = NSTabViewItem(viewController: page)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        addTabViewItem(item)
    }
}

private struct GeneralView: View {
    @Bindable var engine: Engine
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginProblem: String?
    @State private var copied = false

    private var installCommand: String {
        "sudo mkdir -p /usr/local/bin && sudo ln -sf '\(Bundle.main.bundlePath)/Contents/Helpers/nursi' /usr/local/bin/nursi"
    }

    var body: some View {
        Form {
            if let problem = engine.problem { Label(problem, systemImage: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor) }
            Section {
                Toggle("Open Nursi when you log in", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { setOpensAtLogin() }
                if let loginProblem { Text(loginProblem).foregroundStyle(.secondary) }
            }
            Section("New sessions") {
                Toggle("Keep the display on", isOn: $engine.settings.options.displayOn)
                Toggle("Stay awake with the lid closed", isOn: $engine.settings.options.lidClosed)
            }
            Section("Battery and heat") {
                Toggle(isOn: $engine.settings.limits.saveBattery) {
                    Text("On battery, rules let the display turn off")
                    Text("Your Mac keeps working. Sessions you start yourself are not affected.")
                }
                Toggle("Let the Mac sleep when the battery is low", isOn: batteryLimitOn)
                if let floor = engine.settings.limits.batteryFloor {
                    Stepper("At \(floor)% or below, when unplugged", value: batteryFloor, in: 5...90, step: 5)
                }
                Toggle("Let the Mac sleep if it gets hot with the lid closed", isOn: $engine.settings.limits.stopWhenHot)
            }
            Section("Keyboard shortcuts, in any app") {
                ShortcutField(title: "Start or stop", combo: $engine.settings.toggleKey)
                ShortcutField(title: "Keep the display on or off", combo: $engine.settings.displayKey)
            }
            Section("Terminal") {
                LabeledContent {
                    Button(copied ? "Copied" : "Copy Install Command") {
                        NSPasteboard.general.clearContents()
                        copied = NSPasteboard.general.setString(installCommand, forType: .string)
                    }
                } label: {
                    Text("Use `nursi` in Terminal")
                    Text("Paste the command into Terminal once. Then try `nursi run -- make build`.")
                }
            }
        }
        .formStyle(.grouped)

    }

    private var batteryLimitOn: Binding<Bool> {
        Binding { engine.settings.limits.batteryFloor != nil } set: { engine.settings.limits.batteryFloor = $0 ? 20 : nil }
    }

    private var batteryFloor: Binding<Int> {
        Binding { engine.settings.limits.batteryFloor ?? 20 } set: { engine.settings.limits.batteryFloor = $0 }
    }

    private func setOpensAtLogin() {
        let service = SMAppService.mainApp
        guard opensAtLogin != (service.status == .enabled) else { return }
        do {
            if opensAtLogin { try service.register() } else { try service.unregister() }
            loginProblem = nil
        } catch {
            log.error("Login item: \(error)")
            loginProblem = "macOS didn't allow this. Check System Settings > General > Login Items."
            opensAtLogin = service.status == .enabled
        }
    }
}

private struct ShortcutField: View {
    let title: String
    @Binding var combo: KeyCombo?
    @State private var monitor: Any?

    var body: some View {
        LabeledContent(title) {
            HStack {
                Button(monitor != nil ? "Press keys…" : combo?.label ?? "Set shortcut") { monitor == nil ? record() : finish() }

                if combo != nil {
                    Button("Clear") { combo = nil }
                }
            }
        }
        .onDisappear(perform: finish)
    }

    private func record() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if let pressed = KeyCombo(event) {
                combo = pressed
                finish()
            } else if event.keyCode == 53 { // Escape
                finish()
            }
            return nil
        }
    }

    private func finish() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

private struct AboutView: View {
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96).accessibilityHidden(true)
            Text("Nursi").font(.largeTitle.bold())
            Text("Version \(version)").foregroundStyle(.secondary)
            Text("Made by Ebn Sina")
            Text("No account, no tracking, no network connections.").foregroundStyle(.secondary)
            Link("Website", destination: URL(string: "https://ebnsina.github.io/nursi/")!).fontWeight(.medium)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct HistoryView: View {
    let engine: Engine
    private var history: [HistoryEntry] { engine.state.history }

    private static let length: Duration.UnitsFormatStyle = .units(allowed: [.hours, .minutes], width: .narrow, zeroValueUnits: .hide)

    var body: some View {
        if history.isEmpty {
            ContentUnavailableView("No Sessions Yet", systemImage: "clock", description: Text("Finished sessions show up here, with the reason each one ended."))
        } else {
            Table(history) {
                TableColumn("Session") { Text($0.label) }
                TableColumn("Started") {
                    Text($0.started.formatted(date: .abbreviated, time: .shortened)).monospacedDigit()
                }
                .width(170)
                TableColumn("Length") { Text(length(of: $0)).monospacedDigit() }.width(70)
                TableColumn("Ended because") { Text($0.reason.label) }
            }
        }
    }

    private func length(of entry: HistoryEntry) -> String {
        let seconds = entry.ended.timeIntervalSince(entry.started)
        return seconds < 60 ? "< 1m" : Duration.seconds(seconds).formatted(Self.length)
    }
}
