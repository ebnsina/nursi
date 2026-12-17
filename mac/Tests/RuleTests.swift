import Foundation
import Testing

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}()

/// Dec 14, 2026 is a Monday.
private func at(day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
}

struct RuleTests {
    @Test func allConditionsMustMatch() {
        let rule = Rule(name: "Desk", conditions: [Condition(kind: .externalDisplay), Condition(kind: .powerAdapter)])
        #expect(rule.matches(World(externalDisplay: true, pluggedIn: true), now: .now))
        #expect(!rule.matches(World(externalDisplay: true, pluggedIn: false), now: .now))
    }

    @Test func emptyOrUnfinishedRuleNeverMatches() {
        #expect(!Rule(name: "Empty").matches(World(), now: .now))
        #expect(!Rule(name: "No network", conditions: [Condition(kind: .wifi)]).matches(World(), now: .now))
    }

    @Test func disabledRuleNeverMatches() {
        let rule = Rule(name: "Off", enabled: false, conditions: [Condition(kind: .powerAdapter)])
        #expect(!rule.matches(World(), now: .now))
    }

    @Test func thresholdsAreStrictlyAbove() {
        let battery = Condition(kind: .battery, percent: 50)
        #expect(battery.matches(World(battery: 51), now: .now, calendar: utc))
        #expect(!battery.matches(World(battery: 50), now: .now, calendar: utc))
        #expect(!battery.matches(World(battery: nil), now: .now, calendar: utc))
        #expect(Condition(kind: .cpu, percent: 30).matches(World(cpu: 30.5), now: .now, calendar: utc))
    }

    @Test func workdaySchedule() {
        let work = Condition(kind: .schedule)
        #expect(work.matches(World(), now: at(day: 14, 9), calendar: utc))
        #expect(!work.matches(World(), now: at(day: 14, 8, 59), calendar: utc))
        #expect(!work.matches(World(), now: at(day: 14, 17), calendar: utc))
        #expect(!work.matches(World(), now: at(day: 13, 12), calendar: utc))
    }

    @Test func overnightScheduleBelongsToItsFirstDay() {
        let monday = Condition(kind: .schedule, days: [2], from: 22 * 60, to: 6 * 60)
        #expect(monday.matches(World(), now: at(day: 14, 23), calendar: utc))
        #expect(monday.matches(World(), now: at(day: 15, 5), calendar: utc))
        #expect(!monday.matches(World(), now: at(day: 14, 5), calendar: utc))
        #expect(!monday.matches(World(), now: at(day: 15, 23), calendar: utc))
    }

    @Test func saturdayNightRunsIntoSunday() {
        let saturday = Condition(kind: .schedule, days: [7], from: 22 * 60, to: 6 * 60)
        #expect(saturday.matches(World(), now: at(day: 20, 1), calendar: utc))
    }

    @Test func equalTimesMeanAllDay() {
        let day = Condition(kind: .schedule, days: [2], from: 0, to: 0)
        #expect(day.matches(World(), now: at(day: 14, 23, 59), calendar: utc))
    }

    @Test func rulesSurviveSaving() throws {
        let rule = Rule(name: "Night", conditions: [Condition(kind: .schedule, days: [1, 7])])
        #expect(try JSONDecoder().decode(Rule.self, from: JSONEncoder().encode(rule)) == rule)
    }
}
