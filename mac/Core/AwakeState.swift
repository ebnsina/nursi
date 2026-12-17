import Foundation

struct Limits: Codable, Equatable {
    /// Nil turns the battery limit off.
    var batteryFloor: Int? = 20
    var stopWhenHot = true
    /// On battery, rules keep the Mac working but let the display turn off. Sessions always follow their own switch.
    var saveBattery = true

    init(batteryFloor: Int? = 20, stopWhenHot: Bool = true, saveBattery: Bool = true) {
        self.batteryFloor = batteryFloor
        self.stopWhenHot = stopWhenHot
        self.saveBattery = saveBattery
    }

    /// Settings saved before `saveBattery` existed must still load.
    init(from decoder: any Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        batteryFloor = try saved.decodeIfPresent(Int.self, forKey: .batteryFloor)
        stopWhenHot = try saved.decode(Bool.self, forKey: .stopWhenHot)
        saveBattery = try saved.decodeIfPresent(Bool.self, forKey: .saveBattery) ?? true
    }
}

enum Block: Equatable {
    case battery(Int)
    case heat

    var reason: EndReason {
        switch self {
        case .battery: .battery
        case .heat: .heat
        }
    }

    var message: String {
        switch self {
        case .battery(let level): "Battery is at \(level)%. Plug in, or lower the limit in Settings."
        case .heat: "Your Mac got too hot with the lid closed. Open the lid to let it cool down."
        }
    }
}

struct ActiveRule: Identifiable, Equatable {
    let id: UUID
    var name: String
    var options: SessionOptions
    let started: Date
}

struct StartError: LocalizedError, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Decides whether the Mac should be awake. Pure: no timers, no system calls.
struct AwakeState: Equatable {
    static let historyLimit = 100

    private(set) var sessions: [Session] = []
    private(set) var activeRules: [ActiveRule] = []
    private(set) var block: Block?
    private(set) var history: [HistoryEntry]
    /// Rules the user stopped by hand. They stay off until their conditions stop matching.
    private var dismissed: Set<UUID> = []
    private var savingBattery = false
    /// The user asked for the display to stay on despite the battery. Lasts until nothing runs.
    private var displayOnAnyway = false

    init(history: [HistoryEntry] = []) { self.history = history }

    /// Nil means the Mac is free to sleep.
    var wanted: SessionOptions? {
        guard var options = requested else { return nil }
        if displayHeldBack { options.displayOn = false }
        return options
    }

    /// Only a rule asks for the display to stay on, and nobody may be there to see it, so it may turn off to save battery.
    var displayHeldBack: Bool {
        savingBattery && !displayOnAnyway && requested?.displayOn == true && !sessions.contains { $0.options.displayOn }
    }

    private var requested: SessionOptions? {
        let all = sessions.map(\.options) + activeRules.map(\.options)
        return all.dropFirst().reduce(all.first) { $0?.merged(with: $1) }
    }

    var nextEnd: Date? {
        sessions.compactMap { if case .at(let date) = $0.end { date } else { nil } }.min()
    }

    /// The session started by hand. Process sessions run beside it and never replace it.
    var main: Session? { sessions.first { !$0.end.isProcess } }

    mutating func start(_ end: SessionEnd, options: SessionOptions, now: Date) throws(StartError) {
        if let block { throw StartError(block.message) }
        if case .at(let date) = end, date <= now { throw StartError("That time has already passed.") }
        if !end.isProcess {
            if let main { finish(main.id, reason: .replaced, now: now) }
        }
        sessions.append(Session(end: end, options: options, started: now))
    }

    mutating func extendMain(by seconds: TimeInterval) {
        guard let index = sessions.firstIndex(where: { !$0.end.isProcess }),
              case .at(let date) = sessions[index].end else { return }
        sessions[index].end = .at(date + seconds)
    }

    mutating func setMainOptions(_ options: SessionOptions) {
        guard let index = sessions.firstIndex(where: { !$0.end.isProcess }) else { return }
        sessions[index].options = options
    }

    mutating func keepDisplayOnAnyway() { displayOnAnyway = requested != nil }

    mutating func finish(_ id: UUID, reason: EndReason, now: Date) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        let session = sessions.remove(at: index)
        record(session.end.label, from: session.started, to: now, reason)
        forgetDisplayChoiceWhenIdle()
    }

    mutating func stopAll(reason: EndReason, now: Date) {
        for session in sessions { finish(session.id, reason: reason, now: now) }
        if reason == .stopped { dismissed.formUnion(activeRules.map(\.id)) }
        endRules(reason: reason, now: now) { _ in true }
    }

    mutating func update(_ world: World, rules: [Rule], limits: Limits, now: Date) {
        block = currentBlock(world, limits)
        savingBattery = limits.saveBattery && !world.pluggedIn && world.battery != nil
        if let block {
            stopAll(reason: block.reason, now: now)
            return
        }

        for session in sessions where isOver(session, world, now) {
            finish(session.id, reason: .finished, now: now)
        }

        let matching = rules.filter { $0.matches(world, now: now) }
        dismissed.formIntersection(matching.map(\.id))
        let wanted = matching.filter { !dismissed.contains($0.id) }
        endRules(reason: .finished, now: now) { active in !wanted.contains { $0.id == active.id } }
        for rule in wanted {
            if let index = activeRules.firstIndex(where: { $0.id == rule.id }) {
                activeRules[index].name = rule.name
                activeRules[index].options = rule.options
            } else {
                activeRules.append(ActiveRule(id: rule.id, name: rule.name, options: rule.options, started: now))
            }
        }
    }

    private func currentBlock(_ world: World, _ limits: Limits) -> Block? {
        // Heat holds until the lid opens, so a Mac in a bag can't cool off and start again.
        if limits.stopWhenHot, world.lidClosed, world.tooHot || block == .heat { return .heat }
        if let floor = limits.batteryFloor, let level = world.battery, !world.pluggedIn, level <= floor {
            return .battery(level)
        }
        return nil
    }

    private func isOver(_ session: Session, _ world: World, _ now: Date) -> Bool {
        switch session.end {
        case .never, .process: false
        case .at(let date): date <= now
        case .app(let bundleID, _): !world.runningApps.contains(bundleID)
        case .downloads: !world.downloading
        }
    }

    private mutating func endRules(reason: EndReason, now: Date, where shouldEnd: (ActiveRule) -> Bool) {
        for rule in activeRules where shouldEnd(rule) {
            record("Rule: \(rule.name)", from: rule.started, to: now, reason)
        }
        activeRules.removeAll(where: shouldEnd)
        forgetDisplayChoiceWhenIdle()
    }

    private mutating func forgetDisplayChoiceWhenIdle() {
        if requested == nil { displayOnAnyway = false }
    }

    private mutating func record(_ label: String, from started: Date, to ended: Date, _ reason: EndReason) {
        history.insert(HistoryEntry(label: label, started: started, ended: ended, reason: reason), at: 0)
        history = Array(history.prefix(Self.historyLimit))
    }
}
