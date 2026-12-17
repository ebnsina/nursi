import Foundation
import IOKit.pwr_mgt

/// Something that is keeping this Mac, or only its display, from sleeping.
struct Blocker: Identifiable, Equatable {
    let pid: Int32
    let name: String
    let keepsDisplayOn: Bool

    var id: Int32 { pid }

    private static let systemTypes: Set<String> = [
        "PreventUserIdleSystemSleep", "PreventSystemSleep", "NoIdleSleepAssertion",
    ]
    private static let displayTypes: Set<String> = ["PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion"]

    /// Parts of macOS that hold the Mac awake for a reason worth saying plainly.
    private static let plainNames = [
        "powerd": "The display is on", "coreaudiod": "Sound is playing or recording", "runningboardd": "An app's background work",
    ]

    static func current() throws(StartError) -> [Blocker] {
        var result: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&result) == kIOReturnSuccess else {
            throw StartError("macOS didn't say what is keeping this Mac awake. Try again in a moment.")
        }
        return parse(result?.takeRetainedValue() as? [Int32: [[String: Any]]] ?? [:])
    }

    static func parse(_ byProcess: [Int32: [[String: Any]]]) -> [Blocker] {
        byProcess.compactMap { pid, assertions -> Blocker? in
            let active = assertions.filter { ($0["AssertLevel"] as? Int ?? 0) > 0 }
            let types = Set(active.compactMap { $0["AssertType"] as? String })
            let display = !types.isDisjoint(with: displayTypes)
            guard display || !types.isDisjoint(with: systemTypes) else { return nil }
            let process = active.first?["Process Name"] as? String ?? "Process \(pid)"
            return Blocker(pid: pid, name: plainNames[process] ?? process, keepsDisplayOn: display)
        }
        .sorted { ($0.name.lowercased(), $0.pid) < ($1.name.lowercased(), $1.pid) }
    }
}
