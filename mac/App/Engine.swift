import AppKit
import Observation
import UserNotifications

/// Ties it together: what macOS reports goes into `AwakeState`, and what that decides goes to `PowerControl`.
@Observable
final class Engine {
    static let shared = Engine()

    private(set) var state: AwakeState
    /// Something the user should know about, in plain words.
    var problem: String?
    var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            Storage.save(settings)
            if settings.options.lidClosed, !oldValue.options.lidClosed { askToNotify() }
            evaluate()
        }
    }

    @ObservationIgnored let sensors = Sensors()
    @ObservationIgnored private let power = PowerControl()
    @ObservationIgnored private var endTimer: DispatchSourceTimer?
    @ObservationIgnored private var processes: [UUID: DispatchSourceProcess] = [:]

    private init() {
        var problem: String?
        func load<T>(_ read: () throws -> T, or empty: T) -> T {
            do { return try read() } catch {
                problem = "Some saved settings couldn't be read, so Nursi started fresh."
                return empty
            }
        }
        settings = load(Storage.loadSettings, or: Settings())
        state = AwakeState(history: load(Storage.loadHistory, or: []))
        self.problem = problem
        sensors.onChange = { [weak self] in self?.evaluate() }
        evaluate()
    }

    func start(_ end: SessionEnd, options: SessionOptions? = nil) throws(StartError) {
        switch end {
        case .downloads:
            try sensors.readDownloads()
            guard sensors.world.downloading else { throw StartError("Nothing is downloading to your Downloads folder right now.") }
        case .app(let id, let name):
            guard sensors.world.runningApps.contains(id) else { throw StartError("\(name) isn't open.") }
        case .process(let pid, let name):
            guard kill(pid, 0) == 0 || errno == EPERM else { throw StartError("\(name) has already finished.") }
        case .never, .at: break
        }
        var next = state
        try next.start(end, options: options ?? settings.options, now: .now)
        problem = nil
        commit(next)
        if let problem { throw StartError(problem) }
    }

    /// For buttons: a failure is shown in the panel instead of thrown.
    func tryStart(_ end: SessionEnd) {
        problem = nil
        do { try start(end) } catch { problem = error.message }
    }

    func stop() {
        problem = nil
        change { $0.stopAll(reason: .stopped, now: .now) }
    }

    func toggle() {
        if state.wanted == nil { tryStart(.never) } else { stop() }
    }

    func keepDisplayOnAnyway() { change { $0.keepDisplayOnAnyway() } }

    func extend() { change { $0.extendMain(by: 30 * 60) } }

    /// The panel's switches apply to the running session and to the next one.
    func setOptions(_ options: SessionOptions) {
        settings.options = options
        change { $0.setMainOptions(options) }
    }

    func quit() { change { $0.stopAll(reason: .quit, now: .now) } }

    private func evaluate() {
        change { $0.update(sensors.world, rules: settings.rules, limits: settings.limits, now: .now) }
    }

    private func change(_ body: (inout AwakeState) -> Void) {
        var next = state
        body(&next)
        commit(next)
    }

    private func commit(_ next: AwakeState) {
        let old = state
        if next != old { state = next }
        do { try power.apply(next.wanted) } catch { problem = error.message }
        if next.history != old.history { Storage.save(next.history) }
        if next.block != nil, old.block == nil, old.wanted != nil { notify(next.block!) }
        if next.nextEnd != old.nextEnd { scheduleEnd(next.nextEnd) }
        followProcesses(next.sessions)
        let downloads = next.sessions.contains { $0.end == .downloads }
        sensors.watch(Set(settings.rules.filter(\.enabled).flatMap(\.conditions).map(\.kind)), downloads: downloads)
    }

    private func scheduleEnd(_ date: Date?) {
        endTimer?.cancel()
        endTimer = nil
        guard let date else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        // Wall time keeps counting while the Mac sleeps.
        timer.schedule(wallDeadline: .now() + max(date.timeIntervalSinceNow, 0) + 0.05)
        timer.setEventHandler { [weak self] in self?.evaluate() }
        timer.resume()
        endTimer = timer
    }

    private func followProcesses(_ sessions: [Session]) {
        for (id, source) in processes where !sessions.contains(where: { $0.id == id }) {
            source.cancel()
            processes[id] = nil
        }
        for session in sessions where processes[session.id] == nil {
            guard case .process(let pid, _) = session.end else { continue }
            let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
            source.setEventHandler { [weak self] in
                self?.change { $0.finish(session.id, reason: .finished, now: .now) }
            }
            source.resume()
            processes[session.id] = source
        }
    }

    private func askToNotify() {
        Task {
            do {
                _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            } catch {
                log.notice("Notifications unavailable: \(error)")
            }
        }
    }

    private func notify(_ block: Block) {
        let content = UNMutableNotificationContent()
        content.title = "Your Mac can sleep again"
        content.body = block.message
        // Without permission the reason still shows in the panel and in History.
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "block", content: content, trigger: nil))
    }
}
