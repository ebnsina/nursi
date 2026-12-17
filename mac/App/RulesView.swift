import SwiftUI

struct RulesView: View {
    @Bindable var engine: Engine
    @State private var editing: Rule?

    var body: some View {
        Group {
            if engine.settings.rules.isEmpty {
                ContentUnavailableView {
                    Label("No Rules Yet", systemImage: "list.bullet")
                } description: {
                    Text("A rule keeps this Mac awake on its own. For example, while Keynote is in front, or on weekdays at your desk.")
                } actions: {
                    Button("New Rule") { editing = Rule() }
                }
            } else {
                VStack(spacing: 12) {
                    HStack {
                        Text("Keep this Mac awake on its own, when things you choose are true.").foregroundStyle(.secondary)
                        Spacer()
                        Button("New Rule") { editing = Rule() }
                    }
                    List {
                        ForEach($engine.settings.rules) { $rule in row($rule) }
                    }
                }
                .padding(16)
            }
        }
        // The empty message is only as big as its text, so the page has to fill the window itself.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(item: $editing) { rule in
            RuleEditor(rule: rule, sensors: engine.sensors) { saved in
                if let index = engine.settings.rules.firstIndex(where: { $0.id == saved.id }) {
                    engine.settings.rules[index] = saved
                } else {
                    engine.settings.rules.append(saved)
                }
            }
        }
    }

    private func row(_ rule: Binding<Rule>) -> some View {
        HStack(spacing: 10) {
            Toggle("Turn on \(rule.wrappedValue.name)", isOn: rule.enabled).labelsHidden().toggleStyle(.switch).controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text(rule.wrappedValue.name).fontWeight(.medium)
                Text(rule.wrappedValue.conditions.map(\.summary).joined(separator: " and "))
                    .font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            if engine.state.activeRules.contains(where: { $0.id == rule.wrappedValue.id }) {
                Text("Active").foregroundStyle(.secondary)
            }
            Button("Edit") { editing = rule.wrappedValue }
            Button("Delete") { engine.settings.rules.removeAll { $0.id == rule.wrappedValue.id } }
        }
        .padding(.vertical, 6)
    }
}

private struct RuleEditor: View {
    @State var rule: Rule
    let sensors: Sensors
    let save: (Rule) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $rule.name, prompt: Text("Presenting"))
                }
                Section("Stay awake when all of these are true") {
                    ForEach($rule.conditions) { $condition in
                        HStack(alignment: .top) {
                            ConditionEditor(condition: $condition, sensors: sensors)
                            Button {
                                rule.conditions.removeAll { $0.id == condition.id }
                            } label: {
                                Image(systemName: "xmark")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(condition.kind.title)")
                        }
                    }
                    Menu("Add a condition") {
                        ForEach(Condition.Kind.allCases) { kind in
                            Button(kind.title, systemImage: kind.symbol) { rule.conditions.append(Condition(kind: kind)) }
                        }
                    }
                    .fixedSize()
                }
                Section("While this rule is active") {
                    Toggle("Keep the display on", isOn: $rule.options.displayOn)
                    Toggle("Stay awake with the lid closed", isOn: $rule.options.lidClosed)
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    save(rule)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!rule.isComplete)
            }
            .padding(16)
        }

        .frame(width: 500, height: 480)
    }
}

private struct ConditionEditor: View {
    @Binding var condition: Condition
    let sensors: Sensors

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(condition.kind.title, systemImage: condition.kind.symbol).fontWeight(.medium)
            switch condition.kind {
            case .externalDisplay, .powerAdapter: EmptyView()
            case .battery, .cpu: Stepper("Above \(condition.percent)%", value: $condition.percent, in: 5...95, step: 5)
            case .schedule: schedule
            case .appRunning, .appInFront: appPicker
            default: valueField
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { sensors.start(condition.kind) }
    }

    private var appPicker: some View {
        var apps = OpenApp.all()
        if !condition.value.isEmpty, !apps.contains(where: { $0.id == condition.value }) {
            apps.append(OpenApp(id: condition.value, name: condition.valueName))
        }
        return Picker("App", selection: Binding { condition.value } set: { id in
            condition.value = id
            condition.valueName = apps.first { $0.id == id }?.name ?? id
        }) {
            Text("Choose an open app").tag("")
            ForEach(apps) { Text($0.name).tag($0.id) }
        }
        .labelsHidden()
    }

    @ViewBuilder private var valueField: some View {
        HStack {
            TextField("Name", text: $condition.value, prompt: Text(condition.kind.example)).labelsHidden()
            Menu("Current") {
                let found = condition.kind.current(in: sensors.world)
                if found.isEmpty { Text("Nothing found right now") }
                ForEach(found, id: \.self) { name in Button(name) { condition.value = name } }
            }
            .fixedSize()
        }
        if condition.kind == .wifi, sensors.wifiNameIsHidden {
            Text("macOS hides network names until you allow Nursi in System Settings > Privacy & Security > Location Services.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private var schedule: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                ForEach(Condition.weekdays, id: \.self) { day in
                    Toggle(Calendar.current.shortWeekdaySymbols[day - 1], isOn: Binding {
                        condition.days.contains(day)
                    } set: { on in
                        if on { condition.days.insert(day) } else { condition.days.remove(day) }
                    })
                    .toggleStyle(.button)
                }
            }
            HStack {
                DatePicker("From", selection: time($condition.from), displayedComponents: .hourAndMinute)
                Text("to")
                DatePicker("To", selection: time($condition.to), displayedComponents: .hourAndMinute)
            }
            .labelsHidden()
        }
    }

    private func time(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding { Condition.date(minutes.wrappedValue) } set: {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
            minutes.wrappedValue = parts.hour! * 60 + parts.minute!
        }
    }
}

extension Condition {
    static var weekdays: [Int] { (0..<7).map { ($0 + Calendar.current.firstWeekday - 1) % 7 + 1 } }

    /// Minutes after midnight, as a date the time picker can show.
    static func date(_ minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
    }

    var summary: String {
        switch kind {
        case .appRunning: "\(valueName) is open"
        case .appInFront: "\(valueName) is in front"
        case .process: "\(value) runs"
        case .externalDisplay: "an external display is connected"
        case .powerAdapter: "the Mac is plugged in"
        case .battery: "the battery is above \(percent)%"
        case .wifi: "on the Wi-Fi network \(value)"
        case .usb, .bluetooth: "\(value) is connected"
        case .volume: "the drive \(value) is mounted"
        case .audioOutput: "sound plays through \(value)"
        case .cpu: "the processor is above \(percent)%"
        case .schedule: scheduleSummary
        }
    }

    private var scheduleSummary: String {
        let names = Self.weekdays.filter(days.contains).map { Calendar.current.shortWeekdaySymbols[$0 - 1] }.joined(separator: ", ")
        if from == to { return "\(names), all day" }
        let times = [from, to].map { Self.date($0).formatted(date: .omitted, time: .shortened) }
        return "\(names), \(times[0]) to \(times[1])"
    }
}

extension Condition.Kind {
    var title: String {
        switch self {
        case .appRunning: "App is open"
        case .appInFront: "App is in front"
        case .process: "Background process runs"
        case .externalDisplay: "External display connected"
        case .powerAdapter: "Plugged in"
        case .battery: "Battery level"
        case .wifi: "Wi-Fi network"
        case .usb: "USB device connected"
        case .bluetooth: "Bluetooth device connected"
        case .volume: "Drive mounted"
        case .audioOutput: "Sound output"
        case .cpu: "Processor load"
        case .schedule: "Days and times"
        }
    }

    var symbol: String {
        switch self {
        case .appRunning: "app"
        case .appInFront: "macwindow"
        case .process: "terminal"
        case .externalDisplay: "display"
        case .powerAdapter: "powerplug"
        case .battery: "battery.75percent"
        case .wifi: "wifi"
        case .usb: "cable.connector"
        case .bluetooth: "dot.radiowaves.left.and.right"
        case .volume: "externaldrive"
        case .audioOutput: "headphones"
        case .cpu: "cpu"
        case .schedule: "calendar"
        }
    }

    var example: String {
        switch self {
        case .process: "rsync"
        case .wifi: "Network name"
        case .volume: "Drive name"
        default: "Device name"
        }
    }

    /// What macOS reports right now, to choose from instead of typing.
    func current(in world: World) -> [String] {
        switch self {
        case .process: world.processes.sorted()
        case .wifi: world.wifi.map { [$0] } ?? []
        case .usb: world.usb.sorted()
        case .bluetooth: world.bluetooth.sorted()
        case .volume: world.volumes.sorted()
        case .audioOutput: world.audioOutput.map { [$0] } ?? []
        default: []
        }
    }
}
