import Foundation
import IOKit.pwr_mgt

/// Lets the Mac run with its lid closed. Needs no admin rights.
enum Lid {
    /// `kPMSetClamshellSleepState` in IOPMLibDefs.h; Swift can't import it.
    private static let setClamshellSleepState: UInt32 = 12

    static var isClosed: Bool { property("AppleClamshellState") }

    /// The setting outlives the process that made it: whoever turns it on must make sure it is turned off.
    static func setStaysAwake(_ on: Bool) throws(StartError) {
        let root = rootDomain()
        defer { IOObjectRelease(root) }
        var connection: io_connect_t = 0
        guard IOServiceOpen(root, mach_task_self_, 0, &connection) == kIOReturnSuccess else { throw refused }
        defer { IOServiceClose(connection) }
        var value: UInt64 = on ? 1 : 0
        guard IOConnectCallScalarMethod(connection, setClamshellSleepState, &value, 1, nil, nil) == kIOReturnSuccess else {
            throw refused
        }
        // The lid closed while sleep was off, so nothing else will put the Mac to sleep now.
        if !on, isClosed, property("AppleClamshellCausesSleep") { IOPMSleepSystem(connection) }
    }

    static func rootDomain() -> io_service_t {
        IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    }

    private static let refused = StartError("macOS didn't allow changing what happens when the lid closes.")

    private static func property(_ key: String) -> Bool {
        let root = rootDomain()
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, key as CFString, nil, 0)?.takeRetainedValue() as? Bool ?? false
    }
}
