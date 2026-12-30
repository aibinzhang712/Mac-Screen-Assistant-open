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
    var modeReason: String? = nil
    var modeShortLabel: String {
        if mode == .native && !isBuiltin { return "系统" }
        if mode == .ddc && maxDDC == 0 { return "检测中" }
        return mode.shortLabel
    }
    var modeHelp: String { modeReason ?? (mode == .native && !isBuiltin ? "系统原生调光" : mode.label) }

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

struct ConnectedScreenInfo: Equatable {
    let id: CGDirectDisplayID
    let frame: NSRect
    let name: String
    let isBuiltin: Bool
    let storageKey: String
    var deviceKey: String? = nil

    // A matching peer may appear or disappear, changing the preference key while
    // this panel stays connected. Keep the original curve bound to its display ID.
    func isSameDevice(as other: ConnectedScreenInfo?) -> Bool {
        guard let other else { return false }
        return id == other.id && (deviceKey ?? storageKey) == (other.deviceKey ?? other.storageKey)
    }
}

protocol DisplaySystemAdapting {
    func connectedScreens() -> [ConnectedScreenInfo]
    func canChangeNativeBrightness(_ displayID: CGDirectDisplayID) -> Bool
    func getNativeBrightness(_ displayID: CGDirectDisplayID) -> Double?
    @discardableResult
    func setNativeBrightness(_ displayID: CGDirectDisplayID, value: Double) -> Bool
    func prepareExternalDDC(for screens: [ConnectedScreenInfo], externalCount: Int) -> Set<CGDirectDisplayID>
    func probeExternalDDC(for screen: ConnectedScreenInfo, whileValid: () -> Bool) -> (current: UInt16, max: UInt16)?
    func writeExternalDDC(for displayID: CGDirectDisplayID, value: UInt16) -> Bool
    func applyGamma(for displayID: CGDirectDisplayID, brightness: Double) -> Bool
    func ownsGamma(for displayID: CGDirectDisplayID) -> Bool?
    func restoreGamma(for displayID: CGDirectDisplayID) -> Bool
    func discardGamma(for displayID: CGDirectDisplayID)
    func loadSavedBrightness(for storageKey: String) -> Double?
    func saveBrightness(_ value: Double, for storageKey: String)
}

// Only accept a unique best candidate. A matching product name never overrides
// contradictory hardware identifiers.
struct DDCHardwareIdentity {
    let vendor: UInt32
    let model: UInt32
    let serial: UInt32
    let name: String

    func rank(_ other: DDCHardwareIdentity) -> Int {
        if vendor != 0 && other.vendor != 0 && vendor != other.vendor { return 0 }
        if model != 0 && other.model != 0 && model != other.model { return 0 }
        if serial != 0 && other.serial != 0 && serial != other.serial { return 0 }
        if vendor != 0 && model != 0 && vendor == other.vendor && model == other.model {
            return serial != 0 && serial == other.serial ? 3 : 2
        }
        return !name.isEmpty && name == other.name ? 1 : 0
    }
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

    func findAVService(for displayID: CGDirectDisplayID, localizedName: String, externalDisplayCount: Int) -> (id: UInt64, service: CFTypeRef)? {
        guard let avCreateWithServiceFn else { return nil }

        guard CGDisplayIsBuiltin(displayID) == 0 else { return nil }
        let resolution = findFramebufferTag(for: displayID, localizedName: localizedName)
        guard !resolution.ambiguous else { return nil }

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

        let matches = externalServices.filter { item in
            guard let tag = resolution.tag else { return false }
            return item.path.contains("/\(tag):") || item.path.contains("/\(tag)@")
        }
        let candidates = resolution.tag == nil && externalDisplayCount == 1 ? externalServices : matches
        guard candidates.count == 1, let entry = candidates.first else { return nil }
        var id: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(entry.service, &id) == KERN_SUCCESS,
              let service = avCreateWithServiceFn(kCFAllocatorDefault, entry.service)?.takeRetainedValue() else {
            return nil
        }
        return (id, service)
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

    func readDDC(_ avService: CFTypeRef, vcp: UInt8 = DDCCICodec.vcpLuminance, whileValid: () -> Bool) -> (current: UInt16, max: UInt16)? {
        guard let avReadI2CFn else { return nil }
        let send = DDCCICodec.makeReadPacket(vcp: vcp)
        for attempt in 0..<3 {
            guard whileValid() else { return nil }
            if attempt > 0 { usleep(30_000) }
            guard whileValid() else { return nil }
            guard performWriteCycles(avService, packet: send) else { continue }
            usleep(45_000)
            guard whileValid() else { return nil }
            var reply = [UInt8](repeating: 0, count: 11)
            let rrc = reply.withUnsafeMutableBytes { raw -> IOReturn in
                guard let base = raw.baseAddress else { return kIOReturnBadArgument }
                return avReadI2CFn(avService, DDCCICodec.slaveAddress, 0x00, base, UInt32(raw.count))
            }
            if rrc == KERN_SUCCESS, let parsed = DDCCICodec.parseReadReply(reply, expectedVCP: vcp) {
                return parsed
            }
        }
        return nil
    }

    func writeDDC(_ avService: CFTypeRef, vcp: UInt8 = DDCCICodec.vcpLuminance, value: UInt16) -> Bool {
        performWriteCycles(avService, packet: DDCCICodec.makeWritePacket(vcp: vcp, value: value))
    }

    private func findFramebufferTag(for displayID: CGDirectDisplayID, localizedName: String) -> (tag: String?, ambiguous: Bool) {
        let target = DDCHardwareIdentity(vendor: CGDisplayVendorNumber(displayID),
                                         model: CGDisplayModelNumber(displayID),
                                         serial: CGDisplaySerialNumber(displayID), name: localizedName)
        var bestRank = 0
        var bestTags: [String?] = []
        var conflict = false
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOMobileFramebuffer"), &iterator) == KERN_SUCCESS else {
            return (nil, false)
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

            let rank = target.rank(DDCHardwareIdentity(vendor: mfg, model: pid, serial: ser, name: name))
            guard rank > 0 else {
                if (!name.isEmpty && name == localizedName) || (mfg == target.vendor && pid == target.model) {
                    conflict = true
                }
                continue
            }
            guard rank >= bestRank else { continue }
            if rank > bestRank {
                bestRank = rank
                bestTags.removeAll()
            }
            var tag: String?
            var pathBuf = [CChar](repeating: 0, count: 512)
            if IORegistryEntryGetPath(service, kIOServicePlane, &pathBuf) == KERN_SUCCESS {
                let path = String(cString: pathBuf)
                if let component = path.split(separator: "/").first(where: { $0.hasPrefix("disp") }) {
                    tag = String(component.prefix { $0 != "@" && $0 != ":" })
                }
            }
            bestTags.append(tag)
        }
        if bestTags.count == 1 && (!conflict || bestRank == 3) { return (bestTags[0], false) }
        return (nil, !bestTags.isEmpty || conflict)
    }
}

final class SystemDisplayAdapter: DisplaySystemAdapting {
    private let bridge = DisplaySystemBridge()
    // Access AV services only on the controller's serial DDC queue.
    private var gammaChanges: [CGDirectDisplayID: (original: GammaTable, applied: GammaTable)] = [:]
    private var avServices: [CGDirectDisplayID: CFTypeRef] = [:]
    private let defaults = UserDefaults.standard
    private let defaultsPrefix = "displayBrightness."

    func connectedScreens() -> [ConnectedScreenInfo] {
        let screens = NSScreen.screens
        var rawInfos: [(id: CGDirectDisplayID, frame: NSRect, name: String, isBuiltin: Bool, baseKey: String, serial: UInt32)] = []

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
            rawInfos.append((id: id, frame: screen.frame, name: name, isBuiltin: isBuiltin, baseKey: baseKey, serial: serial))
        }

        let keyCounts = Dictionary(grouping: rawInfos, by: \.baseKey).mapValues(\.count)
        return rawInfos.map { info in
            // An anonymous display keeps its own key even when its identical peer leaves.
            let separate = info.serial == 0 || (keyCounts[info.baseKey] ?? 0) > 1
            let uniqueKey = separate ? "\(info.baseKey)-\(info.id)" : info.baseKey
            if separate && keyCounts[info.baseKey] == 1,
               defaults.object(forKey: defaultsPrefix + uniqueKey) == nil,
               let legacy = loadSavedBrightness(for: info.baseKey) {
                saveBrightness(legacy, for: uniqueKey)
            }
            return ConnectedScreenInfo(
                id: info.id,
                frame: info.frame,
                name: info.name,
                isBuiltin: info.isBuiltin,
                storageKey: uniqueKey, deviceKey: info.baseKey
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

    func prepareExternalDDC(for screens: [ConnectedScreenInfo], externalCount: Int) -> Set<CGDirectDisplayID> {
        avServices.removeAll()
        var candidates: [CGDirectDisplayID: (id: UInt64, service: CFTypeRef)] = [:]
        for screen in screens where !screen.isBuiltin {
            candidates[screen.id] = bridge.findAVService(for: screen.id, localizedName: screen.name,
                                                       externalDisplayCount: externalCount)
        }
        let counts = Dictionary(grouping: candidates.values, by: { $0.id })
        for (id, candidate) in candidates where counts[candidate.id]?.count == 1 {
            avServices[id] = candidate.service
        }
        return Set(screens.map(\.id)).subtracting(avServices.keys)
    }

    func probeExternalDDC(for screen: ConnectedScreenInfo, whileValid: () -> Bool) -> (current: UInt16, max: UInt16)? {
        guard !screen.isBuiltin, let service = avServices[screen.id] else { return nil }
        return bridge.readDDC(service, whileValid: whileValid)
    }

    func writeExternalDDC(for displayID: CGDirectDisplayID, value: UInt16) -> Bool {
        guard let service = avServices[displayID], CGDisplayIsOnline(displayID) != 0,
              CGDisplayIsBuiltin(displayID) == 0 else { return false }
        return bridge.writeDDC(service, value: value)
    }

    private struct GammaTable {
        let r: [CGGammaValue]
        let g: [CGGammaValue]
        let b: [CGGammaValue]

        static func read(_ id: CGDirectDisplayID) -> GammaTable? {
            let capacity = CGDisplayGammaTableCapacity(id)
            guard capacity > 0 else { return nil }
            var r = [CGGammaValue](repeating: 0, count: Int(capacity))
            var g = r, b = r
            var count: UInt32 = 0
            guard CGGetDisplayTransferByTable(id, capacity, &r, &g, &b, &count) == .success,
                  count > 0, count <= capacity else { return nil }
            if count < capacity {
                r.removeLast(Int(capacity - count))
                g.removeLast(Int(capacity - count))
                b.removeLast(Int(capacity - count))
            }
            return GammaTable(r: r, g: g, b: b)
        }

        func scaled(by amount: CGGammaValue) -> GammaTable {
            GammaTable(r: r.map { $0 * amount }, g: g.map { $0 * amount }, b: b.map { $0 * amount })
        }

        func matches(_ table: GammaTable, tolerance: CGGammaValue = 0.001) -> Bool {
            func same(_ lhs: [CGGammaValue], _ rhs: [CGGammaValue]) -> Bool {
                lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { abs($0.0 - $0.1) <= tolerance }
            }
            return same(r, table.r) && same(g, table.g) && same(b, table.b)
        }

        func write(_ id: CGDirectDisplayID) -> Bool {
            CGSetDisplayTransferByTable(id, UInt32(r.count), r, g, b) == .success
        }
    }

    func applyGamma(for displayID: CGDirectDisplayID, brightness: Double) -> Bool {
        if brightness >= 1 { return restoreGamma(for: displayID) }
        guard let live = GammaTable.read(displayID) else { return false }
        let previous = gammaChanges[displayID]
        let base: GammaTable
        if let previous, previous.applied.matches(live) {
            base = previous.original
        } else {
            gammaChanges.removeValue(forKey: displayID)
            base = live
        }
        let target = base.scaled(by: DisplayBrightnessMath.gammaTableMax(for: brightness))
        guard target.write(displayID) else { return false }
        gammaChanges[displayID] = (base, target)
        if let actual = GammaTable.read(displayID), target.matches(actual, tolerance: 1.0 / 255.0) {
            gammaChanges[displayID] = (base, actual)
        }
        return true
    }

    func restoreGamma(for displayID: CGDirectDisplayID) -> Bool {
        guard let change = gammaChanges[displayID] else { return true }
        guard let live = GammaTable.read(displayID) else { return false }
        // A new system profile or an adjustment by another utility takes priority.
        if change.applied.matches(live), !change.original.write(displayID) { return false }
        gammaChanges.removeValue(forKey: displayID)
        return true
    }

    func ownsGamma(for displayID: CGDirectDisplayID) -> Bool? {
        guard let change = gammaChanges[displayID] else { return false }
        guard let live = GammaTable.read(displayID) else { return nil }
        return change.applied.matches(live)
    }

    func discardGamma(for displayID: CGDirectDisplayID) {
        gammaChanges.removeValue(forKey: displayID)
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
    // Cancellation and revision checks cross queues. All other mutable state,
    // including AppKit and the current user intent, stays on main.
    private final class Connection {
        let screen: ConnectedScreenInfo
        private let lock = NSLock()
        private var cancelled = false
        var isCurrent: Bool { isValid() }
        func isValid(revision expected: UInt64? = nil) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return !cancelled && (expected == nil || expected == revision)
        }
        var probing = false
        var unresolved = false
        var pending: Double?
        var relativeSteps: Int?
        var confirmed: Double
        private(set) var revision: UInt64 = 0
        func advanceRevision() {
            lock.lock()
            revision &+= 1
            lock.unlock()
        }
        var returnedRange = false
        var retriedRange = false
        var pendingGammaSave: Double?
        var lastPassiveRead = -Double.infinity
        var lastRead = -Double.infinity
        var lastWrite = -Double.infinity
        var failures = 0
        var writing = false
        var flush: DispatchWorkItem?
        var verification: DispatchWorkItem?
        var lastError = -Double.infinity
        var lastKeyboardRequest = false

        init(_ screen: ConnectedScreenInfo, confirmed: Double) {
            self.screen = screen
            self.confirmed = confirmed
        }

        func cancel() {
            lock.lock()
            cancelled = true
            lock.unlock()
            flush?.cancel()
            verification?.cancel()
        }
    }

    private let adapter: DisplaySystemAdapting
    private let ddcQueue = DispatchQueue(label: "com.local.nativebrightness.ddc", qos: .userInitiated)
    private(set) var displays: [DisplayBrightnessItem] = []
    private var screens: [ConnectedScreenInfo] = []
    private var connections: [CGDirectDisplayID: Connection] = [:]
    private var gammaIDs: Set<CGDirectDisplayID> = []
    private var keyRoutes: [Bool: (route: BrightnessKeyDisposition, connection: Connection?)] = [:]
    private var screenObserver: NSObjectProtocol?
    private var discoveryTimer: Timer?
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var onDisplaysChanged: (([DisplayBrightnessItem]) -> Void)?
    var onExternalKeyAdjusted: ((DisplayBrightnessItem) -> Void)?
    var onError: ((String, String) -> Void)?
    var onTopologyChanged: (() -> Void)?

    init(adapter: DisplaySystemAdapting = SystemDisplayAdapter()) {
        self.adapter = adapter
    }

    deinit {
        discoveryTimer?.invalidate()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        for connection in connections.values { connection.cancel() }
    }

    func start() {
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil, queue: .main
            ) { [weak self] _ in self?.refreshDisplays(coalescingDiscovery: true) }
        }
        refreshDisplays()
    }

    private func index(_ connection: Connection) -> Int? {
        let id = connection.screen.id
        guard connections[id] === connection else { return nil }
        return displays.firstIndex { $0.id == id }
    }

    private func report(_ connection: Connection, _ message: String) {
        guard now - connection.lastError >= 2 else { return }
        connection.lastError = now
        onError?("无法确认\(connection.screen.name)的亮度", message)
    }

    func refreshDisplays() { refreshDisplays(coalescingDiscovery: false) }

    func screensDidWake() { refreshDisplays(coalescingDiscovery: true) }

    private func refreshDisplays(coalescingDiscovery: Bool) {
        let next = adapter.connectedScreens()
        let topologyChanged = next != screens
        // Geometry and disconnection are processed at once for input routing and
        // cleaning overlays. Only expensive service scans wait for the burst to end.
        if coalescingDiscovery && !topologyChanged && discoveryTimer != nil { return }
        discoveryTimer?.invalidate()
        discoveryTimer = nil
        screens = next
        let previous = connections
        let oldItems = Dictionary(uniqueKeysWithValues: displays.map { ($0.id, $0) })
        for connection in previous.values {
            saveGammaIfNeeded(connection)
            connection.cancel()
        }
        connections.removeAll()
        for id in gammaIDs where !next.contains(where: { $0.isSameDevice(as: previous[id]?.screen) }) {
            // Never apply a detached display's curve to a new owner of its ID.
            adapter.discardGamma(for: id)
            gammaIDs.remove(id)
        }

        var items: [DisplayBrightnessItem] = []
        var external: [Connection] = []
        for screen in next {
            let id = screen.id
            let sameDevice = screen.isSameDevice(as: previous[id]?.screen)
            let old = sameDevice ? oldItems[id] : nil
            var native = screen.isBuiltin || adapter.canChangeNativeBrightness(id)
            if !screen.isBuiltin && native && !releaseGamma(id) { native = false }
            let confirmed: Double
            if native {
                confirmed = adapter.getNativeBrightness(id) ?? old?.brightness ?? 1
            } else {
                confirmed = (sameDevice ? previous[id]?.confirmed : nil)
                    ?? adapter.loadSavedBrightness(for: screen.storageKey) ?? 1
            }
            let connection = Connection(screen, confirmed: confirmed)
            connections[id] = connection
            if !native && !screen.isBuiltin {
                connection.probing = true
                external.append(connection)
                if sameDevice, let prior = previous[id] {
                    connection.pending = prior.pending
                    if prior.pending != nil { connection.advanceRevision() }
                    connection.relativeSteps = prior.relativeSteps
                    connection.lastKeyboardRequest = prior.lastKeyboardRequest
                }
            }
            let continuing = !native && old?.mode != .native && old != nil
            items.append(DisplayBrightnessItem(
                id: id, storageKey: screen.storageKey, name: screen.name, isBuiltin: screen.isBuiltin,
                mode: native ? .native : (old?.mode == .gamma ? .gamma : .ddc),
                brightness: connection.pending ?? confirmed, maxDDC: native ? 100 : (continuing ? old?.maxDDC ?? 0 : 0),
                modeReason: native ? nil : (continuing ? old?.modeReason : "正在检测显示器调光方式")
            ))
        }
        let previouslyExternal = displays.contains { $0.mode != .native }
        if displays != items {
            displays = items
            onDisplaysChanged?(items)
        }
        if topologyChanged { onTopologyChanged?() }
        guard !external.isEmpty || previouslyExternal else { return }
        let externalCount = next.filter { !$0.isBuiltin }.count
        if coalescingDiscovery && !external.isEmpty {
            let targets = external
            let timer = Timer(timeInterval: 0.08, repeats: false) { [weak self] _ in
                self?.discoveryTimer = nil
                self?.discover(targets, externalCount: externalCount)
            }
            discoveryTimer = timer
            RunLoop.main.add(timer, forMode: .common)
        } else {
            discover(external, externalCount: externalCount)
        }
    }

    private func discover(_ targets: [Connection], externalCount: Int) {
        ddcQueue.async { [weak self] in
            guard let self, targets.allSatisfy({ $0.isCurrent }) else { return }
            let unresolved = self.adapter.prepareExternalDDC(for: targets.map(\.screen), externalCount: externalCount)
            for target in targets where target.isCurrent {
                let missing = unresolved.contains(target.screen.id)
                let result = missing ? nil : self.adapter.probeExternalDDC(for: target.screen, whileValid: { target.isCurrent })
                guard target.isCurrent else { continue }
                DispatchQueue.main.async { [weak self] in
                    self?.finishProbe(target, result: result, unresolved: missing)
                }
            }
        }
    }

    // Panel refreshes respect the last failed probe. An explicit rescan or wake
    // always establishes a new mapping and reads the current hardware range.
    func refreshExternalBrightnesses() {
        let instant = now
        for item in displays where !item.isBuiltin && item.mode != .native {
            guard let link = connections[item.id], instant - link.lastPassiveRead > 0.5,
                  link.pending == nil, !link.probing, link.verification == nil else { continue }
            link.lastPassiveRead = instant
            if link.unresolved || (item.mode == .gamma && (link.failures >= 3 || instant - link.lastRead < 15)) {
                relinquishChangedGamma(link)
                continue
            }
            guard instant - link.lastRead > 0.5 else { continue }
            probe(link)
        }
    }

    // Never overwrite a newer calibration in response to a passive panel refresh.
    private func relinquishChangedGamma(_ link: Connection) {
        let id = link.screen.id
        guard gammaIDs.contains(id), adapter.ownsGamma(for: id) == false, let idx = index(link) else { return }
        adapter.discardGamma(for: id)
        gammaIDs.remove(id)
        link.confirmed = 1
        displays[idx].brightness = 1
        adapter.saveBrightness(1, for: link.screen.storageKey)
        onDisplaysChanged?(displays)
    }

    private func probe(_ link: Connection) {
        link.probing = true
        ddcQueue.async { [weak self] in
            guard let self, link.isCurrent else { return }
            let result = self.adapter.probeExternalDDC(for: link.screen, whileValid: { link.isCurrent })
            guard link.isCurrent else { return }
            DispatchQueue.main.async { [weak self] in
                self?.finishProbe(link, result: result, unresolved: false)
            }
        }
    }

    private func finishProbe(_ link: Connection, result: (current: UInt16, max: UInt16)?, unresolved: Bool) {
        guard let idx = index(link) else { return }
        let previousItem = displays[idx]
        link.probing = false
        link.unresolved = unresolved
        link.lastRead = now
        link.lastPassiveRead = link.lastRead
        let id = link.screen.id
        if let result, result.max > 0 {
            guard releaseGamma(id) else {
                displays[idx].mode = .gamma
                displays[idx].modeReason = "原颜色曲线尚未恢复，暂用软件调光"
                link.pending = nil
                link.relativeSteps = nil
                displays[idx].brightness = link.confirmed
                onDisplaysChanged?(displays)
                report(link, "无法恢复原颜色曲线，已保留软件调光。")
                return
            }
            if displays[idx].mode != .ddc { link.failures = 0 }
            displays[idx].mode = .ddc
            displays[idx].modeReason = nil
            displays[idx].maxDDC = result.max
            link.returnedRange = true
            link.confirmed = DDCCICodec.ddcToNormalized(current: result.current, maxValue: result.max)
            if let steps = link.relativeSteps {
                link.pending = DisplayBrightnessMath.clamp(link.confirmed + Double(steps) * DisplayBrightnessMath.fineStep)
                link.relativeSteps = nil
            }
            displays[idx].brightness = link.pending ?? link.confirmed
            if link.pending != nil { queueWrite(link) }
        } else if displays[idx].mode == .ddc && link.returnedRange {
            // A transient OSD read failure does not invalidate a working channel.
            link.lastRead = -Double.infinity
            if link.relativeSteps != nil {
                // Without a fresh base a small relative step can become a large jump.
                link.relativeSteps = nil
                link.pending = nil
                displays[idx].brightness = link.confirmed
                onExternalKeyAdjusted?(displays[idx])
                report(link, "未能读取显示器当前亮度，已跳过本次微调。")
            } else if link.pending != nil {
                queueWrite(link)
            }
        } else if displays[idx].mode == .gamma && link.pending == nil && gammaIDs.contains(id) {
            displays[idx].modeReason = unresolved ? "无法唯一对应硬件通道，已使用软件调光" : "未读到硬件亮度，已使用软件调光"
            relinquishChangedGamma(link)
        } else {
            let reason = unresolved ? "无法唯一对应硬件通道，已使用软件调光" : "未读到硬件亮度，已使用软件调光"
            let saved = adapter.loadSavedBrightness(for: link.screen.storageKey) ?? 1
            let value = link.pending ?? (displays[idx].mode == .gamma ? link.confirmed : saved)
            enterGamma(link, idx: idx, value: value, reason: reason)
        }
        if previousItem != displays[idx] { onDisplaysChanged?(displays) }
        if link.pending != nil && link.lastKeyboardRequest { onExternalKeyAdjusted?(displays[idx]) }
    }

    func syncNativeBrightnesses() {
        var changed = false
        for idx in displays.indices where displays[idx].mode == .native {
            let id = displays[idx].id
            if let live = adapter.getNativeBrightness(id) {
                connections[id]?.confirmed = live
                if abs(live - displays[idx].brightness) > 0.002 {
                    displays[idx].brightness = live
                    changed = true
                }
            }
        }
        if changed { onDisplaysChanged?(displays) }
    }

    func setBrightness(for displayID: CGDirectDisplayID, value: Double, fromKeyboard: Bool = false) {
        guard value.isFinite, let link = connections[displayID], let idx = index(link) else { return }
        let clamped = DisplayBrightnessMath.clamp(value)
        // Drag/scroll events can repeat the same endpoint hundreds of times.
        // Only suppress duplicates during the request itself, never a fresh probe.
        if !fromKeyboard && !link.probing && displays[idx].brightness == clamped &&
            (link.pending == clamped || link.verification != nil) { return }
        if !fromKeyboard && !link.probing && displays[idx].mode == .gamma && clamped == 1 &&
            link.pending == nil && link.confirmed == 1 && !gammaIDs.contains(displayID) { return }
        link.advanceRevision()
        link.retriedRange = false
        link.lastKeyboardRequest = fromKeyboard
        link.verification?.cancel()
        link.verification = nil
        if !fromKeyboard { link.relativeSteps = nil }
        displays[idx].brightness = clamped

        let publish = { [weak self] in
            guard let self, let index = self.index(link) else { return }
            self.onDisplaysChanged?(self.displays)
            if fromKeyboard { self.onExternalKeyAdjusted?(self.displays[index]) }
        }
        if link.probing {
            link.pending = clamped
        } else {
            switch displays[idx].mode {
            case .native:
                if !adapter.setNativeBrightness(displayID, value: clamped) {
                    link.confirmed = adapter.getNativeBrightness(displayID) ?? link.confirmed
                    displays[idx].brightness = link.confirmed
                    report(link, "系统未能调整亮度，已回到上次读取的数值。")
                }
                scheduleNativeSync(link, requested: clamped)
            case .gamma:
                queueGamma(link, idx: idx, value: clamped, fromKeyboard: fromKeyboard)
            case .ddc:
                link.pending = clamped
                queueWrite(link)
            }
        }
        if fromKeyboard { DispatchQueue.main.async(execute: publish) } else { publish() }
    }

    func resetBrightnessKeys() { keyRoutes.removeAll() }

    func handleBrightnessKey(isUp: Bool, isKeyDown: Bool = true, mouseLocation: NSPoint) -> BrightnessKeyDisposition {
        let route: BrightnessKeyDisposition
        if let saved = keyRoutes[isUp] {
            route = saved.route
            if let original = saved.connection, !original.isCurrent {
                if !isKeyDown { keyRoutes.removeValue(forKey: isUp) }
                return route
            }
        } else {
            let target = DisplayBrightnessMath.targetDisplayID(
                at: mouseLocation, screens: screens.map { ($0.id, $0.frame) },
                fallbackID: displays.first(where: { $0.isBuiltin })?.id ?? displays.first?.id
            )
            if let item = displays.first(where: { $0.id == target }), item.mode != .native {
                route = .consumedByExternalDisplay(item: item)
            } else {
                route = .passToSystemWithFineModifiers(displayID: target ?? CGMainDisplayID())
            }
        }
        guard isKeyDown else {
            keyRoutes.removeValue(forKey: isUp)
            return route
        }
        switch route {
        case .passToSystemWithFineModifiers(let id):
            keyRoutes[isUp] = (route, connections[id])
            if let link = connections[id] { scheduleNativeSync(link) }
            return route
        case .consumedByExternalDisplay(let original):
            guard let link = connections[original.id], let idx = index(link),
                  original.storageKey == link.screen.storageKey, displays[idx].mode != .native else { return route }
            if displays[idx].mode == .ddc && !link.writing && link.pending == nil &&
                link.verification == nil && !link.probing && now - link.lastRead > 2 {
                probe(link)
            }
            if link.probing && (link.relativeSteps != nil || link.pending == nil) {
                link.relativeSteps = (link.relativeSteps ?? 0) + (isUp ? 1 : -1)
            }
            let next = DisplayBrightnessMath.stepped(displays[idx].brightness, isUp: isUp)
            setBrightness(for: original.id, value: next, fromKeyboard: true)
            let result = BrightnessKeyDisposition.consumedByExternalDisplay(item: displays[idx])
            keyRoutes[isUp] = (result, link)
            return result
        }
    }

    @discardableResult
    private func releaseGamma(_ id: CGDirectDisplayID) -> Bool {
        guard gammaIDs.contains(id) else { return true }
        guard adapter.restoreGamma(for: id) else { return false }
        gammaIDs.remove(id)
        return true
    }

    func restoreAllGammaIfNeeded() {
        for link in connections.values {
            saveGammaIfNeeded(link)
            if displays.contains(where: { $0.id == link.screen.id && $0.mode == .gamma }) {
                link.flush?.cancel()
                link.flush = nil
                link.pending = nil
                link.verification?.cancel()
                link.verification = nil
            }
        }
        for id in gammaIDs where !releaseGamma(id) {
            NSLog("屏幕助手未能恢复显示器 %u 的原始颜色曲线", id)
        }
    }

    private func enterGamma(_ link: Connection, idx: Int, value: Double, reason: String) {
        if displays[idx].mode != .gamma { link.confirmed = 1 }
        displays[idx].mode = .gamma
        displays[idx].maxDDC = 0
        displays[idx].modeReason = reason
        link.pending = nil
        link.relativeSteps = nil
        applyGamma(link, idx: idx, value: value)
    }

    private func saveGammaIfNeeded(_ link: Connection) {
        guard let value = link.pendingGammaSave else { return }
        link.pendingGammaSave = nil
        adapter.saveBrightness(value, for: link.screen.storageKey)
    }

    // Preserve immediate slider feedback and a trailing write, with at most one
    // pending table conversion per display during a fast drag.
    private func queueGamma(_ link: Connection, idx: Int, value: Double, fromKeyboard: Bool) {
        let delay = max(0, 1.0 / 60.0 - (now - link.lastWrite))
        if !fromKeyboard && (delay == 0 || value == 1) {
            link.flush?.cancel()
            link.flush = nil
            link.pending = nil
            applyGamma(link, idx: idx, value: value)
            return
        }
        link.pending = value
        guard link.flush == nil else { return }
        let work = DispatchWorkItem { [weak self, weak link] in
            guard let self, let link, let row = self.index(link) else { return }
            link.flush = nil
            guard self.displays[row].mode == .gamma, let goal = link.pending else { return }
            link.pending = nil
            self.applyGamma(link, idx: row, value: goal)
            if self.displays[row].brightness != goal {
                self.onDisplaysChanged?(self.displays)
                if link.lastKeyboardRequest { self.onExternalKeyAdjusted?(self.displays[row]) }
            }
        }
        link.flush = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func applyGamma(_ link: Connection, idx: Int, value: Double) {
        let id = link.screen.id
        link.lastWrite = now
        let ok = value >= 1 ? releaseGamma(id) : adapter.applyGamma(for: id, brightness: value)
        if ok {
            if value < 1 { gammaIDs.insert(id) }
            link.confirmed = value
            if link.revision != 0 { link.pendingGammaSave = value }
            if value < 1 && link.revision != 0 {
                let revision = link.revision
                let work = DispatchWorkItem { [weak self, weak link] in
                    guard let self, let link, self.index(link) != nil, revision == link.revision else { return }
                    link.verification = nil
                    self.relinquishChangedGamma(link)
                    if !self.gammaIDs.contains(id) {
                        link.pendingGammaSave = nil
                        self.report(link, "系统颜色曲线已有变化，已停止软件调暗。")
                    } else {
                        self.saveGammaIfNeeded(link)
                    }
                }
                link.verification = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
            } else {
                saveGammaIfNeeded(link)
            }
        } else {
            saveGammaIfNeeded(link)
            report(link, "系统未能应用软件调光，已保留上次确认的亮度。")
        }
        displays[idx].brightness = link.confirmed
    }

    private func scheduleNativeSync(_ link: Connection, requested: Double? = nil) {
        link.verification?.cancel()
        let work = DispatchWorkItem { [weak self, weak link] in
            guard let self, let link, let idx = self.index(link) else { return }
            link.verification = nil
            guard let live = self.adapter.getNativeBrightness(link.screen.id) else {
                if requested != nil {
                    self.displays[idx].brightness = link.confirmed
                    self.onDisplaysChanged?(self.displays)
                    self.report(link, "未能回读屏幕亮度，已显示上次确认的数值。")
                }
                return
            }
            link.confirmed = live
            if abs(live - self.displays[idx].brightness) > 0.002 {
                self.displays[idx].brightness = live
                self.onDisplaysChanged?(self.displays)
            }
        }
        link.verification = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(120), execute: work)
    }

    private func queueWrite(_ link: Connection) {
        guard !link.probing, !link.writing, link.flush == nil else { return }
        let work = DispatchWorkItem { [weak self, weak link] in
            guard let self, let link, let idx = self.index(link) else { return }
            link.flush = nil
            guard let target = link.pending, self.displays[idx].mode == .ddc,
                  self.displays[idx].maxDDC > 0 else { return }
            let range = self.displays[idx].maxDDC
            let raw = DDCCICodec.normalizedToDDC(target, maxValue: range)
            let revision = link.revision
            link.writing = true
            link.lastWrite = self.now
            self.ddcQueue.async { [weak self] in
                guard let self, link.isCurrent else { return }
                let success = self.adapter.writeExternalDDC(for: link.screen.id, value: raw)
                DispatchQueue.main.async { [weak self] in
                    self?.finishWrite(link, revision: revision, target: target, range: range, success: success)
                }
            }
        }
        link.flush = work
        let delay = max(0, 0.045 - (now - link.lastWrite))
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func finishWrite(_ link: Connection, revision: UInt64, target: Double, range: UInt16, success: Bool) {
        guard let idx = index(link) else { return }
        link.writing = false
        link.failures = success ? 0 : link.failures + 1
        if link.failures >= 3 {
            enterGamma(link, idx: idx, value: link.pending ?? link.confirmed, reason: "硬件写入连续失败，已使用软件调光")
            onDisplaysChanged?(displays)
            return
        }
        guard link.revision == revision else {
            queueWrite(link)
            return
        }
        link.pending = nil
        let work = DispatchWorkItem { [weak self, weak link] in
            guard let self, let link, link.isCurrent, link.revision == revision else { return }
            self.ddcQueue.async { [weak self] in
                guard let self, link.isValid(revision: revision) else { return }
                let read = self.adapter.probeExternalDDC(for: link.screen, whileValid: { link.isValid(revision: revision) })
                guard link.isValid(revision: revision) else { return }
                DispatchQueue.main.async { [weak self] in
                    guard let self, let idx = self.index(link), link.revision == revision else { return }
                    link.verification = nil
                    let previous = self.displays[idx]
                    var confirmed = false
                    if let read, read.max > 0 {
                        link.lastRead = self.now
                        link.confirmed = DDCCICodec.ddcToNormalized(current: read.current, maxValue: read.max)
                        self.displays[idx].maxDDC = read.max
                        let expected = DDCCICodec.normalizedToDDC(target, maxValue: read.max)
                        confirmed = abs(Int(read.current) - Int(expected)) <= 1
                        if success && read.max != range && !confirmed && !link.retriedRange {
                            // Reconvert the latest ratio once if the monitor changed range mid-write.
                            link.retriedRange = true
                            link.pending = target
                            self.queueWrite(link)
                            return
                        }
                    }
                    self.displays[idx].brightness = link.confirmed
                    if previous != self.displays[idx] { self.onDisplaysChanged?(self.displays) }
                    if success && !confirmed {
                        self.report(link, "未能确认请求的亮度，已显示最近一次读取的数值。")
                        if link.lastKeyboardRequest { self.onExternalKeyAdjusted?(self.displays[idx]) }
                    }
                }
            }
        }
        link.verification = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (success ? 0.20 : 0.03), execute: work)
        if !success {
            displays[idx].brightness = link.confirmed
            onDisplaysChanged?(displays)
            if link.lastKeyboardRequest { onExternalKeyAdjusted?(displays[idx]) }
            report(link, "硬件写入失败，正在重新读取显示器亮度。")
        }
    }
}
