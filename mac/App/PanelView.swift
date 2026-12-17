import SwiftUI

struct PanelView: View {
    let engine: Engine
    let openSettings: () -> Void

    @State private var blockers: [Blocker] = []
    @State private var blockersProblem: String?
    @State private var pickingTime = false
    @State private var until = Date.now + 3600

    /// Read before the first frame, so the panel opens at its full size.
    init(engine: Engine, openSettings: @escaping () -> Void) {
        self.engine = engine
        self.openSettings = openSettings
        do { _blockers = State(initialValue: try Blocker.current()) } catch {
            _blockersProblem = State(initialValue: error.localizedDescription)
        }
    }

    private static let presets: [(label: String, minutes: Int?)] = [
        ("15m", 15), ("30m", 30), ("1h", 60), ("90m", 90), ("2h", 120), ("4h", 240), ("8h", 480), ("No limit", nil),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if let message = engine.problem ?? engine.state.block?.message {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            sessionPicker
            Divider()
            switches
            Divider()
            others
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 320)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5)) // Only fails when the panel closes.
                readBlockers()
            }
        }
        .onChange(of: engine.state.wanted) { readBlockers() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(engine.state.wanted == nil ? "Free to Sleep" : "Staying Awake").font(.title3.bold())
                Spacer()
                if let end = engine.state.nextEnd, end > .now {
                    Text(timerInterval: Date.now...end, countsDown: true)
                        .monospacedDigit().foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                        .frame(maxWidth: 80, alignment: .trailing)
                }
            }
            if engine.state.wanted != nil {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(engine.state.reasons.enumerated()), id: \.offset) { Text($1).lineLimit(1) }
                }
                .foregroundStyle(.secondary)
                HStack {
                    Button { engine.stop() } label: { Text("Stop").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                    if engine.state.nextEnd != nil {
                        Button("Add 30 Minutes") { engine.extend() }
                    }
                }
                .controlSize(.large)
            }
        }
    }

    private var sessionPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Keep Awake For")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(Self.presets, id: \.label) { preset in
                    Button {
                        engine.tryStart(preset.minutes.map { .at(.now + Double($0) * 60) } ?? .never)
                    } label: {
                        Text(preset.label).lineLimit(1).frame(maxWidth: .infinity)
                    }
                }
            }
            HStack(spacing: 6) {
                Button("Until…") { pickingTime.toggle() }
                WhileMenu(engine: engine)
            }
            if pickingTime {
                HStack {
                    DatePicker("End time", selection: $until, displayedComponents: .hourAndMinute).labelsHidden()
                    Spacer()
                    Button("Start") { startUntil() }.buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private var switches: some View {
        VStack(spacing: 8) {
            SwitchRow(title: "Keep the display on", symbol: "display", isOn: option(\.displayOn))
            if engine.state.displayHeldBack {
                HStack {
                    Text("On battery, so it can turn off").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Keep It On") { engine.keepDisplayOnAnyway() }
                }
                .padding(.leading, 28)
            }
            SwitchRow(title: "Stay awake with the lid closed", symbol: "laptopcomputer", isOn: option(\.lidClosed))
        }
    }

    @ViewBuilder private var others: some View {
        // Several copies of one program are one line with a count.
        let others = Dictionary(grouping: blockers.filter { $0.pid != ProcessInfo.processInfo.processIdentifier }, by: \.name)
            .sorted { $0.key.lowercased() < $1.key.lowercased() }
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Also Keeping This Mac Awake")
            if let blockersProblem {
                Text(blockersProblem).foregroundStyle(.secondary)
            } else if others.isEmpty {
                Text("Nothing else").foregroundStyle(.secondary)
            }
            ForEach(others.prefix(6), id: \.key) { name, copies in
                HStack {
                    Text(copies.count > 1 ? "\(name) (\(copies.count))" : name).lineLimit(1)
                    Spacer()
                    if copies.contains(where: \.keepsDisplayOn) {
                        Image(systemName: "display").foregroundStyle(.secondary).help("Also keeps the display on")
                            .accessibilityLabel("Also keeps the display on")
                    }
                }
            }
            if others.count > 6 {
                Text("And \(others.count - 6) more").foregroundStyle(.secondary)
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("Settings…", action: openSettings).keyboardShortcut(",")
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
    }

    private func option(_ path: WritableKeyPath<SessionOptions, Bool>) -> Binding<Bool> {
        Binding { engine.settings.options[keyPath: path] } set: { value in
            var options = engine.settings.options
            options[keyPath: path] = value
            engine.setOptions(options)
        }
    }

    private func startUntil() {
        let time = Calendar.current.dateComponents([.hour, .minute], from: until)
        guard let date = Calendar.current.nextDate(after: .now, matching: time, matchingPolicy: .nextTime) else { return }
        engine.tryStart(.at(date))
        pickingTime = false
    }

    private func readBlockers() {
        do {
            blockers = try Blocker.current()
            blockersProblem = nil
        } catch {
            blockersProblem = error.localizedDescription
        }
    }
}

private struct SwitchRow: View {
    let title: String
    let symbol: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 20).accessibilityHidden(true)
            Text(title).accessibilityHidden(true)
            Spacer()
            Toggle(title, isOn: $isOn).toggleStyle(.switch).controlSize(.mini).labelsHidden()
        }
    }
}

/// "While…": until an app quits or downloads finish.
private struct WhileMenu: View {
    let engine: Engine

    var body: some View {
        Menu {
            Button("Downloads finish") { engine.tryStart(.downloads) }
            Section("An app is open") {
                ForEach(OpenApp.all()) { app in
                    Button(app.name) { engine.tryStart(.app(bundleID: app.id, name: app.name)) }
                }
            }
        } label: {
            Text("While…")
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .fixedSize()
    }
}

struct OpenApp: Identifiable, Hashable {
    let id: String
    let name: String

    static func all() -> [OpenApp] {
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in app.bundleIdentifier.map { OpenApp(id: $0, name: app.localizedName ?? $0) } }
        return Set(apps).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
