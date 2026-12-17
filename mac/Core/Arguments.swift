import Foundation

/// What was typed after `nursi`.
enum Arguments: Equatable {
    enum While: Equatable {
        case end(SessionEnd)
        case app(String)
        case pid(Int32)
    }

    case start(While, displayOn: Bool?, lidClosed: Bool?)
    case run([String], displayOn: Bool, lidClosed: Bool?)
    case stop, status, why, help, guardLid

    static let usage = """
        Keep this Mac awake.

          nursi start                  until you stop it
          nursi start --for 90m        for a set time (45m, 2h, 1h30m)
          nursi start --until 18:00    until a time of day
          nursi start --app Safari     while an app is open
          nursi start --pid 4242       while a process runs
          nursi start --downloads      while downloads finish
          nursi run -- make build      run a command, awake until it ends
          nursi stop                   let the Mac sleep again
          nursi status                 is Nursi keeping this Mac awake?
          nursi why                    everything keeping this Mac awake

        Options for start and run:
          --display on|off             keep the display on too (run: off)
          --lid on|off                 stay awake with the lid closed
        """

    static func parse(_ input: [String], now: Date, calendar: Calendar = .current) throws(StartError) -> Arguments {
        guard let verb = input.first else { return .help }
        let rest = Array(input.dropFirst())
        switch verb {
        case "start": return try parseStart(rest, now, calendar)
        case "run": return try parseRun(rest)
        case "stop", "status", "why", "help", "--help", "-h", "guard-lid":
            guard rest.isEmpty else { throw StartError("`nursi \(verb)` takes no options.") }
            switch verb {
            case "stop": return .stop
            case "status": return .status
            case "why": return .why
            case "guard-lid": return .guardLid
            default: return .help
            }
        default: throw StartError("Unknown command `\(verb)`. Run `nursi help` to see them all.")
        }
    }

    /// `45m`, `2h`, `1h30m`.
    static func duration(_ text: String) -> TimeInterval? {
        guard let match = text.wholeMatch(of: /(?:(\d{1,4})h)?(?:(\d{1,5})m)?/) else { return nil }
        let minutes = (match.1.flatMap { Int($0) } ?? 0) * 60 + (match.2.flatMap { Int($0) } ?? 0)
        return minutes > 0 ? TimeInterval(minutes * 60) : nil
    }

    /// The next time the clock shows `18:00`, today or tomorrow.
    static func timeOfDay(_ text: String, after now: Date, calendar: Calendar) -> Date? {
        guard let match = text.wholeMatch(of: /(\d{1,2}):(\d{2})/),
              let hour = Int(match.1), let minute = Int(match.2), hour < 24, minute < 60 else { return nil }
        return calendar.nextDate(after: now, matching: DateComponents(hour: hour, minute: minute, second: 0), matchingPolicy: .nextTime)
    }

    private static func parseStart(_ input: [String], _ now: Date, _ calendar: Calendar) throws(StartError) -> Arguments {
        var rest = input[...], target: While?, display: Bool?, lid: Bool?
        while let flag = rest.popFirst() {
            let next: While
            switch flag {
            case "--display": display = try onOff(flag, rest.popFirst()); continue
            case "--lid": lid = try onOff(flag, rest.popFirst()); continue
            case "--downloads": next = .end(.downloads)
            case "--for":
                guard let seconds = rest.popFirst().flatMap(duration) else {
                    throw StartError("`--for` needs a length of time, like 45m, 2h or 1h30m.")
                }
                next = .end(.at(now + seconds))
            case "--until":
                guard let date = rest.popFirst().flatMap({ timeOfDay($0, after: now, calendar: calendar) }) else {
                    throw StartError("`--until` needs a time of day, like 18:00.")
                }
                next = .end(.at(date))
            case "--app":
                guard let name = rest.popFirst() else { throw StartError("`--app` needs the name of an open app.") }
                next = .app(name)
            case "--pid":
                guard let pid = rest.popFirst().flatMap({ Int32($0) }), pid > 0 else {
                    throw StartError("`--pid` needs a process number.")
                }
                next = .pid(pid)
            default: throw StartError("Unknown option `\(flag)`. Run `nursi help` to see them all.")
            }
            guard target == nil else { throw StartError("Choose only one way for the session to end.") }
            target = next
        }
        return .start(target ?? .end(.never), displayOn: display, lidClosed: lid)
    }

    private static func parseRun(_ input: [String]) throws(StartError) -> Arguments {
        var rest = input[...], display = false, lid: Bool?
        while let flag = rest.first, flag.hasPrefix("--") {
            rest.removeFirst()
            switch flag {
            case "--": 
                guard !rest.isEmpty else { throw noCommand }
                return .run(Array(rest), displayOn: display, lidClosed: lid)
            case "--display": display = try onOff(flag, rest.popFirst())
            case "--lid": lid = try onOff(flag, rest.popFirst())
            default: throw StartError("Unknown option `\(flag)`. Put `--` before the command to run.")
            }
        }
        guard !rest.isEmpty else { throw noCommand }
        return .run(Array(rest), displayOn: display, lidClosed: lid)
    }

    private static let noCommand = StartError("Add the command to run, like `nursi run -- make build`.")

    private static func onOff(_ flag: String, _ value: String?) throws(StartError) -> Bool {
        switch value {
        case "on": true
        case "off": false
        default: throw StartError("`\(flag)` needs on or off.")
        }
    }
}
