import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var engine: Engine

    var body: some View {
        TabView {
            GeneralView(engine: engine).tabItem { Label("General", systemImage: "gearshape") }
            RulesView(engine: engine).tabItem { Label("Rules", systemImage: "list.bullet") }
            HistoryView(history: engine.state.history).tabItem { Label("History", systemImage: "clock") }
            AboutView().tabItem { Label("About", systemImage: "info.circle") }
        }
        .padding(16)
        .frame(minWidth: 560, minHeight: 460)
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
            if let problem = engine.problem { Notice(text: problem) }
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
                    Text("Let the display turn off on battery")
                    Text("Your Mac keeps working. Turn this off if you often present while unplugged.")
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
                    Button(copied ? "Copied" : "Copy install command") {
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
        .font(.text(13))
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
                    .font(.mono(12))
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
            Text("Nursi").font(.heading(36)).tracking(-0.9)
            Text("Version \(version)").font(.mono(12)).foregroundStyle(.secondary)
            Text("Made by Ebn Sina").font(.text(14))
            Text("No account, no tracking, no network connections.").font(.text(13)).foregroundStyle(.secondary)
            Link("Website", destination: URL(string: "https://ebnsina.github.io/nursi/")!).font(.text(13, medium: true))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct HistoryView: View {
    let history: [HistoryEntry]

    private static let length: Duration.UnitsFormatStyle = .units(allowed: [.hours, .minutes], width: .narrow, zeroValueUnits: .hide)

    var body: some View {
        if history.isEmpty {
            ContentUnavailableView("No sessions yet", systemImage: "clock", description: Text("Finished sessions show up here, with the reason each one ended."))
        } else {
            Table(history) {
                TableColumn("Session") { Text($0.label).font(.text(13)) }
                TableColumn("Started") {
                    Text($0.started.formatted(date: .abbreviated, time: .shortened)).font(.mono(11)).monospacedDigit()
                }
                .width(170)
                TableColumn("Length") { Text(length(of: $0)).font(.mono(11)).monospacedDigit() }.width(70)
                TableColumn("Ended because") { Text($0.reason.label).font(.text(13)) }
            }
        }
    }

    private func length(of entry: HistoryEntry) -> String {
        let seconds = entry.ended.timeIntervalSince(entry.started)
        return seconds < 60 ? "< 1m" : Duration.seconds(seconds).formatted(Self.length)
    }
}
