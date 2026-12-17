import AppIntents

struct StartSessionIntent: AppIntent {
    static let title: LocalizedStringResource = "Keep Mac Awake"
    static let description = IntentDescription("Keeps this Mac awake for a set time, or until you stop it.")

    @Parameter(title: "Duration", description: "Leave empty for no time limit.", defaultUnit: .minutes)
    var duration: Measurement<UnitDuration>?

    static var parameterSummary: some ParameterSummary { Summary("Keep Mac awake for \(\.$duration)") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let end = duration.map { SessionEnd.at(.now + $0.converted(to: .seconds).value) } ?? .never
        do { try Engine.shared.start(end) } catch { throw IntentFailure(message: error.message) }
        return .result(dialog: "\(Engine.shared.state.summary)")
    }
}

struct StopSessionIntent: AppIntent {
    static let title: LocalizedStringResource = "Let Mac Sleep"
    static let description = IntentDescription("Ends every Nursi session.")

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        Engine.shared.stop()
        return .result(dialog: "\(Engine.shared.state.summary)")
    }
}

struct IsAwakeIntent: AppIntent {
    static let title: LocalizedStringResource = "Is Mac Kept Awake"
    static let description = IntentDescription("Tells whether Nursi is keeping this Mac awake.")

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Bool> & ProvidesDialog {
        .result(value: Engine.shared.state.wanted != nil, dialog: "\(Engine.shared.state.summary)")
    }
}

struct IntentFailure: Error, CustomLocalizedStringResourceConvertible {
    let message: String
    var localizedStringResource: LocalizedStringResource { "\(message)" }
}

struct NursiShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartSessionIntent(), phrases: ["Keep my Mac awake with \(.applicationName)"],
                    shortTitle: "Keep Mac Awake", systemImageName: "cup.and.saucer")
        AppShortcut(intent: StopSessionIntent(), phrases: ["Let my Mac sleep with \(.applicationName)"],
                    shortTitle: "Let Mac Sleep", systemImageName: "powersleep")
    }
}
