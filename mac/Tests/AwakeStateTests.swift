import Foundation
import Testing

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let onPower = World(runningApps: ["zoom"], battery: 80)
private let rule = Rule(name: "Zoom", conditions: [Condition(kind: .appRunning, value: "zoom")],
                        options: SessionOptions(displayOn: false))

private extension AwakeState {
    mutating func update(_ world: World, rules: [Rule] = [], after seconds: TimeInterval = 0) {
        update(world, rules: rules, limits: Limits(), now: now + seconds)
    }
}

struct AwakeStateTests {
    @Test func startsFreeToSleep() {
        #expect(AwakeState().wanted == nil)
    }

    @Test func timedSessionEndsOnTime() throws {
        var state = AwakeState()
        try state.start(.at(now + 60), options: SessionOptions(), now: now)
        state.update(onPower, after: 59)
        #expect(state.wanted != nil)
        state.update(onPower, after: 60)
        #expect(state.wanted == nil)
        #expect(state.history.first?.reason == .finished)
    }

    @Test func pastTimeIsRefused() {
        var state = AwakeState()
        #expect(throws: StartError.self) { try state.start(.at(now), options: SessionOptions(), now: now) }
    }

    @Test func newSessionReplacesTheOldOne() throws {
        var state = AwakeState()
        try state.start(.never, options: SessionOptions(), now: now)
        try state.start(.at(now + 60), options: SessionOptions(), now: now)
        #expect(state.sessions.count == 1)
        #expect(state.history.first?.reason == .replaced)
    }

    @Test func finishedBuildLeavesTheMainSessionRunning() throws {
        var state = AwakeState()
        try state.start(.at(now + 3600), options: SessionOptions(displayOn: false), now: now)
        try state.start(.process(pid: 1, name: "make"), options: SessionOptions(displayOn: false, lidClosed: true), now: now)
        #expect(state.wanted == SessionOptions(displayOn: false, lidClosed: true))
        state.finish(state.sessions.first { $0.end.isProcess }!.id, reason: .finished, now: now)
        #expect(state.wanted == SessionOptions(displayOn: false, lidClosed: false))
    }

    @Test func appSessionEndsWhenTheAppQuits() throws {
        var state = AwakeState()
        try state.start(.app(bundleID: "zoom", name: "Zoom"), options: SessionOptions(), now: now)
        state.update(onPower)
        #expect(state.sessions.count == 1)
        state.update(World())
        #expect(state.sessions.isEmpty)
    }

    @Test func extendingAddsTime() throws {
        var state = AwakeState()
        try state.start(.at(now + 60), options: SessionOptions(), now: now)
        state.extendMain(by: 1800)
        #expect(state.nextEnd == now + 1860)
    }

    @Test func ruleFollowsItsCondition() {
        var state = AwakeState()
        state.update(onPower, rules: [rule])
        #expect(state.wanted == SessionOptions(displayOn: false))
        state.update(World(), rules: [rule])
        #expect(state.wanted == nil)
        #expect(state.history.first?.label == "Rule: Zoom")
    }

    @Test func stoppedRuleStaysOffUntilItStopsMatching() {
        var state = AwakeState()
        state.update(onPower, rules: [rule])
        state.stopAll(reason: .stopped, now: now)
        state.update(onPower, rules: [rule])
        #expect(state.wanted == nil)
        state.update(World(), rules: [rule])
        state.update(onPower, rules: [rule])
        #expect(state.wanted != nil)
    }

    @Test func lowBatteryEndsEverythingAndRefusesNewSessions() throws {
        var state = AwakeState()
        try state.start(.never, options: SessionOptions(), now: now)
        var low = onPower
        low.pluggedIn = false
        low.battery = 20
        state.update(low, rules: [rule])
        #expect(state.wanted == nil)
        #expect(state.history.first?.reason == .battery)
        #expect(throws: StartError.self) { try state.start(.never, options: SessionOptions(), now: now) }
        low.pluggedIn = true
        state.update(low, rules: [rule])
        #expect(state.wanted != nil)
    }

    @Test func noBatteryMeansNoBatteryLimit() {
        var state = AwakeState()
        state.update(World(pluggedIn: false, battery: nil))
        #expect(state.block == nil)
    }

    @Test func heatHoldsUntilTheLidOpens() throws {
        var state = AwakeState()
        try state.start(.never, options: SessionOptions(lidClosed: true), now: now)
        var world = onPower
        world.tooHot = true
        state.update(world)
        #expect(state.wanted != nil, "Heat with the lid open is the Mac's own business")
        world.lidClosed = true
        state.update(world, rules: [rule])
        #expect(state.block == .heat)
        world.tooHot = false
        state.update(world, rules: [rule])
        #expect(state.wanted == nil, "Cooling down in the bag must not restart a rule")
        world.lidClosed = false
        state.update(world, rules: [rule])
        #expect(state.wanted != nil)
    }

    private static let unplugged = World(pluggedIn: false, battery: 80)

    private static let displayRule = Rule(name: "Desk", conditions: [Condition(kind: .externalDisplay)], options: SessionOptions(displayOn: true))
    private static func deskWorld(pluggedIn: Bool) -> World {
        var world = unplugged
        world.pluggedIn = pluggedIn
        world.externalDisplay = true
        return world
    }

    /// Reported: the screen went dark and locked before the chosen time, because the Mac was on battery.
    @Test(arguments: [SessionEnd.never, .at(Date(timeIntervalSinceReferenceDate: 1e10)), .process(pid: 1, name: "make")])
    func aSessionKeepsTheDisplayOnWhenUnplugged(end: SessionEnd) throws {
        var state = AwakeState()
        try state.start(end, options: SessionOptions(displayOn: true), now: now)
        state.update(Self.unplugged)
        #expect(state.wanted?.displayOn == true)
        #expect(!state.displayHeldBack)
    }

    @Test func aSessionWithTheDisplayOffLeavesItOff() throws {
        var state = AwakeState()
        try state.start(.never, options: SessionOptions(displayOn: false), now: now)
        state.update(Self.unplugged)
        #expect(state.wanted?.displayOn == false)
        #expect(!state.displayHeldBack)
    }

    @Test func rulesLetTheDisplayTurnOffWhenUnplugged() throws {
        var state = AwakeState()
        let update = { (state: inout AwakeState, pluggedIn: Bool, limits: Limits) in
            state.update(Self.deskWorld(pluggedIn: pluggedIn), rules: [Self.displayRule], limits: limits, now: now)
        }
        update(&state, false, Limits())
        #expect(state.wanted?.displayOn == false)
        #expect(state.displayHeldBack)
        update(&state, false, Limits(saveBattery: false))
        #expect(state.wanted?.displayOn == true, "The setting turns battery saving off")
        update(&state, true, Limits())
        #expect(state.wanted?.displayOn == true, "Plugged in, rules keep it on")
        update(&state, false, Limits())
        try state.start(.never, options: SessionOptions(displayOn: true), now: now)
        #expect(state.wanted?.displayOn == true, "A session beside the rule still wins")
    }

    @Test func keepingTheDisplayOnLastsUntilNothingRuns() {
        var state = AwakeState()
        let update = { (state: inout AwakeState, pluggedIn: Bool) in
            state.update(Self.deskWorld(pluggedIn: pluggedIn), rules: [Self.displayRule], limits: Limits(), now: now)
        }
        update(&state, false)
        state.keepDisplayOnAnyway()
        #expect(state.wanted?.displayOn == true)
        update(&state, true)
        update(&state, false)
        #expect(state.wanted?.displayOn == true, "Plugging in and out must not undo the choice")
        state.update(Self.unplugged)
        update(&state, false)
        #expect(state.wanted?.displayOn == false)
    }

    @Test func settingsSavedBeforeSaveBatteryStillLoad() throws {
        let saved = Data(#"{"batteryFloor":35,"stopWhenHot":false}"#.utf8)
        #expect(try JSONDecoder().decode(Limits.self, from: saved) == Limits(batteryFloor: 35, stopWhenHot: false))
        let noFloor = Limits(batteryFloor: nil, saveBattery: false)
        #expect(try JSONDecoder().decode(Limits.self, from: JSONEncoder().encode(noFloor)) == noFloor)
    }

    @Test func historyIsCapped() throws {
        var state = AwakeState()
        for _ in 0..<(AwakeState.historyLimit + 5) {
            try state.start(.never, options: SessionOptions(), now: now)
        }
        #expect(state.history.count == AwakeState.historyLimit)
    }
}
