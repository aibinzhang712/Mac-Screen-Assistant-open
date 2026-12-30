import Cocoa
import ObjectiveC

enum MenuBarVisibilityMode: Int, Equatable, CaseIterable {
    case alwaysHidden = 0
    case desktopOnly = 1
    case fullScreenOnly = 2
    case alwaysShown = 3

    var hidesOnDesktop: Bool {
        self == .alwaysHidden || self == .desktopOnly
    }

    var hidesInFullScreen: Bool {
        self == .alwaysHidden || self == .fullScreenOnly
    }

    init(hidesOnDesktop: Bool, hidesInFullScreen: Bool) {
        switch (hidesOnDesktop, hidesInFullScreen) {
        case (true, true): self = .alwaysHidden
        case (true, false): self = .desktopOnly
        case (false, true): self = .fullScreenOnly
        case (false, false): self = .alwaysShown
        }
    }
}

struct DisplayFeatureStatus: Equatable {
    let supported: Bool
    let available: Bool
    let enabled: Bool

    var canToggle: Bool {
        supported && available
    }

    static let unsupported = DisplayFeatureStatus(supported: false, available: false, enabled: false)
}

struct KeyboardBacklightStatus: Equatable {
    let supported: Bool
    let brightness: Double
    let autoBrightnessSupported: Bool
    let autoBrightnessEnabled: Bool
    let isSaturated: Bool

    init(
        supported: Bool,
        brightness: Double,
        autoBrightnessSupported: Bool,
        autoBrightnessEnabled: Bool,
        isSaturated: Bool = false
    ) {
        self.supported = supported
        self.brightness = brightness
        self.autoBrightnessSupported = autoBrightnessSupported
        self.autoBrightnessEnabled = autoBrightnessEnabled
        self.isSaturated = isSaturated
    }

    static let unsupported = KeyboardBacklightStatus(
        supported: false,
        brightness: 0,
        autoBrightnessSupported: false,
        autoBrightnessEnabled: false,
        isSaturated: false
    )
}

struct DisplayFeaturesState: Equatable {
    var autoBrightness: DisplayFeatureStatus
    var trueTone: DisplayFeatureStatus
    var nightShift: DisplayFeatureStatus
    var displayMirror: DisplayFeatureStatus
    var menuBarVisibility: MenuBarVisibilityMode
    var keyboardBacklight: KeyboardBacklightStatus
    var autoBrightnessDisplayKey: String?
    var displayMirrorSummary = ""

    static let initial = DisplayFeaturesState(
        autoBrightness: .unsupported,
        trueTone: .unsupported,
        nightShift: .unsupported,
        displayMirror: DisplayFeatureStatus(supported: true, available: false, enabled: false),
        menuBarVisibility: .alwaysShown,
        keyboardBacklight: .unsupported
    )
}

protocol DisplayFeaturesAdapting: AnyObject {
    var onKeyboardBacklightChanged: (() -> Void)? { get set }
    var onMenuBarVisibilityChanged: (() -> Void)? { get set }
    func displayStatuses() -> (auto: DisplayFeatureStatus, mirror: DisplayFeatureStatus)
    var autoBrightnessDisplayKey: String? { get }
    var displayMirrorSummary: String { get }
    var mirrorError: String? { get }
    func setAutoBrightness(_ enabled: Bool, matching key: String?) -> Bool
    func trueToneStatus() -> DisplayFeatureStatus
    func setTrueTone(_ enabled: Bool) -> Bool
    func nightShiftStatus() -> DisplayFeatureStatus
    func setNightShift(_ enabled: Bool) -> Bool
    func setDisplayMirror(_ enabled: Bool) -> Bool
    func menuBarVisibilityMode() -> MenuBarVisibilityMode
    func setMenuBarVisibilityMode(_ mode: MenuBarVisibilityMode) -> Bool
    func keyboardBacklightStatus() -> KeyboardBacklightStatus
    func setKeyboardBrightness(_ value: Double) -> Bool
    func setKeyboardAutoBrightness(_ enabled: Bool) -> Bool
    func sleepDisplays(completion: @escaping (Bool) -> Void)
    func setKeyboardAutoBrightness(_ enabled: Bool, completion: @escaping (Bool) -> Void)
    func cancelPendingKeyboardChange()
}

extension DisplayFeaturesAdapting {
    var autoBrightnessDisplayKey: String? { nil }
    var displayMirrorSummary: String { "" }
    var mirrorError: String? { nil }
    func cancelPendingKeyboardChange() {}
    func setKeyboardAutoBrightness(_ enabled: Bool, completion: @escaping (Bool) -> Void) {
        completion(setKeyboardAutoBrightness(enabled))
    }
}

final class SystemDisplayFeaturesAdapter: DisplayFeaturesAdapting {
    private struct CBTime {
        var hour: Int32 = 0
        var minute: Int32 = 0
    }

    private struct CBSchedule {
        var fromTime = CBTime()
        var toTime = CBTime()
    }

    private struct CBBlueLightStatusData {
        var active: UInt8 = 0
        var enabled: UInt8 = 0
        var sunSchedulePermitted: UInt8 = 0
        var mode: Int32 = 0
        var schedule = CBSchedule()
        var disableFlags: UInt64 = 0
        var available: UInt8 = 0
    }

    private typealias HasAmbientLightFn = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias GetAmbientLightFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Bool>) -> Int32
    private typealias SetAmbientLightFn = @convention(c) (CGDirectDisplayID, Bool) -> Int32

    private typealias BoolGetter = @convention(c) (AnyObject, Selector) -> ObjCBool
    private typealias BoolSetter = @convention(c) (AnyObject, Selector, ObjCBool) -> ObjCBool
    private typealias BlueLightStatusFn = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer) -> ObjCBool

    private typealias CopyKeyboardIDsFn = @convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>?
    private typealias KeyboardFloatGetter = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias KeyboardFloatSetter = @convention(c) (AnyObject, Selector, Float, UInt64) -> ObjCBool
    private typealias KeyboardBoolGetter = @convention(c) (AnyObject, Selector, UInt64) -> ObjCBool
    private typealias KeyboardBoolSetter = @convention(c) (AnyObject, Selector, ObjCBool, UInt64) -> ObjCBool
    private typealias KeyboardRegisterNotifFn = @convention(c) (AnyObject, Selector, NSArray, UInt64, AnyObject) -> Void
    private typealias KeyboardUnregisterNotifFn = @convention(c) (AnyObject, Selector) -> Void

    private typealias SLSMainConnectionIDFn = @convention(c) () -> UInt32
    private typealias SLSSetMenuBarAutohideFn = @convention(c) (UInt32, Bool) -> Int32

    // Reject forwarding stubs and incompatible ABIs before converting an IMP.
    private enum ABI {
        case bool, object, keyboardID, float, block, void, blueLightPointer

        func accepts(_ encoding: String) -> Bool {
            let raw = String(encoding.drop(while: { "rnNoORV".contains($0) }))
            switch self {
            case .bool: return ["B", "c", "C"].contains(raw)
            case .object: return raw == "@" || raw.hasPrefix("@\"")
            case .keyboardID: return ["Q", "q"].contains(raw)
            case .float: return raw == "f"
            case .block: return raw.hasPrefix("@?")
            case .void: return raw == "v"
            case .blueLightPointer:
                guard raw.hasPrefix("^{"), raw.hasSuffix("}") else { return false }
                // Ignore structure and field names, but require the known field layout.
                let fields = raw.dropFirst().replacingOccurrences(
                    of: #"\{[^={}]*=|\}|"[^"]*""#, with: "", options: .regularExpression
                )
                return fields.range(of: #"^[BcC]{3}[iI]{5}[Qq][BcC]$"#, options: .regularExpression) != nil
            }
        }
    }

    private static func implementation<T>(_ cls: AnyClass, _ sel: Selector, _ result: ABI,
                                          _ arguments: [ABI], as type: T.Type) -> T? {
        guard let method = class_getInstanceMethod(cls, sel),
              method_getNumberOfArguments(method) == UInt32(arguments.count + 2) else { return nil }
        let returnType = method_copyReturnType(method)
        defer { free(returnType) }
        guard result.accepts(String(cString: returnType)) else { return nil }
        for (index, argument) in arguments.enumerated() {
            guard let value = method_copyArgumentType(method, UInt32(index + 2)) else { return nil }
            defer { free(value) }
            guard argument.accepts(String(cString: value)) else { return nil }
        }
        return unsafeBitCast(method_getImplementation(method), to: type)
    }

    private var pendingKeyboardChange: DispatchWorkItem?

    private static let hideMenuBarPrefKey = "_HIHideMenuBar" as CFString
    private static let fullScreenMenuBarVisiblePrefKey = "AppleMenuBarVisibleInFullscreen" as CFString
    private static let controlCenterDomain = "com.apple.controlcenter" as CFString
    private static let autoHideMenuBarOptionPrefKey = "AutoHideMenuBarOption" as CFString
    private static let menuBarHidingChangedNotification = Notification.Name("AppleInterfaceMenuBarHidingChangedNotification")
    private static let fullScreenMenuBarVisibilityChangedNotification = Notification.Name("AppleInterfaceFullScreenMenuBarVisibilityChangedNotification")

    var onKeyboardBacklightChanged: (() -> Void)?
    var onMenuBarVisibilityChanged: (() -> Void)?
    private var keyboardNotificationHandler: (@convention(block) (NSString, AnyObject?) -> Void)?
    private var menuBarHidingObserver: NSObjectProtocol?
    private var fullScreenMenuBarObserver: NSObjectProtocol?

    private let slsMainConnectionID: SLSMainConnectionIDFn?
    private let slsSetMenuBarAutohide: SLSSetMenuBarAutohideFn?

    private let hasALS: HasAmbientLightFn?
    private let getALS: GetAmbientLightFn?
    private let setALS: SetAmbientLightFn?

    private let trueToneClient: NSObject?
    private let trueToneSupportedFn: BoolGetter?
    private let trueToneAvailableFn: BoolGetter?
    private let trueToneEnabledFn: BoolGetter?
    private let trueToneSetEnabledFn: BoolSetter?

    private let blueLightClient: NSObject?
    private let blueLightSupportedFn: BoolGetter?
    private let blueLightStatusFn: BlueLightStatusFn?
    private let blueLightSetEnabledFn: BoolSetter?

    private let keyboardClient: NSObject?
    private let copyKeyboardIDsFn: CopyKeyboardIDsFn?
    private let keyboardBrightnessFn: KeyboardFloatGetter?
    private let keyboardSetBrightnessFn: KeyboardFloatSetter?
    private let keyboardAmbientAvailableFn: KeyboardBoolGetter?
    private let keyboardAutoEnabledFn: KeyboardBoolGetter?
    private let keyboardEnableAutoFn: KeyboardBoolSetter?
    private let keyboardSuppressedFn: KeyboardBoolGetter?
    private let keyboardSaturatedFn: KeyboardBoolGetter?
    private let keyboardRegisterNotifFn: KeyboardRegisterNotifFn?
    private let keyboardUnregisterNotifFn: KeyboardUnregisterNotifFn?

    private let supportedSel = NSSelectorFromString("supported")
    private let availableSel = NSSelectorFromString("available")
    private let enabledSel = NSSelectorFromString("enabled")
    private let setEnabledSel = NSSelectorFromString("setEnabled:")
    private let getBlueLightStatusSel = NSSelectorFromString("getBlueLightStatus:")

    private let copyKeyboardIDsSel = NSSelectorFromString("copyKeyboardBacklightIDs")
    private let brightnessForKeyboardSel = NSSelectorFromString("brightnessForKeyboard:")
    private let setBrightnessForKeyboardSel = NSSelectorFromString("setBrightness:forKeyboard:")
    private let ambientAvailableSel = NSSelectorFromString("isAmbientFeatureAvailableOnKeyboard:")
    private let autoEnabledSel = NSSelectorFromString("isAutoBrightnessEnabledForKeyboard:")
    private let enableAutoSel = NSSelectorFromString("enableAutoBrightness:forKeyboard:")
    private let suppressedSel = NSSelectorFromString("isBacklightSuppressedOnKeyboard:")
    private let saturatedSel = NSSelectorFromString("isBacklightSaturatedOnKeyboard:")
    private let registerNotifSel = NSSelectorFromString("registerNotificationForKeys:keyboardID:block:")
    private let unregisterNotifSel = NSSelectorFromString("unregisterKeyboardNotificationBlock")

    init() {
        if let dsHandle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY) {
            hasALS = dlsym(dsHandle, "DisplayServicesHasAmbientLightCompensation").map { unsafeBitCast($0, to: HasAmbientLightFn.self) }
            getALS = dlsym(dsHandle, "DisplayServicesAmbientLightCompensationEnabled").map { unsafeBitCast($0, to: GetAmbientLightFn.self) }
            setALS = dlsym(dsHandle, "DisplayServicesEnableAmbientLightCompensation").map { unsafeBitCast($0, to: SetAmbientLightFn.self) }
        } else {
            hasALS = nil
            getALS = nil
            setALS = nil
        }

        if dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY) != nil {
            if let cls = NSClassFromString("CBTrueToneClient") as? NSObject.Type {
                trueToneClient = cls.init()
                trueToneSupportedFn = Self.implementation(cls, supportedSel, .bool, [], as: BoolGetter.self)
                trueToneAvailableFn = Self.implementation(cls, availableSel, .bool, [], as: BoolGetter.self)
                trueToneEnabledFn = Self.implementation(cls, enabledSel, .bool, [], as: BoolGetter.self)
                trueToneSetEnabledFn = Self.implementation(cls, setEnabledSel, .bool, [.bool], as: BoolSetter.self)
            } else {
                trueToneClient = nil
                trueToneSupportedFn = nil
                trueToneAvailableFn = nil
                trueToneEnabledFn = nil
                trueToneSetEnabledFn = nil
            }

            if let cls = NSClassFromString("CBBlueLightClient") as? NSObject.Type {
                blueLightClient = cls.init()
                blueLightSupportedFn = Self.implementation(cls, supportedSel, .bool, [], as: BoolGetter.self)
                blueLightStatusFn = Self.implementation(cls, getBlueLightStatusSel, .bool, [.blueLightPointer], as: BlueLightStatusFn.self)
                blueLightSetEnabledFn = Self.implementation(cls, setEnabledSel, .bool, [.bool], as: BoolSetter.self)
            } else {
                blueLightClient = nil
                blueLightSupportedFn = nil
                blueLightStatusFn = nil
                blueLightSetEnabledFn = nil
            }

            if let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type {
                keyboardClient = cls.init()
                copyKeyboardIDsFn = Self.implementation(cls, copyKeyboardIDsSel, .object, [], as: CopyKeyboardIDsFn.self)
                keyboardBrightnessFn = Self.implementation(cls, brightnessForKeyboardSel, .float, [.keyboardID], as: KeyboardFloatGetter.self)
                keyboardSetBrightnessFn = Self.implementation(cls, setBrightnessForKeyboardSel, .bool, [.float, .keyboardID], as: KeyboardFloatSetter.self)
                keyboardAmbientAvailableFn = Self.implementation(cls, ambientAvailableSel, .bool, [.keyboardID], as: KeyboardBoolGetter.self)
                keyboardAutoEnabledFn = Self.implementation(cls, autoEnabledSel, .bool, [.keyboardID], as: KeyboardBoolGetter.self)
                keyboardEnableAutoFn = Self.implementation(cls, enableAutoSel, .bool, [.bool, .keyboardID], as: KeyboardBoolSetter.self)
                keyboardSuppressedFn = Self.implementation(cls, suppressedSel, .bool, [.keyboardID], as: KeyboardBoolGetter.self)
                keyboardSaturatedFn = Self.implementation(cls, saturatedSel, .bool, [.keyboardID], as: KeyboardBoolGetter.self)
                keyboardRegisterNotifFn = Self.implementation(cls, registerNotifSel, .void, [.object, .keyboardID, .block], as: KeyboardRegisterNotifFn.self)
                keyboardUnregisterNotifFn = Self.implementation(cls, unregisterNotifSel, .void, [], as: KeyboardUnregisterNotifFn.self)
            } else {
                keyboardClient = nil
                copyKeyboardIDsFn = nil
                keyboardBrightnessFn = nil
                keyboardSetBrightnessFn = nil
                keyboardAmbientAvailableFn = nil
                keyboardAutoEnabledFn = nil
                keyboardEnableAutoFn = nil
                keyboardSuppressedFn = nil
                keyboardSaturatedFn = nil
                keyboardRegisterNotifFn = nil
                keyboardUnregisterNotifFn = nil
            }
        } else {
            trueToneClient = nil
            trueToneSupportedFn = nil
            trueToneAvailableFn = nil
            trueToneEnabledFn = nil
            trueToneSetEnabledFn = nil
            blueLightClient = nil
            blueLightSupportedFn = nil
            blueLightStatusFn = nil
            blueLightSetEnabledFn = nil
            keyboardClient = nil
            copyKeyboardIDsFn = nil
            keyboardBrightnessFn = nil
            keyboardSetBrightnessFn = nil
            keyboardAmbientAvailableFn = nil
            keyboardAutoEnabledFn = nil
            keyboardEnableAutoFn = nil
            keyboardSuppressedFn = nil
            keyboardSaturatedFn = nil
            keyboardRegisterNotifFn = nil
            keyboardUnregisterNotifFn = nil
        }

        if let skyLightHandle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) {
            let mainSym = dlsym(skyLightHandle, "SLSMainConnectionID") ?? dlsym(skyLightHandle, "CGSMainConnectionID")
            let setSym = dlsym(skyLightHandle, "SLSSetMenuBarAutohideEnabled") ?? dlsym(skyLightHandle, "CGSSetMenuBarAutohideEnabled")
            slsMainConnectionID = mainSym.map { unsafeBitCast($0, to: SLSMainConnectionIDFn.self) }
            slsSetMenuBarAutohide = setSym.map { unsafeBitCast($0, to: SLSSetMenuBarAutohideFn.self) }
        } else {
            slsMainConnectionID = nil
            slsSetMenuBarAutohide = nil
        }

        registerKeyboardNotifications()
        registerMenuBarVisibilityNotifications()
    }

    deinit {
        if keyboardNotificationHandler != nil, let client = keyboardClient, let unregister = keyboardUnregisterNotifFn {
            unregister(client, unregisterNotifSel)
        }
        keyboardNotificationHandler = nil
        if let menuBarHidingObserver {
            DistributedNotificationCenter.default().removeObserver(menuBarHidingObserver)
        }
        if let fullScreenMenuBarObserver {
            DistributedNotificationCenter.default().removeObserver(fullScreenMenuBarObserver)
        }
    }

    private func registerMenuBarVisibilityNotifications() {
        let center = DistributedNotificationCenter.default()
        menuBarHidingObserver = center.addObserver(
            forName: Self.menuBarHidingChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.onMenuBarVisibilityChanged?()
        }
        fullScreenMenuBarObserver = center.addObserver(
            forName: Self.fullScreenMenuBarVisibilityChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.onMenuBarVisibilityChanged?()
        }
    }

    private func registerKeyboardNotifications() {
        guard let client = keyboardClient,
              let register = keyboardRegisterNotifFn, keyboardUnregisterNotifFn != nil,
              let keyID = primaryKeyboardBacklightID() else {
            return
        }
        let keys: NSArray = [
            "KeyboardBacklightBrightness" as NSString,
            "KeyboardBacklightABEnabled" as NSString,
            "KeyboardBacklightSaturated" as NSString,
            "KeyboardBacklightSuppressed" as NSString
        ]
        let handler: @convention(block) (NSString, AnyObject?) -> Void = { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.onKeyboardBacklightChanged?()
            }
        }
        keyboardNotificationHandler = handler
        register(client, registerNotifSel, keys, keyID, unsafeBitCast(handler, to: AnyObject.self))
    }

    private func onlineDisplayIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    // Resolve one sensor and bind each write to the display that was read.
    // Desktop Macs may have only a sensor-equipped external display.
    private func ambientDisplay(in ids: [CGDirectDisplayID]) -> (id: CGDirectDisplayID, key: String)? {
        guard let hasALS, getALS != nil, setALS != nil else { return nil }
        let builtins = ids.filter { CGDisplayIsBuiltin($0) != 0 }
        let candidates = builtins.isEmpty ? ids.filter { CGDisplayIsActive($0) != 0 } : builtins
        let supported = candidates.filter { hasALS($0) }
        guard supported.count == 1, let id = supported.first else { return nil }
        let serial = CGDisplaySerialNumber(id)
        guard !builtins.isEmpty || (serial != 0 && serial != UInt32.max) else { return nil }
        let kind = builtins.isEmpty ? "external" : "builtin"
        return (id, "\(kind)-\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(serial)")
    }

    private(set) var autoBrightnessDisplayKey: String?

    private func primaryKeyboardBacklightID() -> UInt64? {
        guard let client = keyboardClient, let copyFn = copyKeyboardIDsFn else { return nil }
        guard let idsObj = copyFn(client, copyKeyboardIDsSel)?.takeRetainedValue() as? [NSNumber] else {
            return nil
        }
        return idsObj.first?.uint64Value
    }

    func displayStatuses() -> (auto: DisplayFeatureStatus, mirror: DisplayFeatureStatus) {
        // Both controls should describe the same sample of connected displays.
        let ids = onlineDisplayIDs()
        return (autoBrightnessStatus(in: ids), displayMirrorStatus(in: ids))
    }

    private func autoBrightnessStatus(in ids: [CGDirectDisplayID]) -> DisplayFeatureStatus {
        let target = ambientDisplay(in: ids)
        autoBrightnessDisplayKey = target?.key
        guard let getALS, let firstID = target?.id else {
            return .unsupported
        }
        var enabled = false
        let available = getALS(firstID, &enabled) == 0
        return DisplayFeatureStatus(
            supported: true,
            available: available,
            enabled: available && enabled
        )
    }

    func setAutoBrightness(_ enabled: Bool, matching key: String?) -> Bool {
        guard let setALS, let target = ambientDisplay(in: onlineDisplayIDs()), target.key == key else { return false }
        return setALS(target.id, enabled) == 0
    }

    func trueToneStatus() -> DisplayFeatureStatus {
        guard let client = trueToneClient,
              let supportedFn = trueToneSupportedFn,
              let availableFn = trueToneAvailableFn,
              let enabledFn = trueToneEnabledFn, trueToneSetEnabledFn != nil else {
            return .unsupported
        }
        let supported = supportedFn(client, supportedSel).boolValue
        let available = supported && availableFn(client, availableSel).boolValue
        let enabled = available && enabledFn(client, enabledSel).boolValue
        return DisplayFeatureStatus(
            supported: supported,
            available: available,
            enabled: enabled
        )
    }

    func setTrueTone(_ enabled: Bool) -> Bool {
        guard let client = trueToneClient,
              let setEnabledFn = trueToneSetEnabledFn else {
            return false
        }
        return setEnabledFn(client, setEnabledSel, ObjCBool(enabled)).boolValue
    }

    func nightShiftStatus() -> DisplayFeatureStatus {
        guard let client = blueLightClient,
              let supportedFn = blueLightSupportedFn,
              let statusFn = blueLightStatusFn, blueLightSetEnabledFn != nil else {
            return .unsupported
        }
        let supported = supportedFn(client, supportedSel).boolValue
        guard supported else { return .unsupported }
        var data = CBBlueLightStatusData()
        let ok = withUnsafeMutableBytes(of: &data) { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            return statusFn(client, getBlueLightStatusSel, base).boolValue
        }
        guard ok else {
            return DisplayFeatureStatus(supported: true, available: false, enabled: false)
        }
        let available = data.available != 0
        let enabled = available && data.enabled != 0
        return DisplayFeatureStatus(
            supported: true,
            available: available,
            enabled: enabled
        )
    }

    func setNightShift(_ enabled: Bool) -> Bool {
        guard let client = blueLightClient,
              let setEnabledFn = blueLightSetEnabledFn else {
            return false
        }
        return setEnabledFn(client, setEnabledSel, ObjCBool(enabled)).boolValue
    }

    // Display IDs in a mirror group all resolve to the same source.
    // A separate group or extended desktop must survive a group toggle.
    struct MirrorPlan: Equatable {
        let source: CGDirectDisplayID
        let targets: [CGDirectDisplayID]
        let mirrored: Bool
        let mixed: Bool

        static func resolve(awake ids: [CGDirectDisplayID], primary: CGDirectDisplayID,
                            mirrorSource: (CGDirectDisplayID) -> CGDirectDisplayID?,
                            isActive: (CGDirectDisplayID) -> Bool) -> Self? {
            guard ids.count > 1 else { return nil }
            let groups = ids.compactMap { id in mirrorSource(id).map { (id: id, source: $0) } }
            if let group = groups.first(where: { $0.id == primary }) ?? groups.first {
                let source = group.source
                let targets = groups.filter { $0.id != source && $0.source == source }.map(\.id)
                guard ids.contains(source), !targets.isEmpty else { return nil }
                return Self(source: source, targets: targets, mirrored: true, mixed: targets.count + 1 < ids.count)
            }
            guard ids.contains(primary), isActive(primary) else { return nil }
            let targets = ids.filter { $0 != primary && isActive($0) }
            guard !targets.isEmpty else { return nil }
            return Self(source: primary, targets: targets, mirrored: false, mixed: false)
        }
    }

    private func mirrorPlan(in ids: [CGDirectDisplayID]) -> MirrorPlan? {
        guard ids.count > 1 else { return nil }
        return MirrorPlan.resolve(awake: ids.filter { CGDisplayIsAsleep($0) == 0 }, primary: CGMainDisplayID(),
            mirrorSource: { id in
                guard CGDisplayIsInMirrorSet(id) != 0 else { return nil }
                let origin = CGDisplayMirrorsDisplay(id)
                return origin == kCGNullDirectDisplay ? CGDisplayPrimaryDisplay(id) : origin
            }, isActive: { CGDisplayIsActive($0) != 0 })
    }

    private(set) var displayMirrorSummary = ""
    private var lastMirrorPlan: MirrorPlan?

    private func displayMirrorStatus(in ids: [CGDirectDisplayID]) -> DisplayFeatureStatus {
        lastMirrorPlan = mirrorPlan(in: ids)
        guard let plan = lastMirrorPlan else {
            displayMirrorSummary = "连接可用的外接显示器后可切换镜像或扩展桌面"
            return DisplayFeatureStatus(supported: true, available: false, enabled: false)
        }
        let screens = NSScreen.screens
        func name(_ id: CGDirectDisplayID) -> String {
            if CGDisplayIsBuiltin(id) != 0 { return "内建屏幕" }
            return screens.first {
                ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
            }?.localizedName ?? "显示器 \(id)"
        }
        let status = plan.mixed ? "部分镜像" : (plan.mirrored ? "镜像中" : "开启后")
        displayMirrorSummary = "\(status) · \(name(plan.source)) → \(plan.targets.map(name).joined(separator: "、"))"
        return DisplayFeatureStatus(supported: true, available: true, enabled: plan.mirrored)
    }

    private(set) var mirrorError: String?

    func setDisplayMirror(_ enabled: Bool) -> Bool {
        mirrorError = nil
        guard let plan = mirrorPlan(in: onlineDisplayIDs()), let previous = lastMirrorPlan,
              plan.source == previous.source, Set(plan.targets) == Set(previous.targets),
              plan.mirrored == previous.mirrored, plan.mixed == previous.mixed else {
            mirrorError = "显示器布局已变化，请确认新的镜像范围后再试。"
            return false
        }
        guard plan.mirrored != enabled else { return true }
        func failed(_ stage: String, _ error: CGError) -> Bool {
            mirrorError = "\(stage)失败（系统错误 \(error.rawValue)），请确认显示器连接及全屏应用状态后重试。"
            return false
        }
        var config: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&config)
        guard begin == .success, let cfg = config else { return failed("创建镜像配置", begin) }
        for target in plan.targets {
            let result = CGConfigureDisplayMirrorOfDisplay(cfg, target, enabled ? plan.source : kCGNullDirectDisplay)
            guard result == .success else {
                CGCancelDisplayConfiguration(cfg)
                return failed("设置镜像目标", result)
            }
        }
        // Completion consumes the configuration even when it returns an error.
        let result = CGCompleteDisplayConfiguration(cfg, .forSession)
        return result == .success || failed("提交镜像配置", result)
    }

    func keyboardBacklightStatus() -> KeyboardBacklightStatus {
        guard let client = keyboardClient,
              let keyID = primaryKeyboardBacklightID(),
              let brightnessFn = keyboardBrightnessFn, keyboardSetBrightnessFn != nil else {
            return .unsupported
        }
        let rawBrightness = Double(brightnessFn(client, brightnessForKeyboardSel, keyID))
        let clamped = min(1.0, max(0.0, rawBrightness))
        let autoSupported = keyboardEnableAutoFn != nil && keyboardAutoEnabledFn != nil && (keyboardAmbientAvailableFn?(client, ambientAvailableSel, keyID).boolValue ?? false)
        let autoEnabled = autoSupported && (keyboardAutoEnabledFn?(client, autoEnabledSel, keyID).boolValue ?? false)
        let isSaturated = keyboardSaturatedFn?(client, saturatedSel, keyID).boolValue ?? false
        return KeyboardBacklightStatus(
            supported: true,
            brightness: clamped,
            autoBrightnessSupported: autoSupported,
            autoBrightnessEnabled: autoEnabled,
            isSaturated: isSaturated
        )
    }

    func setKeyboardBrightness(_ value: Double) -> Bool {
        guard let client = keyboardClient,
              let keyID = primaryKeyboardBacklightID(),
              let setBrightnessFn = keyboardSetBrightnessFn else {
            return false
        }
        let clamped = Float(min(1.0, max(0.0, value)))
        return setBrightnessFn(client, setBrightnessForKeyboardSel, clamped, keyID).boolValue
    }

    func cancelPendingKeyboardChange() {
        pendingKeyboardChange?.cancel()
        pendingKeyboardChange = nil
    }

    func setKeyboardAutoBrightness(_ enabled: Bool) -> Bool {
        cancelPendingKeyboardChange()
        guard let client = keyboardClient, let id = primaryKeyboardBacklightID(),
              let enable = keyboardEnableAutoFn else { return false }
        return enable(client, enableAutoSel, ObjCBool(enabled), id).boolValue
    }

    func setKeyboardAutoBrightness(_ enabled: Bool, completion: @escaping (Bool) -> Void) {
        cancelPendingKeyboardChange()
        guard enabled, let client = keyboardClient, let id = primaryKeyboardBacklightID() else {
            completion(setKeyboardAutoBrightness(enabled))
            return
        }
        func schedule(_ delay: TimeInterval, _ action: @escaping () -> Void) {
            let work = DispatchWorkItem(block: action)
            pendingKeyboardChange = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
        let finish = { [weak self] in
            guard let self else { return }
            self.pendingKeyboardChange = nil
            guard self.primaryKeyboardBacklightID() == id, let enable = self.keyboardEnableAutoFn else {
                completion(false)
                return
            }
            completion(enable(client, self.enableAutoSel, ObjCBool(true), id).boolValue)
        }
        let enableAuto = { [weak self] in
            guard let self else { return }
            self.pendingKeyboardChange = nil
            guard self.primaryKeyboardBacklightID() == id else { completion(false); return }
            if self.keyboardAutoEnabledFn?(client, self.autoEnabledSel, id).boolValue == true {
                guard self.keyboardEnableAutoFn?(client, self.enableAutoSel, ObjCBool(false), id).boolValue == true else {
                    completion(false)
                    return
                }
                schedule(0.04, finish)
            } else {
                finish()
            }
        }
        if keyboardSuppressedFn?(client, suppressedSel, id).boolValue == true {
            guard keyboardSetBrightnessFn?(client, setBrightnessForKeyboardSel, 0.001, id).boolValue == true else {
                completion(false)
                return
            }
            schedule(0.06, enableAuto)
        } else {
            enableAuto()
        }
    }

    private func readAnyAppBoolPreference(_ key: CFString, defaultValue: Bool) -> Bool {
        let value = CFPreferencesCopyValue(
            key,
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        if let boolVal = value as? Bool {
            return boolVal
        }
        if let numVal = value as? NSNumber {
            return numVal.boolValue
        }
        return defaultValue
    }

    func menuBarVisibilityMode() -> MenuBarVisibilityMode {
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let hidesOnDesktop = readAnyAppBoolPreference(Self.hideMenuBarPrefKey, defaultValue: false)
        let visibleInFullScreen = readAnyAppBoolPreference(Self.fullScreenMenuBarVisiblePrefKey, defaultValue: true)
        return MenuBarVisibilityMode(hidesOnDesktop: hidesOnDesktop, hidesInFullScreen: !visibleInFullScreen)
    }

    func setMenuBarVisibilityMode(_ mode: MenuBarVisibilityMode) -> Bool {
        CFPreferencesSetValue(
            Self.hideMenuBarPrefKey,
            mode.hidesOnDesktop ? kCFBooleanTrue : kCFBooleanFalse,
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        CFPreferencesSetValue(
            Self.fullScreenMenuBarVisiblePrefKey,
            mode.hidesInFullScreen ? kCFBooleanFalse : kCFBooleanTrue,
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)

        CFPreferencesSetValue(
            Self.autoHideMenuBarOptionPrefKey,
            NSNumber(value: mode.rawValue),
            Self.controlCenterDomain,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        CFPreferencesSynchronize(Self.controlCenterDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)

        if let slsMainConnectionID, let slsSetMenuBarAutohide {
            _ = slsSetMenuBarAutohide(slsMainConnectionID(), mode.hidesOnDesktop)
        }

        let center = DistributedNotificationCenter.default()
        center.postNotificationName(
            Self.menuBarHidingChangedNotification,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
        center.postNotificationName(
            Self.fullScreenMenuBarVisibilityChangedNotification,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
        return menuBarVisibilityMode() == mode
    }

    func sleepDisplays(completion: @escaping (Bool) -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["displaysleepnow"]
        process.terminationHandler = { completed in
            let success = completed.terminationReason == .exit && completed.terminationStatus == 0
            DispatchQueue.main.async { completion(success) }
        }
        do {
            try process.run()
        } catch {
            process.terminationHandler = nil
            completion(false)
        }
    }
}

final class DisplayFeaturesController {
    private let adapter: DisplayFeaturesAdapting
    private(set) var state: DisplayFeaturesState
    private var keyboardReadback: DispatchWorkItem?
    private var keyboardChangeID = 0
    private var lastManualKeyboardDragAt: Date = .distantPast

    var onChange: ((DisplayFeaturesState) -> Void)?
    var onError: ((String, String) -> Void)?

    init(adapter: DisplayFeaturesAdapting = SystemDisplayFeaturesAdapter()) {
        self.adapter = adapter
        self.state = Self.readState(adapter)
        self.adapter.onKeyboardBacklightChanged = { [weak self] in
            self?.handleKeyboardBacklightNotification()
        }
        self.adapter.onMenuBarVisibilityChanged = { [weak self] in
            self?.syncFromSystem()
        }
    }

    private func handleKeyboardBacklightNotification() {
        guard Date().timeIntervalSince(lastManualKeyboardDragAt) >= 0.15 else { return }
        syncKeyboard()
    }

    private func syncKeyboard() {
        let status = adapter.keyboardBacklightStatus()
        if state.keyboardBacklight != status {
            state.keyboardBacklight = status
            onChange?(state)
        }
    }

    private static func readState(_ adapter: DisplayFeaturesAdapting) -> DisplayFeaturesState {
        let displays = adapter.displayStatuses()
        return DisplayFeaturesState(
            autoBrightness: displays.auto,
            trueTone: adapter.trueToneStatus(),
            nightShift: adapter.nightShiftStatus(),
            displayMirror: displays.mirror,
            menuBarVisibility: adapter.menuBarVisibilityMode(),
            keyboardBacklight: adapter.keyboardBacklightStatus(),
            autoBrightnessDisplayKey: adapter.autoBrightnessDisplayKey,
            displayMirrorSummary: adapter.displayMirrorSummary
        )
    }

    func syncFromSystem() {
        let next = Self.readState(adapter)
        guard next != state else { return }
        state = next
        onChange?(next)
    }

    func setAutoBrightness(_ enabled: Bool) {
        let key = state.autoBrightnessDisplayKey
        syncFromSystem()
        guard state.autoBrightness.canToggle, state.autoBrightnessDisplayKey == key else { return }
        let ok = adapter.setAutoBrightness(enabled, matching: key)
        syncFromSystem()
        if !ok {
            onError?("无法更改自动亮度调节", "系统未能更新自动亮度设置，请稍后重试。")
        }
    }

    func setTrueTone(_ enabled: Bool) {
        syncFromSystem()
        guard state.trueTone.canToggle else { return }
        let ok = adapter.setTrueTone(enabled)
        syncFromSystem()
        if !ok {
            onError?("无法更改原彩显示", "系统未能更新原彩显示状态，请稍后重试。")
        }
    }

    func setNightShift(_ enabled: Bool) {
        syncFromSystem()
        guard state.nightShift.canToggle else { return }
        let ok = adapter.setNightShift(enabled)
        syncFromSystem()
        if !ok {
            onError?("无法更改夜览状态", "系统未能更新夜览设置，请稍后重试。")
        }
    }

    func setDisplayMirror(_ enabled: Bool) {
        // Keep the plan last shown to the user until the adapter revalidates it.
        guard state.displayMirror.canToggle else { return }
        let ok = adapter.setDisplayMirror(enabled)
        syncFromSystem()
        if !ok {
            onError?("无法切换屏幕镜像", adapter.mirrorError ?? "系统未能更新显示器镜像配置，请稍后重试。")
        }
    }

    func setMenuBarVisibility(_ mode: MenuBarVisibilityMode) {
        syncFromSystem()
        let ok = adapter.setMenuBarVisibilityMode(mode)
        syncFromSystem()
        if !ok {
            onError?("无法更改菜单栏显示方式", "系统未能更新顶部菜单栏显示设置，请稍后重试。")
        }
    }

    func setKeyboardBrightness(_ value: Double) {
        guard state.keyboardBacklight.supported, value.isFinite else { return }
        keyboardChangeID &+= 1
        keyboardReadback?.cancel()
        adapter.cancelPendingKeyboardChange()
        lastManualKeyboardDragAt = Date()
        let clamped = min(1.0, max(0.0, value))
        let wasAuto = state.keyboardBacklight.autoBrightnessEnabled
        if wasAuto && !adapter.setKeyboardAutoBrightness(false) {
            syncKeyboard()
            onError?("无法切换手动背光", "自动背光未能关闭，已保留原设置。")
            return
        }
        guard adapter.setKeyboardBrightness(clamped) else {
            if wasAuto { setKeyboardAutoBrightness(true) }
            syncKeyboard()
            onError?("无法调节键盘背光", "请检查键盘连接后再试。")
            return
        }
        let next = KeyboardBacklightStatus(
            supported: true, brightness: clamped,
            autoBrightnessSupported: state.keyboardBacklight.autoBrightnessSupported,
            autoBrightnessEnabled: false, isSaturated: state.keyboardBacklight.isSaturated
        )
        if state.keyboardBacklight != next {
            state.keyboardBacklight = next
            onChange?(state)
        }
        scheduleKeyboardReadback(after: 0.18)
    }

    private func scheduleKeyboardReadback(after interval: TimeInterval) {
        keyboardReadback?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.syncKeyboard() }
        keyboardReadback = work
        DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: work)
    }

    func setKeyboardAutoBrightness(_ enabled: Bool) {
        lastManualKeyboardDragAt = .distantPast
        keyboardReadback?.cancel()
        keyboardChangeID &+= 1
        let id = keyboardChangeID
        adapter.cancelPendingKeyboardChange()
        syncKeyboard()
        guard state.keyboardBacklight.supported, state.keyboardBacklight.autoBrightnessSupported else { return }
        adapter.setKeyboardAutoBrightness(enabled) { [weak self] ok in
            guard let self, id == self.keyboardChangeID else { return }
            self.syncKeyboard()
            if !ok {
                self.onError?("无法更改键盘自动背光", "系统未能更新键盘背光自动调节设置，请稍后重试。")
            }
            self.scheduleKeyboardReadback(after: enabled ? 0.65 : 0.2)
        }
    }

    func sleepDisplays() {
        adapter.sleepDisplays { [weak self] success in
            if !success {
                self?.onError?("无法息屏", "系统未能执行显示器休眠指令，请稍后重试。")
            }
        }
    }
}
