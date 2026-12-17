import Foundation

/// Answers the `nursi` command.
enum ControlServer {
    static func start() {
        guard let port = CFMessagePortCreateLocal(nil, Control.portName, { _, _, data, _ in
            guard let reply = ControlServer.answer(data as Data?) else { return nil }
            return Unmanaged.passRetained(reply as CFData)
        }, nil, nil) else {
            log.error("Can't open the control port; is another copy running?")
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMessagePortCreateRunLoopSource(nil, port, 0), .commonModes)
    }

    private static func answer(_ data: Data?) -> Data? {
        let reply: Control.Reply
        do {
            reply = handle(try JSONDecoder().decode(Control.Request.self, from: data ?? Data()))
        } catch {
            log.error("Unreadable request: \(error)")
            reply = Control.Reply(ok: false, message: "This `nursi` command doesn't match the open app. Quit Nursi and open it again.")
        }
        return try? JSONEncoder().encode(reply)
    }

    private static func handle(_ request: Control.Request) -> Control.Reply {
        let engine = Engine.shared
        switch request {
        case .start(let end, let display, let lid):
            var options = engine.settings.options
            options.displayOn = display ?? options.displayOn
            options.lidClosed = lid ?? options.lidClosed
            do { try engine.start(end, options: options) } catch { return Control.Reply(ok: false, message: error.message) }
            // Typing `--display on` is a clear choice, on battery too.
            if display == true { engine.keepDisplayOnAnyway() }
        case .stop: engine.stop()
        case .status: break
        }
        return Control.Reply(ok: true, message: engine.state.summary)
    }
}

extension AwakeState {
    var reasons: [String] { sessions.map(\.end.label) + activeRules.map { "Rule: \($0.name)" } }

    var summary: String {
        guard !reasons.isEmpty else { return "This Mac is free to sleep." }
        let display = displayHeldBack ? " The display can turn off to save battery." : ""
        return "Keeping this Mac awake. \(reasons.joined(separator: ", ")).\(display)"
    }
}
