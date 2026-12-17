import AppKit
import CoreAudio
import CoreLocation
import CoreWLAN
import IOBluetooth
import IOKit.ps
import IOKit.pwr_mgt
import IOKit.usb

/// Watches the Mac and keeps `world` current. Reacts to system events, and polls only for what has none.
final class Sensors: NSObject {
    private(set) var world = World()
    var onChange: () -> Void = {}

    private var observers: [NSObjectProtocol] = []
    private var started: Set<Condition.Kind> = []
    private var polled: Set<Condition.Kind> = []
    private var watchesDownloads = false
    private var timer: DispatchSourceTimer?
    private let ports = IONotificationPortCreate(kIOMainPortDefault)!
    private let location = CLLocationManager()
    private var cpuSamples: [Double] = []
    private var lastTicks: (busy: UInt64, total: UInt64)?

    private var context: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }

    override init() {
        super.init()
        IONotificationPortSetDispatchQueue(ports, .main)
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observe(workspace, name) { $0.readApps() }
        }
        // Fires on every app switch, so it reads only the one thing that changed.
        observe(workspace, NSWorkspace.didActivateApplicationNotification) { $0.readFrontApp() }
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            observe(workspace, name) { $0.readVolumes() }
        }
        // Timers and events can be missed while asleep.
        observe(workspace, NSWorkspace.didWakeNotification) { $0.readAll() }
        observe(.default, NSApplication.didChangeScreenParametersNotification) { $0.readDisplays() }
        observe(.default, ProcessInfo.thermalStateDidChangeNotification) { $0.readThermal() }

        let power = IOPSNotificationCreateRunLoopSource({ Sensors.from($0).readPower() }, context).takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), power, .commonModes)

        var lid: io_object_t = 0
        let root = Lid.rootDomain()
        IOServiceAddInterestNotification(ports, root, kIOGeneralInterest, { context, _, _, _ in
            Sensors.from(context).readLid()
        }, context, &lid)
        IOObjectRelease(root)
        readAll()
    }

    /// Starts only what the rules need, so nobody is asked for a permission they don't use.
    func watch(_ kinds: Set<Condition.Kind>, downloads: Bool) {
        for kind in kinds { start(kind) }
        let polled = kinds.intersection([.process, .cpu, .schedule])
        guard polled != self.polled || downloads != watchesDownloads else { return }
        self.polled = polled
        watchesDownloads = downloads
        if !polled.contains(.cpu) { cpuSamples = []; lastTicks = nil; world.cpu = 0 }
        timer?.cancel()
        timer = nil
        guard !polled.isEmpty || downloads else { return }
        let seconds = polled == [.schedule] && !downloads ? 30 : 10
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .seconds(seconds), leeway: .seconds(seconds / 5))
        timer.setEventHandler { [weak self] in self?.poll() }
        timer.resume()
        self.timer = timer
    }

    func readDownloads() throws(StartError) {
        do {
            let folder = try FileManager.default.url(for: .downloadsDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            world.downloading = try Downloads.inProgress(in: folder, now: .now)
        } catch {
            log.error("Can't read Downloads: \(error)")
            world.downloading = false
            throw StartError("Nursi can't see your Downloads folder. Allow it in System Settings > Privacy & Security > Files & Folders.")
        }
    }

    // MARK: Starting

    func start(_ kind: Condition.Kind) {
        guard started.insert(kind).inserted else { return }
        switch kind {
        case .wifi:
            location.delegate = self
            location.requestWhenInUseAuthorization()
            CWWiFiClient.shared().delegate = self
            do {
                try CWWiFiClient.shared().startMonitoringEvent(with: .ssidDidChange)
            } catch {
                log.error("Can't watch Wi-Fi: \(error)")
            }
            readWiFi()
        case .usb: startUSB()
        case .bluetooth:
            IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(bluetoothConnected))
            for device in connectedBluetooth() {
                device.register(forDisconnectNotification: self, selector: #selector(bluetoothDisconnected))
            }
            readBluetooth()
        case .audioOutput:
            var address = Self.defaultOutput
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.readAudio() }
            }
            readAudio()
        case .process: update { $0.processes = Processes.allNames() }
        case .appRunning, .appInFront, .externalDisplay, .powerAdapter, .battery, .volume, .cpu, .schedule: break
        }
    }

    private func startUSB() {
        for type in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let status = IOServiceAddMatchingNotification(ports, type, IOServiceMatching("IOUSBHostDevice"), { context, iterator in
                Sensors.drain(iterator)
                Sensors.from(context).readUSB()
            }, context, &iterator)
            if status != kIOReturnSuccess { log.error("Can't watch USB: \(status)") }
            // macOS sends nothing more until the first batch has been read.
            Self.drain(iterator)
        }
        readUSB()
    }

    private static func drain(_ iterator: io_iterator_t) {
        while case let item = IOIteratorNext(iterator), item != 0 { IOObjectRelease(item) }
    }

    private static func from(_ context: UnsafeMutableRawPointer?) -> Sensors {
        Unmanaged<Sensors>.fromOpaque(context!).takeUnretainedValue()
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ read: @escaping @MainActor (Sensors) -> Void) {
        observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { read(self) } }
        })
    }

    // MARK: Reading

    private func update(_ change: (inout World) -> Void) {
        let old = world
        change(&world)
        if world != old { onChange() }
    }

    private func readAll() {
        readApps()
        readFrontApp()
        readVolumes()
        readDisplays()
        readThermal()
        readPower()
        readLid()
    }

    private func poll() {
        if polled.contains(.process) { world.processes = Processes.allNames() }
        if polled.contains(.cpu) { sampleCPU() }
        if watchesDownloads { try? readDownloads() } // Logged there; losing access ends the session.
        onChange()
    }

    private func readApps() {
        update { $0.runningApps = Set(NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }.compactMap(\.bundleIdentifier)) }
    }

    private func readFrontApp() {
        update { $0.frontApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
    }

    private func readVolumes() {
        let keys: Set<URLResourceKey> = [.volumeNameKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: .skipHiddenVolumes) ?? []
        update { $0.volumes = Set(urls.compactMap { try? $0.resourceValues(forKeys: keys).volumeName }) }
    }

    private func readDisplays() {
        update {
            $0.externalDisplay = NSScreen.screens.contains { screen in
                let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
                return id.map { CGDisplayIsBuiltin($0) == 0 } ?? false
            }
        }
    }

    private func readThermal() {
        let state = ProcessInfo.processInfo.thermalState
        update { $0.tooHot = state == .serious || state == .critical }
    }

    private func readLid() {
        update { $0.lidClosed = Lid.isClosed }
    }

    private func readPower() {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        let battery = sources
            .compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
            .first { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }
        update {
            $0.pluggedIn = IOPSGetProvidingPowerSourceType(info).takeUnretainedValue() as String == kIOPMACPowerKey
            $0.battery = (battery?[kIOPSCurrentCapacityKey] as? Int).flatMap { level in
                (battery?[kIOPSMaxCapacityKey] as? Int).map { level * 100 / max($0, 1) }
            }
        }
    }

    private func readWiFi() {
        update { $0.wifi = CWWiFiClient.shared().interface()?.ssid() }
    }

    private func readUSB() {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator) == kIOReturnSuccess else { return }
        defer { IOObjectRelease(iterator) }
        var names: Set<String> = []
        while case let device = IOIteratorNext(iterator), device != 0 {
            defer { IOObjectRelease(device) }
            let name = IORegistryEntryCreateCFProperty(device, "USB Product Name" as CFString, nil, 0)?.takeRetainedValue()
            if let name = name as? String { names.insert(name) }
        }
        update { $0.usb = names }
    }

    private func connectedBluetooth() -> [IOBluetoothDevice] {
        (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []).filter { $0.isConnected() }
    }

    private func readBluetooth() {
        update { $0.bluetooth = Set(connectedBluetooth().compactMap(\.name)) }
    }

    @objc private func bluetoothConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        device.register(forDisconnectNotification: self, selector: #selector(bluetoothDisconnected))
        readBluetooth()
    }

    @objc private func bluetoothDisconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        notification.unregister()
        readBluetooth()
    }

    private static let defaultOutput = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    private func readAudio() {
        var address = Self.defaultOutput
        var device = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr else {
            return update { $0.audioOutput = nil }
        }
        address.mSelector = kAudioObjectPropertyName
        var name: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name)
        update { $0.audioOutput = status == noErr ? name?.takeRetainedValue() as String? : nil }
    }

    private func sampleCPU() {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return log.error("Can't read CPU load: \(status)") }
        let (user, system, idle, nice) = info.cpu_ticks
        let busy = UInt64(user) + UInt64(system) + UInt64(nice), total = busy + UInt64(idle)
        defer { lastTicks = (busy, total) }
        guard let last = lastTicks, total > last.total, busy >= last.busy else { return }
        cpuSamples = (cpuSamples + [Double(busy - last.busy) / Double(total - last.total) * 100]).suffix(6)
        world.cpu = cpuSamples.max() ?? 0
    }
}

extension Sensors: CWEventDelegate, CLLocationManagerDelegate {
    nonisolated func ssidDidChangeForWiFiInterface(withName interfaceName: String) {
        Task { @MainActor in readWiFi() }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in readWiFi() }
    }

    /// Without location access macOS hides the network name.
    var wifiNameIsHidden: Bool { [.denied, .restricted].contains(location.authorizationStatus) }
}
