import Foundation
import IOKit.pwr_mgt

/// Turns "should be awake" into what macOS understands.
final class PowerControl {
    private var current: SessionOptions?
    private var assertion: IOPMAssertionID?
    private var lidGuard: Pipe?

    func apply(_ wanted: SessionOptions?) throws(StartError) {
        guard wanted != current else { return }
        if wanted?.displayOn != current?.displayOn { try holdAwake(wanted) }
        let lid = wanted?.lidClosed ?? false
        if lid != (current?.lidClosed ?? false) {
            if lid { try startLidGuard() }
            try Lid.setStaysAwake(lid)
        }
        current = wanted
    }

    private func holdAwake(_ wanted: SessionOptions?) throws(StartError) {
        let old = assertion
        assertion = nil
        // Released after the new one is held, so there is no gap to sleep in.
        defer { if let old { IOPMAssertionRelease(old) } }
        guard let wanted else { return }
        let type = wanted.displayOn ? kIOPMAssertPreventUserIdleDisplaySleep : kIOPMAssertPreventUserIdleSystemSleep
        var id: IOPMAssertionID = 0
        let status = IOPMAssertionCreateWithName(
            type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Nursi session" as CFString, &id)
        guard status == kIOReturnSuccess else {
            log.error("IOPMAssertionCreateWithName failed: \(status)")
            throw StartError("macOS didn't let Nursi keep this Mac awake. Restart your Mac, then try again.")
        }
        assertion = id
    }

    /// A helper that restores normal lid behavior if this app dies without doing so. It lives as long as the app.
    private func startLidGuard() throws(StartError) {
        guard lidGuard == nil else { return }
        let pipe = Pipe(), helper = Process()
        helper.executableURL = Bundle.main.bundleURL.appending(path: "Contents/Helpers/nursi")
        helper.arguments = ["guard-lid"]
        helper.standardInput = pipe
        do {
            try helper.run()
        } catch {
            log.error("Lid guard didn't start: \(error)")
            throw StartError("Nursi is missing a file it needs for closed-lid sessions. Download it again.")
        }
        lidGuard = pipe
    }
}
