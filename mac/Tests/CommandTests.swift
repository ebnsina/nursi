import Foundation
import Testing

private let now = Date(timeIntervalSince1970: 1_800_000_000) // Jan 15, 2027, 08:00 UTC
private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}()

private func parse(_ line: String) throws -> Arguments {
    try Arguments.parse(line.split(separator: " ").map(String.init), now: now, calendar: utc)
}

struct CommandTests {
    @Test(arguments: [("45m", 2700.0), ("2h", 7200), ("1h30m", 5400), ("90m", 5400)])
    func readsDurations(text: String, seconds: TimeInterval) {
        #expect(Arguments.duration(text) == seconds)
    }

    @Test(arguments: ["", "0m", "h", "5", "-5m", "1.5h", "30m1h", "99999999999h"])
    func refusesBadDurations(text: String) {
        #expect(Arguments.duration(text) == nil)
    }

    @Test func untilMeansTheNextTimeTheClockShowsIt() throws {
        #expect(try parse("start --until 18:00") == .start(.end(.at(now + 10 * 3600)), displayOn: nil, lidClosed: nil))
        #expect(try parse("start --until 07:00") == .start(.end(.at(now + 23 * 3600)), displayOn: nil, lidClosed: nil))
        #expect(throws: StartError.self) { try parse("start --until 25:00") }
    }

    @Test func readsStart() throws {
        #expect(try parse("start") == .start(.end(.never), displayOn: nil, lidClosed: nil))
        #expect(try parse("start --pid 42 --display off --lid on") == .start(.pid(42), displayOn: false, lidClosed: true))
    }

    @Test func runLeavesTheCommandAlone() throws {
        #expect(try parse("run -- make --for all") == .run(["make", "--for", "all"], displayOn: false, lidClosed: nil))
        #expect(try parse("run --lid on make -j8") == .run(["make", "-j8"], displayOn: false, lidClosed: true))
    }

    @Test(arguments: ["start --for", "start --for 1h --downloads", "start --lid maybe", "start --nope", "run", "run --", "run --nope x", "stop now", "dance"])
    func refusesNonsense(line: String) {
        #expect(throws: StartError.self) { try parse(line) }
    }
}

struct SystemReadingTests {
    @Test func blockersSkipWhatDoesNotPreventSleep() {
        func held(_ type: String, _ name: String, level: Int = 255) -> [String: Any] {
            ["AssertType": type, "Process Name": name, "AssertLevel": level]
        }
        let blockers = Blocker.parse([
            1: [held("PreventUserIdleSystemSleep", "caffeinate")],
            2: [held("UserIsActive", "WindowServer")],
            3: [held("PreventUserIdleDisplaySleep", "Zoom"), held("PreventUserIdleSystemSleep", "Zoom")],
            4: [held("PreventUserIdleSystemSleep", "Off", level: 0)],
        ])
        #expect(blockers.map(\.name) == ["caffeinate", "Zoom"])
        #expect(blockers.map(\.keepsDisplayOn) == [false, true])
    }

    @Test func downloadsCountOnlyWhileGrowing() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        try Data().write(to: folder.appending(path: "done.zip"))
        #expect(try !Downloads.inProgress(in: folder, now: .now))
        let safari = folder.appending(path: "movie.mp4.download")
        try FileManager.default.createDirectory(at: safari, withIntermediateDirectories: true)
        try Data().write(to: safari.appending(path: "movie.mp4"))
        #expect(try Downloads.inProgress(in: folder, now: .now))
        #expect(try !Downloads.inProgress(in: folder, now: .now + 600), "A paused download must not hold the Mac awake")
        #expect(throws: (any Error).self) { try Downloads.inProgress(in: folder.appending(path: "missing"), now: .now) }
    }
}
