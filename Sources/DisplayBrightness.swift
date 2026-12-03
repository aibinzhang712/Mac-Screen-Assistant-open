import Cocoa
import IOKit

enum DisplayControlMode: String, Equatable {
    case native
    case ddc
    case gamma

    var label: String {
        switch self {
        case .native: return "内建"
        case .ddc: return "硬件调光"
        case .gamma: return "软件调光"
        }
    }

    var shortLabel: String {
        switch self {
        case .native: return "内建"
        case .ddc: return "DDC"
        case .gamma: return "软件"
        }
    }
}

struct DisplayBrightnessItem: Equatable, Identifiable {
    let id: CGDirectDisplayID
    let storageKey: String
    let name: String
    let isBuiltin: Bool
    var mode: DisplayControlMode
    var brightness: Double
    var maxDDC: UInt16

    var percentageText: String {
        "\(Int((DisplayBrightnessMath.clamp(brightness) * 100).rounded()))%"
    }
}

enum BrightnessKeyDisposition: Equatable {
    case passToSystemWithFineModifiers(displayID: CGDirectDisplayID)
    case consumedByExternalDisplay(item: DisplayBrightnessItem)
}

enum DDCCICodec {
    static let slaveAddress: UInt32 = 0x37
    static let dataAddress: UInt32 = 0x51
    static let vcpLuminance: UInt8 = 0x10

    static func makeReadPacket(vcp: UInt8 = vcpLuminance) -> [UInt8] {
        let chk: UInt8 = 0x6E ^ UInt8(dataAddress) ^ 0x82 ^ 0x01 ^ vcp
        return [0x82, 0x01, vcp, chk]
    }

    static func makeWritePacket(vcp: UInt8 = vcpLuminance, value: UInt16) -> [UInt8] {
        let hi = UInt8((value >> 8) & 0xFF)
        let lo = UInt8(value & 0xFF)
        let chk: UInt8 = 0x6E ^ UInt8(dataAddress) ^ 0x84 ^ 0x03 ^ vcp ^ hi ^ lo
        return [0x84, 0x03, vcp, hi, lo, chk]
    }

    static func parseReadReply(_ bytes: [UInt8], expectedVCP: UInt8 = vcpLuminance) -> (current: UInt16, max: UInt16)? {
        guard bytes.count >= 11,
              bytes[2] == 0x02,
              bytes[3] == 0x00,
              bytes[4] == expectedVCP else {
            return nil
        }
        let maxVal = (UInt16(bytes[6]) << 8) | UInt16(bytes[7])
        guard maxVal > 0 else { return nil }
        let curVal = (UInt16(bytes[8]) << 8) | UInt16(bytes[9])
        return (min(curVal, maxVal), maxVal)
    }

    static func normalizedToDDC(_ value: Double, maxValue: UInt16) -> UInt16 {
        let clamped = DisplayBrightnessMath.clamp(value)
        let effectiveMax = max(1, Int(maxValue))
        return UInt16((clamped * Double(effectiveMax)).rounded())
    }

    static func ddcToNormalized(current: UInt16, maxValue: UInt16) -> Double {
        guard maxValue > 0 else { return 1.0 }
        return DisplayBrightnessMath.clamp(Double(current) / Double(maxValue))
    }
}

enum DisplayBrightnessMath {
    static let fineStep: Double = 1.0 / 64.0
    static let minGammaMax: CGGammaValue = 0.08

    static func clamp(_ value: Double) -> Double {
        min(1.0, max(0.0, value))
    }

    static func stepped(_ current: Double, isUp: Bool, step: Double = fineStep) -> Double {
        let delta = isUp ? step : -step
        return clamp(current + delta)
    }

    static func gammaTableMax(for brightness: Double) -> CGGammaValue {
        let b = CGGammaValue(clamp(brightness))
        return minGammaMax + (1.0 - minGammaMax) * b
    }

    static func targetDisplayID(
        at point: NSPoint,
        screens: [(id: CGDirectDisplayID, frame: NSRect)],
        fallbackID: CGDirectDisplayID?
    ) -> CGDirectDisplayID? {
        if let exact = screens.first(where: { $0.frame.contains(point) }) {
            return exact.id
        }
        if let edge = screens.first(where: { $0.frame.insetBy(dx: -1.0, dy: -1.0).contains(point) }) {
            return edge.id
        }
        if let fallbackID, screens.contains(where: { $0.id == fallbackID }) {
            return fallbackID
        }
        return screens.first?.id
    }
}

struct ConnectedScreenInfo {
    let id: CGDirectDisplayID
    let frame: NSRect
    let name: String
    let isBuiltin: Bool
    let storageKey: String
}

protocol DisplaySystemAdapting {
    func connectedScreens() -> [ConnectedScreenInfo]
    func canChangeNativeBrightness(_ displayID: CGDirectDisplayID) -> Bool
    func getNativeBrightness(_ displayID: CGDirectDisplayID) -> Double?
    @discardableResult
    func setNativeBrightness(_ displayID: CGDirectDisplayID, value: Double) -> Bool
    func probeExternalDDC(for screen: ConnectedScreenInfo) -> (current: UInt16, max: UInt16)?
    func writeExternalDDC(for displayID: CGDirectDisplayID, value: UInt16) -> Bool
    func applyGamma(for displayID: CGDirectDisplayID, brightness: Double)
    func restoreAllGamma()
    func loadSavedBrightness(for storageKey: String) -> Double?
    func saveBrightness(_ value: Double, for storageKey: String)
}

private final class DisplaySystemBridge {
    typealias CanChangeFn = @convention(c) (CGDirectDisplayID) -> Bool
    typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    typealias SetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    typealias AVCreateWithServiceFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    typealias AVReadI2CFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    typealias AVWriteI2CFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private let canChangeFn: CanChangeFn?
    private let getBrightnessFn: GetBrightnessFn?
    private let setBrightnessFn: SetBrightnessFn?

    private let avCreateWithServiceFn: AVCreateWithServiceFn?
    private let avReadI2CFn: AVReadI2CFn?
    private let avWriteI2CFn: AVWriteI2CFn?

    init() {
        if let dsHandle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY) {
            canChangeFn = dlsym(dsHandle, "DisplayServicesCanChangeBrightness").map { unsafeBitCast($0, to: CanChangeFn.self) }
            getBrightnessFn = dlsym(dsHandle, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: GetBrightnessFn.self) }
            setBrightnessFn = dlsym(dsHandle, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: SetBrightnessFn.self) }
        } else {
            canChangeFn = nil
            getBrightnessFn = nil
            setBrightnessFn = nil
        }

        if let ioHandle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) {
            avCreateWithServiceFn = dlsym(ioHandle, "IOAVServiceCreateWithService").map { unsafeBitCast($0, to: AVCreateWithServiceFn.self) }
            avReadI2CFn = dlsym(ioHandle, "IOAVServiceReadI2C").map { unsafeBitCast($0, to: AVReadI2CFn.self) }
            avWriteI2CFn = dlsym(ioHandle, "IOAVServiceWriteI2C").map { unsafeBitCast($0, to: AVWriteI2CFn.self) }
        } else {
            avCreateWithServiceFn = nil
            avReadI2CFn = nil
            avWriteI2CFn = nil
        }
    }

    func canChangeNativeBrightness(_ id: CGDirectDisplayID) -> Bool {
        canChangeFn?(id) ?? false
    }

    func getNativeBrightness(_ id: CGDirectDisplayID) -> Double? {
        guard let fn = getBrightnessFn else { return nil }
        var value: Float = 0
        guard fn(id, &value) == 0 else { return nil }
        return DisplayBrightnessMath.clamp(Double(value))
    }

    func setNativeBrightness(_ id: CGDirectDisplayID, value: Double) -> Bool {
        guard let fn = setBrightnessFn else { return false }
        return fn(id, Float(DisplayBrightnessMath.clamp(value))) == 0
    }

    func findAVService(for displayID: CGDirectDisplayID, localizedName: String, externalDisplayCount: Int) -> CFTypeRef? {
        guard let avCreateWithServiceFn else { return nil }

        let targetTag = findFramebufferTag(for: displayID, localizedName: localizedName)

        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var externalServices: [(service: io_service_t, path: String)] = []
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            let loc = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            if loc == "External" {
                var pathBuf = [CChar](repeating: 0, count: 512)
                let path = IORegistryEntryGetPath(entry, kIOServicePlane, &pathBuf) == KERN_SUCCESS
                    ? String(cString: pathBuf)
                    : ""
                externalServices.append((entry, path))
            } else {
                IOObjectRelease(entry)
            }
            entry = IOIteratorNext(iterator)
        }
        defer {
            for item in externalServices {
                IOObjectRelease(item.service)
            }
        }

        if let tag = targetTag,
           let matched = externalServices.first(where: { $0.path.contains("/\(tag):") }) {
            return avCreateWithServiceFn(kCFAllocatorDefault, matched.service)?.takeRetainedValue()
        }

        if externalDisplayCount == 1, externalServices.count == 1 {
            return avCreateWithServiceFn(kCFAllocatorDefault, externalServices[0].service)?.takeRetainedValue()
        }

        return nil
    }

    private func performWriteCycles(_ avService: CFTypeRef, packet: [UInt8], cycles: Int = 2) -> Bool {
        guard let avWriteI2CFn else { return false }
        var anySuccess = false
        for cycle in 0..<cycles {
            var bytes = packet
            let rc = bytes.withUnsafeMutableBytes { raw -> IOReturn in
                guard let base = raw.baseAddress else { return kIOReturnBadArgument }
                return avWriteI2CFn(avService, DDCCICodec.slaveAddress, DDCCICodec.dataAddress, base, UInt32(raw.count))
            }
            if rc == KERN_SUCCESS {
                anySuccess = true
            }
            if cycle + 1 < cycles {
                usleep(10_000)
            }
        }
        return anySuccess
    }

    func readDDC(_ avService: CFTypeRef, vcp: UInt8 = DDCCICodec.vcpLuminance) -> (current: UInt16, max: UInt16)? {
        guard let avReadI2CFn else { return nil }
        let send = DDCCICodec.makeReadPacket(vcp: vcp)
        for _ in 0..<3 {
            guard performWriteCycles(avService, packet: send) else {
                usleep(30_000)
                continue
            }
            usleep(45_000)
            var reply = [UInt8](repeating: 0, count: 11)
            let rrc = reply.withUnsafeMutableBytes { raw -> IOReturn in
                guard let base = raw.baseAddress else { return kIOReturnBadArgument }
                return avReadI2CFn(avService, DDCCICodec.slaveAddress, 0x00, base, UInt32(raw.count))
            }
            if rrc == KERN_SUCCESS, let parsed = DDCCICodec.parseReadReply(reply, expectedVCP: vcp) {
                return parsed
            }
            usleep(30_000)
        }
        return nil
    }

    func writeDDC(_ avService: CFTypeRef, vcp: UInt8 = DDCCICodec.vcpLuminance, value: UInt16) -> Bool {
        performWriteCycles(avService, packet: DDCCICodec.makeWritePacket(vcp: vcp, value: value))
    }

    private func findFramebufferTag(for displayID: CGDirectDisplayID, localizedName: String) -> String? {
        let vendor = CGDisplayVendorNumber(displayID)
        let model = CGDisplayModelNumber(displayID)
        let serial = CGDisplaySerialNumber(displayID)

        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOMobileFramebuffer"), &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            guard let da = IORegistryEntryCreateCFProperty(service, "DisplayAttributes" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any],
                  let prod = da["ProductAttributes"] as? [String: Any] else {
                continue
            }

            let mfg = (prod["LegacyManufacturerID"] as? NSNumber)?.uint32Value ?? 0
            let pid = (prod["ProductID"] as? NSNumber)?.uint32Value ?? 0
            let ser = (prod["SerialNumber"] as? NSNumber)?.uint32Value ?? 0
            let name = prod["ProductName"] as? String ?? ""

            let hardwareMatch = mfg == vendor && pid == model && (serial == 0 || ser == 0 || ser == serial)
            let nameMatch = !name.isEmpty && name == localizedName
            guard hardwareMatch || nameMatch else { continue }

            var pathBuf = [CChar](repeating: 0, count: 512)
            if IORegistryEntryGetPath(service, kIOServicePlane, &pathBuf) == KERN_SUCCESS {
                let path = String(cString: pathBuf)
                for component in path.split(separator: "/") {
                    if component.hasPrefix("disp") {
                        return String(component.split(separator: "@").first ?? component)
                    }
                }
            }
        }
        return nil
    }
}

final class SystemDisplayAdapter: DisplaySystemAdapting {
    private let bridge = DisplaySystemBridge()
    private let serviceLock = NSLock()
    private var avServices: [CGDirectDisplayID: CFTypeRef] = [:]
    private let defaults = UserDefaults.standard
    private let defaultsPrefix = "displayBrightness."

    func connectedScreens() -> [ConnectedScreenInfo] {
        let screens = NSScreen.screens
        var rawInfos: [(id: CGDirectDisplayID, frame: NSRect, name: String, isBuiltin: Bool, baseKey: String)] = []

        for screen in screens {
            guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                continue
            }
            let id = CGDirectDisplayID(num.uint32Value)
            let isBuiltin = CGDisplayIsBuiltin(id) != 0
            let vendor = CGDisplayVendorNumber(id)
            let model = CGDisplayModelNumber(id)
            let serial = CGDisplaySerialNumber(id)
            let baseKey = "display-\(vendor)-\(model)-\(serial)"
            let rawName = screen.localizedName.trimmingCharacters(in: .whitespacesAndNewlines)
            let name: String = {
                if rawName.isEmpty {
                    return isBuiltin ? "内建显示器" : "外接显示器"
                }
                if isBuiltin {
                    if rawName.caseInsensitiveCompare("Built-in Retina Display") == .orderedSame {
                        return "内建视网膜显示器"
                    }
                    if rawName.caseInsensitiveCompare("Built-in Display") == .orderedSame {
                        return "内建显示器"
                    }
                }
                return rawName
            }()
            rawInfos.append((id: id, frame: screen.frame, name: name, isBuiltin: isBuiltin, baseKey: baseKey))
        }

        let keyCounts = Dictionary(grouping: rawInfos, by: \.baseKey).mapValues(\.count)
        return rawInfos.map { info in
            let uniqueKey = (keyCounts[info.baseKey] ?? 0) > 1 ? "\(info.baseKey)-\(info.id)" : info.baseKey
            return ConnectedScreenInfo(
                id: info.id,
                frame: info.frame,
                name: info.name,
                isBuiltin: info.isBuiltin,
                storageKey: uniqueKey
            )
        }
    }

    func canChangeNativeBrightness(_ displayID: CGDirectDisplayID) -> Bool {
        bridge.canChangeNativeBrightness(displayID)
    }

    func getNativeBrightness(_ displayID: CGDirectDisplayID) -> Double? {
        bridge.getNativeBrightness(displayID)
    }

    @discardableResult
    func setNativeBrightness(_ displayID: CGDirectDisplayID, value: Double) -> Bool {
        bridge.setNativeBrightness(displayID, value: value)
    }

    func probeExternalDDC(for screen: ConnectedScreenInfo) -> (current: UInt16, max: UInt16)? {
        let externalCount = connectedScreens().filter { !$0.isBuiltin && !bridge.canChangeNativeBrightness($0.id) }.count
        guard let avService = bridge.findAVService(
            for: screen.id,
            localizedName: screen.name,
            externalDisplayCount: max(1, externalCount)
        ) else {
            serviceLock.lock()
            avServices.removeValue(forKey: screen.id)
            serviceLock.unlock()
            return nil
        }

        serviceLock.lock()
        avServices[screen.id] = avService
        serviceLock.unlock()

        if let parsed = bridge.readDDC(avService) {
            return parsed
        }
        serviceLock.lock()
        avServices.removeValue(forKey: screen.id)
        serviceLock.unlock()
        return nil
    }

    func writeExternalDDC(for displayID: CGDirectDisplayID, value: UInt16) -> Bool {
        serviceLock.lock()
        let avService = avServices[displayID]
        serviceLock.unlock()
        guard let avService else { return false }
        return bridge.writeDDC(avService, value: value)
    }

    func applyGamma(for displayID: CGDirectDisplayID, brightness: Double) {
        let maxVal = DisplayBrightnessMath.gammaTableMax(for: brightness)
        CGSetDisplayTransferByFormula(
            displayID,
            0, maxVal, 1,
            0, maxVal, 1,
            0, maxVal, 1
        )
    }

    func restoreAllGamma() {
        CGDisplayRestoreColorSyncSettings()
    }

    func loadSavedBrightness(for storageKey: String) -> Double? {
        let key = defaultsPrefix + storageKey
        guard defaults.object(forKey: key) != nil else { return nil }
        return DisplayBrightnessMath.clamp(defaults.double(forKey: key))
    }

    func saveBrightness(_ value: Double, for storageKey: String) {
        defaults.set(DisplayBrightnessMath.clamp(value), forKey: defaultsPrefix + storageKey)
    }
}

final class DisplayBrightnessController {
    private struct DDCThrottleState {
        var pendingValue: UInt16?
        var isScheduled = false
        var lastWriteTime = DispatchTime(uptimeNanoseconds: 0)
        var consecutiveFailures = 0
    }

    private let adapter: DisplaySystemAdapting
    private let ddcQueue = DispatchQueue(label: "com.local.nativebrightness.ddc", qos: .userInteractive)
    private let ddcMinIntervalNs: UInt64 = 45_000_000

    private(set) var displays: [DisplayBrightnessItem] = []
    private var screenFrames: [(id: CGDirectDisplayID, frame: NSRect)] = []
    private var ddcStates: [CGDirectDisplayID: DDCThrottleState] = [:]
    private var nativeSyncWorkItems: [CGDirectDisplayID: DispatchWorkItem] = [:]
    private var hasAppliedGamma = false
    private var refreshGeneration: UInt64 = 0
    private var screenObserver: NSObjectProtocol?

    var onDisplaysChanged: (([DisplayBrightnessItem]) -> Void)?
    var onExternalKeyAdjusted: ((DisplayBrightnessItem) -> Void)?

    init(adapter: DisplaySystemAdapting = SystemDisplayAdapter()) {
        self.adapter = adapter
    }

    deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
    }

    func start() {
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.refreshDisplays()
            }
        }
        refreshDisplays()
    }

    func refreshDisplays() {
        refreshGeneration &+= 1
        let gen = refreshGeneration

        let screens = adapter.connectedScreens()
        screenFrames = screens.map { ($0.id, $0.frame) }

        let existingByID = Dictionary(uniqueKeysWithValues: displays.map { ($0.id, $0) })
        var nextItems: [DisplayBrightnessItem] = []
        var externalToProbe: [ConnectedScreenInfo] = []

        for screen in screens {
            let isNative = adapter.canChangeNativeBrightness(screen.id)
            if isNative {
                let brightness = adapter.getNativeBrightness(screen.id)
                    ?? existingByID[screen.id]?.brightness
                    ?? 1.0
                nextItems.append(
                    DisplayBrightnessItem(
                        id: screen.id,
                        storageKey: screen.storageKey,
                        name: screen.name,
                        isBuiltin: screen.isBuiltin,
                        mode: .native,
                        brightness: brightness,
                        maxDDC: 100
                    )
                )
            } else if let prev = existingByID[screen.id] {
                nextItems.append(
                    DisplayBrightnessItem(
                        id: screen.id,
                        storageKey: screen.storageKey,
                        name: screen.name,
                        isBuiltin: screen.isBuiltin,
                        mode: prev.mode,
                        brightness: prev.brightness,
                        maxDDC: prev.maxDDC
                    )
                )
                externalToProbe.append(screen)
            } else {
                let saved = adapter.loadSavedBrightness(for: screen.storageKey) ?? 1.0
                nextItems.append(
                    DisplayBrightnessItem(
                        id: screen.id,
                        storageKey: screen.storageKey,
                        name: screen.name,
                        isBuiltin: screen.isBuiltin,
                        mode: .ddc,
                        brightness: saved,
                        maxDDC: 100
                    )
                )
                externalToProbe.append(screen)
            }
        }

        let activeIDs = Set(screens.map(\.id))
        for workItem in nativeSyncWorkItems where !activeIDs.contains(workItem.key) {
            workItem.value.cancel()
            nativeSyncWorkItems.removeValue(forKey: workItem.key)
        }
        ddcQueue.async { [weak self] in
            guard let self else { return }
            self.ddcStates = self.ddcStates.filter { activeIDs.contains($0.key) }
        }

        displays = nextItems
        onDisplaysChanged?(displays)

        guard !externalToProbe.isEmpty else { return }

        ddcQueue.async { [weak self] in
            guard let self else { return }
            var results: [(id: CGDirectDisplayID, ddc: (current: UInt16, max: UInt16)?)] = []
            for screen in externalToProbe {
                let parsed = self.adapter.probeExternalDDC(for: screen)
                results.append((screen.id, parsed))
            }

            DispatchQueue.main.async { [weak self] in
                guard let self, self.refreshGeneration == gen else { return }
                var changed = false
                for result in results {
                    guard let idx = self.displays.firstIndex(where: { $0.id == result.id }) else { continue }
                    if let ddc = result.ddc {
                        let norm = DDCCICodec.ddcToNormalized(current: ddc.current, maxValue: ddc.max)
                        if self.displays[idx].mode != .ddc || self.displays[idx].maxDDC != ddc.max || abs(self.displays[idx].brightness - norm) > 0.0005 {
                            self.displays[idx].mode = .ddc
                            self.displays[idx].maxDDC = ddc.max
                            self.displays[idx].brightness = norm
                            self.adapter.saveBrightness(norm, for: self.displays[idx].storageKey)
                            changed = true
                        }
                    } else {
                        if self.displays[idx].mode != .gamma {
                            self.displays[idx].mode = .gamma
                            changed = true
                        }
                        if self.displays[idx].brightness < 0.999 {
                            self.adapter.applyGamma(for: result.id, brightness: self.displays[idx].brightness)
                            self.hasAppliedGamma = true
                        }
                    }
                }
                if changed {
                    self.onDisplaysChanged?(self.displays)
                }
            }
        }
    }

    func syncNativeBrightnesses() {
        var changed = false
        for idx in displays.indices where displays[idx].mode == .native {
            if let live = adapter.getNativeBrightness(displays[idx].id),
               abs(live - displays[idx].brightness) > 0.002 {
                displays[idx].brightness = live
                changed = true
            }
        }
        if changed {
            onDisplaysChanged?(displays)
        }
    }

    func setBrightness(for displayID: CGDirectDisplayID, value: Double, fromKeyboard: Bool = false) {
        guard let idx = displays.firstIndex(where: { $0.id == displayID }) else { return }
        let clamped = DisplayBrightnessMath.clamp(value)
        displays[idx].brightness = clamped
        let item = displays[idx]

        let emitUIUpdates = { [weak self] in
            guard let self else { return }
            self.onDisplaysChanged?(self.displays)
            if item.mode != .native {
                self.adapter.saveBrightness(clamped, for: item.storageKey)
            }
            if fromKeyboard && item.mode != .native {
                self.onExternalKeyAdjusted?(item)
            }
        }

        if fromKeyboard {
            DispatchQueue.main.async(execute: emitUIUpdates)
        } else {
            emitUIUpdates()
        }

        switch item.mode {
        case .native:
            adapter.setNativeBrightness(displayID, value: clamped)
        case .gamma:
            if fromKeyboard {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.adapter.applyGamma(for: displayID, brightness: clamped)
                    self.hasAppliedGamma = true
                }
            } else {
                adapter.applyGamma(for: displayID, brightness: clamped)
                hasAppliedGamma = true
            }
        case .ddc:
            let rawValue = DDCCICodec.normalizedToDDC(clamped, maxValue: item.maxDDC)
            enqueueDDCWrite(displayID: displayID, rawValue: rawValue)
        }
    }

    func handleBrightnessKey(isUp: Bool, isKeyDown: Bool = true, mouseLocation: NSPoint) -> BrightnessKeyDisposition {
        let screensForRouting: [(id: CGDirectDisplayID, frame: NSRect)]
        if !screenFrames.isEmpty {
            screensForRouting = screenFrames
        } else {
            let liveScreens = adapter.connectedScreens()
            screenFrames = liveScreens.map { ($0.id, $0.frame) }
            screensForRouting = screenFrames
        }

        let fallbackID = displays.first(where: { $0.isBuiltin })?.id ?? displays.first?.id
        guard let targetID = DisplayBrightnessMath.targetDisplayID(
            at: mouseLocation,
            screens: screensForRouting,
            fallbackID: fallbackID
        ) else {
            return .passToSystemWithFineModifiers(displayID: CGMainDisplayID())
        }

        guard let idx = displays.firstIndex(where: { $0.id == targetID }) else {
            if isKeyDown {
                scheduleNativeSync(for: targetID)
            }
            return .passToSystemWithFineModifiers(displayID: targetID)
        }

        if displays[idx].mode == .native {
            if isKeyDown {
                scheduleNativeSync(for: targetID)
            }
            return .passToSystemWithFineModifiers(displayID: targetID)
        }

        guard isKeyDown else {
            return .consumedByExternalDisplay(item: displays[idx])
        }

        let next = DisplayBrightnessMath.stepped(displays[idx].brightness, isUp: isUp)
        setBrightness(for: targetID, value: next, fromKeyboard: true)
        return .consumedByExternalDisplay(item: displays[idx])
    }

    func restoreAllGammaIfNeeded() {
        guard hasAppliedGamma else { return }
        adapter.restoreAllGamma()
        hasAppliedGamma = false
    }

    private func scheduleNativeSync(for displayID: CGDirectDisplayID) {
        nativeSyncWorkItems[displayID]?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self,
                  let idx = self.displays.firstIndex(where: { $0.id == displayID }),
                  self.displays[idx].mode == .native,
                  let live = self.adapter.getNativeBrightness(displayID) else {
                return
            }
            if abs(live - self.displays[idx].brightness) > 0.002 {
                self.displays[idx].brightness = live
                self.onDisplaysChanged?(self.displays)
            }
        }
        nativeSyncWorkItems[displayID] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(120), execute: work)
    }

    private func enqueueDDCWrite(displayID: CGDirectDisplayID, rawValue: UInt16) {
        ddcQueue.async { [weak self] in
            guard let self else { return }
            var state = self.ddcStates[displayID] ?? DDCThrottleState()
            state.pendingValue = rawValue
            if state.isScheduled {
                self.ddcStates[displayID] = state
                return
            }
            state.isScheduled = true
            self.ddcStates[displayID] = state

            let nowNs = DispatchTime.now().uptimeNanoseconds
            let lastNs = state.lastWriteTime.uptimeNanoseconds
            let elapsedNs = nowNs >= lastNs ? (nowNs - lastNs) : self.ddcMinIntervalNs
            let delayNs = elapsedNs >= self.ddcMinIntervalNs ? 0 : (self.ddcMinIntervalNs - elapsedNs)

            let flushBlock = { [weak self] in
                guard let self else { return }
                guard var currentState = self.ddcStates[displayID],
                      let targetRaw = currentState.pendingValue else {
                    self.ddcStates[displayID]?.isScheduled = false
                    return
                }
                currentState.pendingValue = nil
                currentState.isScheduled = false
                currentState.lastWriteTime = .now()
                self.ddcStates[displayID] = currentState

                let success = self.adapter.writeExternalDDC(for: displayID, value: targetRaw)
                if success {
                    self.ddcStates[displayID]?.consecutiveFailures = 0
                } else {
                    let failures = (self.ddcStates[displayID]?.consecutiveFailures ?? 0) + 1
                    self.ddcStates[displayID]?.consecutiveFailures = failures
                    if failures >= 3 {
                        self.fallbackDisplayToGamma(displayID)
                    }
                }
            }

            if delayNs == 0 {
                self.ddcQueue.async(execute: flushBlock)
            } else {
                self.ddcQueue.asyncAfter(deadline: .now() + .nanoseconds(Int(delayNs)), execute: flushBlock)
            }
        }
    }

    private func fallbackDisplayToGamma(_ displayID: CGDirectDisplayID) {
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  let idx = self.displays.firstIndex(where: { $0.id == displayID }),
                  self.displays[idx].mode == .ddc else {
                return
            }
            self.displays[idx].mode = .gamma
            self.adapter.applyGamma(for: displayID, brightness: self.displays[idx].brightness)
            self.hasAppliedGamma = true
            self.onDisplaysChanged?(self.displays)
        }
    }
}
