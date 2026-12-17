import AppKit

setlinebuf(stdout)
let notRunning = Control.Reply(ok: true, message: "Nursi isn't running, so it isn't keeping this Mac awake.")
do {
    try run(Arguments.parse(Array(CommandLine.arguments.dropFirst()), now: .now))
} catch {
    fail(error.localizedDescription)
}

func run(_ arguments: Arguments) throws {
    switch arguments {
    case .help:
        print(Arguments.usage)
    case .why:
        let blockers = try Blocker.current()
        if blockers.isEmpty { print("Nothing is keeping this Mac awake.") }
        for blocker in blockers {
            print("\(blocker.name) (\(blocker.pid))\(blocker.keepsDisplayOn ? ", keeps the display on" : "")")
        }
    case .status:
        finish(try Control.send(.status) ?? notRunning)
    case .stop:
        finish(try Control.send(.stop) ?? notRunning)
    case .start(let target, let display, let lid):
        finish(try sendLaunchingApp(.start(sessionEnd(for: target), displayOn: display, lidClosed: lid)))
    case .run(let command, let display, let lid):
        let name = (command[0] as NSString).lastPathComponent
        let request = Control.Request.start(.process(pid: getpid(), name: name), displayOn: display, lidClosed: lid)
        // The command matters more than staying awake, so it still runs, with a warning.
        do {
            let reply = try sendLaunchingApp(request)
            if !reply.ok { warn("Not keeping this Mac awake: \(reply.message)") }
        } catch {
            warn("Not keeping this Mac awake: \(error.localizedDescription)")
        }
        // Becoming the command keeps its pid, signals and exit code.
        var argv = command.map { strdup($0) } + [nil]
        execvp(argv[0], &argv)
        warn("\(command[0]): \(String(cString: strerror(errno)))")
        exit(127)
    case .guardLid:
        // Started by the app, which holds the other end of stdin. It closes when the app exits, even in a crash.
        signal(SIGINT, SIG_IGN)
        signal(SIGTERM, SIG_IGN)
        _ = FileHandle.standardInput.readDataToEndOfFile()
        try Lid.setStaysAwake(false)
    }
}

func sessionEnd(for target: Arguments.While) throws -> SessionEnd {
    switch target {
    case .end(let end): return end
    case .pid(let pid):
        guard let name = Processes.name(of: pid) else { throw StartError("No process with number \(pid) is running.") }
        return .process(pid: pid, name: name)
    case .app(let wanted):
        let apps = NSWorkspace.shared.runningApplications
        guard let app = apps.first(where: {
            $0.localizedName?.caseInsensitiveCompare(wanted) == .orderedSame || $0.bundleIdentifier == wanted
        }), let id = app.bundleIdentifier else { throw StartError("\(wanted) isn't open.") }
        return .app(bundleID: id, name: app.localizedName ?? wanted)
    }
}

func sendLaunchingApp(_ request: Control.Request) throws -> Control.Reply {
    if let reply = try Control.send(request) { return reply }
    // This command lives at Nursi.app/Contents/Helpers/nursi.
    let app = Bundle.main.executableURL!.resolvingSymlinksInPath()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    guard app.pathExtension == "app" else { throw StartError("Open Nursi first, then try again.") }
    let open = try Process.run(URL(filePath: "/usr/bin/open"), arguments: ["-g", app.path])
    open.waitUntilExit()
    for _ in 0..<50 {
        if let reply = try Control.send(request) { return reply }
        usleep(100_000)
    }
    throw StartError("Nursi didn't open. Open it from Applications, then try again.")
}

func finish(_ reply: Control.Reply) -> Never {
    if !reply.ok { fail(reply.message) }
    print(reply.message)
    exit(0)
}

func fail(_ message: String) -> Never {
    warn(message)
    exit(1)
}

func warn(_ message: String) {
    FileHandle.standardError.write(Data("nursi: \(message)\n".utf8))
}
