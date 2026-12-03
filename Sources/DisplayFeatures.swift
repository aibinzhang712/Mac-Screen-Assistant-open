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
    func autoBrightnessStatus() -> DisplayFeatureStatus
    func setAutoBrightness(_ enabled: Bool) -> Bool
    func trueToneStatus() -> DisplayFeatureStatus
    func setTrueTone(_ enabled: Bool) -> Bool
    func nightShiftStatus() -> DisplayFeatureStatus
    func setNightShift(_ enabled: Bool) -> Bool
    func displayMirrorStatus() -> DisplayFeatureStatus
    func setDisplayMirror(_ enabled: Bool) -> Bool
    func menuBarVisibilityMode() -> MenuBarVisibilityMode
    func setMenuBarVisibilityMode(_ mode: MenuBarVisibilityMode) -> Bool
    func keyboardBacklightStatus() -> KeyboardBacklightStatus
    func setKeyboardBrightness(_ value: Double) -> Bool
    func setKeyboardAutoBrightness(_ enabled: Bool) -> Bool
    func sleepDisplays() -> Bool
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
                trueToneSupportedFn = class_getMethodImplementation(cls, supportedSel).map { unsafeBitCast($0, to: BoolGetter.self) }
                trueToneAvailableFn = class_getMethodImplementation(cls, availableSel).map { unsafeBitCast($0, to: BoolGetter.self) }
                trueToneEnabledFn = class_getMethodImplementation(cls, enabledSel).map { unsafeBitCast($0, to: BoolGetter.self) }
                trueToneSetEnabledFn = class_getMethodImplementation(cls, setEnabledSel).map { unsafeBitCast($0, to: BoolSetter.self) }
            } else {
                trueToneClient = nil
                trueToneSupportedFn = nil
                trueToneAvailableFn = nil
                trueToneEnabledFn = nil
                trueToneSetEnabledFn = nil
            }

            if let cls = NSClassFromString("CBBlueLightClient") as? NSObject.Type {
                blueLightClient = cls.init()
                blueLightSupportedFn = class_getMethodImplementation(cls, supportedSel).map { unsafeBitCast($0, to: BoolGetter.self) }
                blueLightStatusFn = class_getMethodImplementation(cls, getBlueLightStatusSel).map { unsafeBitCast($0, to: BlueLightStatusFn.self) }
                blueLightSetEnabledFn = class_getMethodImplementation(cls, setEnabledSel).map { unsafeBitCast($0, to: BoolSetter.self) }
            } else {
                blueLightClient = nil
                blueLightSupportedFn = nil
                blueLightStatusFn = nil
                blueLightSetEnabledFn = nil
            }

            if let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type {
                keyboardClient = cls.init()
                copyKeyboardIDsFn = class_getMethodImplementation(cls, copyKeyboardIDsSel).map { unsafeBitCast($0, to: CopyKeyboardIDsFn.self) }
                keyboardBrightnessFn = class_getMethodImplementation(cls, brightnessForKeyboardSel).map { unsafeBitCast($0, to: KeyboardFloatGetter.self) }
                keyboardSetBrightnessFn = class_getMethodImplementation(cls, setBrightnessForKeyboardSel).map { unsafeBitCast($0, to: KeyboardFloatSetter.self) }
                keyboardAmbientAvailableFn = class_getMethodImplementation(cls, ambientAvailableSel).map { unsafeBitCast($0, to: KeyboardBoolGetter.self) }
                keyboardAutoEnabledFn = class_getMethodImplementation(cls, autoEnabledSel).map { unsafeBitCast($0, to: KeyboardBoolGetter.self) }
                keyboardEnableAutoFn = class_getMethodImplementation(cls, enableAutoSel).map { unsafeBitCast($0, to: KeyboardBoolSetter.self) }
                keyboardSuppressedFn = class_getMethodImplementation(cls, suppressedSel).map { unsafeBitCast($0, to: KeyboardBoolGetter.self) }
                keyboardSaturatedFn = class_getMethodImplementation(cls, saturatedSel).map { unsafeBitCast($0, to: KeyboardBoolGetter.self) }
                keyboardRegisterNotifFn = class_getMethodImplementation(cls, registerNotifSel).map { unsafeBitCast($0, to: KeyboardRegisterNotifFn.self) }
                keyboardUnregisterNotifFn = class_getMethodImplementation(cls, unregisterNotifSel).map { unsafeBitCast($0, to: KeyboardUnregisterNotifFn.self) }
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
        if let client = keyboardClient, let unregister = keyboardUnregisterNotifFn {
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
              let register = keyboardRegisterNotifFn,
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

    private func onlineALSDisplayIDs() -> [CGDirectDisplayID] {
        guard let hasALS else { return [] }
        return onlineDisplayIDs().filter { hasALS($0) }.sorted { lhs, rhs in
            let lBuiltin = CGDisplayIsBuiltin(lhs) != 0
            let rBuiltin = CGDisplayIsBuiltin(rhs) != 0
            if lBuiltin != rBuiltin { return lBuiltin }
            return lhs < rhs
        }
    }

    private func primaryKeyboardBacklightID() -> UInt64? {
        guard let client = keyboardClient, let copyFn = copyKeyboardIDsFn else { return nil }
        guard let idsObj = copyFn(client, copyKeyboardIDsSel)?.takeRetainedValue() as? [NSNumber] else {
            return nil
        }
        return idsObj.first?.uint64Value
    }

    func autoBrightnessStatus() -> DisplayFeatureStatus {
        guard let getALS, let firstID = onlineALSDisplayIDs().first else {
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

    func setAutoBrightness(_ enabled: Bool) -> Bool {
        guard let setALS else { return false }
        let ids = onlineALSDisplayIDs()
        guard !ids.isEmpty else { return false }
        var anySucceeded = false
        for id in ids {
            if setALS(id, enabled) == 0 {
                anySucceeded = true
            }
        }
        return anySucceeded
    }

    func trueToneStatus() -> DisplayFeatureStatus {
        guard let client = trueToneClient,
              let supportedFn = trueToneSupportedFn,
              let availableFn = trueToneAvailableFn,
              let enabledFn = trueToneEnabledFn else {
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
              let statusFn = blueLightStatusFn else {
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

    func displayMirrorStatus() -> DisplayFeatureStatus {
        let ids = onlineDisplayIDs()
        guard ids.count >= 2 else {
            return DisplayFeatureStatus(supported: true, available: false, enabled: false)
        }
        let mirrored = ids.contains { CGDisplayIsInMirrorSet($0) != 0 }
        return DisplayFeatureStatus(supported: true, available: true, enabled: mirrored)
    }

    func setDisplayMirror(_ enabled: Bool) -> Bool {
        let ids = onlineDisplayIDs()
        guard ids.count >= 2 else { return false }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let cfg = config else {
            return false
        }
        let primary = ids.first(where: { CGDisplayIsBuiltin($0) != 0 }) ?? CGMainDisplayID()
        for id in ids {
            let result: CGError
            if enabled {
                if id != primary {
                    result = CGConfigureDisplayMirrorOfDisplay(cfg, id, primary)
                } else {
                    continue
                }
            } else {
                result = CGConfigureDisplayMirrorOfDisplay(cfg, id, kCGNullDirectDisplay)
            }
            guard result == .success else {
                CGCancelDisplayConfiguration(cfg)
                return false
            }
        }
        let status = CGCompleteDisplayConfiguration(cfg, .forSession)
        if status != .success {
            CGCancelDisplayConfiguration(cfg)
            return false
        }
        return true
    }

    func keyboardBacklightStatus() -> KeyboardBacklightStatus {
        guard let client = keyboardClient,
              let keyID = primaryKeyboardBacklightID(),
              let brightnessFn = keyboardBrightnessFn else {
            return .unsupported
        }
        let rawBrightness = Double(brightnessFn(client, brightnessForKeyboardSel, keyID))
        let clamped = min(1.0, max(0.0, rawBrightness))
        let autoSupported = keyboardAmbientAvailableFn?(client, ambientAvailableSel, keyID).boolValue ?? false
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

    func setKeyboardAutoBrightness(_ enabled: Bool) -> Bool {
        guard let client = keyboardClient,
              let keyID = primaryKeyboardBacklightID(),
              let enableAutoFn = keyboardEnableAutoFn else {
            return false
        }
        if enabled {
            if keyboardSuppressedFn?(client, suppressedSel, keyID).boolValue == true {
                _ = keyboardSetBrightnessFn?(client, setBrightnessForKeyboardSel, 0.001, keyID)
                usleep(60_000)
            }
            if keyboardAutoEnabledFn?(client, autoEnabledSel, keyID).boolValue == true {
                _ = enableAutoFn(client, enableAutoSel, ObjCBool(false), keyID)
                usleep(40_000)
            }
        }
        return enableAutoFn(client, enableAutoSel, ObjCBool(enabled), keyID).boolValue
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

    func sleepDisplays() -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["displaysleepnow"]
        do {
            try process.run()
            return true
        } catch {
            return false
        }
    }
}

final class DisplayFeaturesController {
    private let adapter: DisplayFeaturesAdapting
    private(set) var state: DisplayFeaturesState
    private var lastManualKeyboardDragAt: Date = .distantPast

    var onChange: ((DisplayFeaturesState) -> Void)?
    var onError: ((String, String) -> Void)?

    init(adapter: DisplayFeaturesAdapting = SystemDisplayFeaturesAdapter()) {
        self.adapter = adapter
        self.state = DisplayFeaturesState(
            autoBrightness: adapter.autoBrightnessStatus(),
            trueTone: adapter.trueToneStatus(),
            nightShift: adapter.nightShiftStatus(),
            displayMirror: adapter.displayMirrorStatus(),
            menuBarVisibility: adapter.menuBarVisibilityMode(),
            keyboardBacklight: adapter.keyboardBacklightStatus()
        )
        self.adapter.onKeyboardBacklightChanged = { [weak self] in
            self?.handleKeyboardBacklightNotification()
        }
        self.adapter.onMenuBarVisibilityChanged = { [weak self] in
            self?.syncFromSystem()
        }
    }

    private func handleKeyboardBacklightNotification() {
        guard Date().timeIntervalSince(lastManualKeyboardDragAt) >= 0.15 else { return }
        syncFromSystem()
    }

    func syncFromSystem() {
        let next = DisplayFeaturesState(
            autoBrightness: adapter.autoBrightnessStatus(),
            trueTone: adapter.trueToneStatus(),
            nightShift: adapter.nightShiftStatus(),
            displayMirror: adapter.displayMirrorStatus(),
            menuBarVisibility: adapter.menuBarVisibilityMode(),
            keyboardBacklight: adapter.keyboardBacklightStatus()
        )
        guard next != state else { return }
        state = next
        onChange?(next)
    }

    func setAutoBrightness(_ enabled: Bool) {
        syncFromSystem()
        guard state.autoBrightness.canToggle else { return }
        let ok = adapter.setAutoBrightness(enabled)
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
        syncFromSystem()
        guard state.displayMirror.canToggle else { return }
        let ok = adapter.setDisplayMirror(enabled)
        syncFromSystem()
        if !ok {
            onError?("无法切换屏幕镜像", "系统未能更新显示器镜像配置，请稍后重试。")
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
        guard state.keyboardBacklight.supported else { return }
        lastManualKeyboardDragAt = Date()
        let clamped = min(1.0, max(0.0, value))
        var nextAutoEnabled = state.keyboardBacklight.autoBrightnessEnabled
        if nextAutoEnabled {
            _ = adapter.setKeyboardAutoBrightness(false)
            nextAutoEnabled = false
        }
        let nextStatus = KeyboardBacklightStatus(
            supported: state.keyboardBacklight.supported,
            brightness: clamped,
            autoBrightnessSupported: state.keyboardBacklight.autoBrightnessSupported,
            autoBrightnessEnabled: nextAutoEnabled,
            isSaturated: state.keyboardBacklight.isSaturated
        )
        if state.keyboardBacklight != nextStatus {
            state.keyboardBacklight = nextStatus
            onChange?(state)
        }
        _ = adapter.setKeyboardBrightness(clamped)
    }

    func setKeyboardAutoBrightness(_ enabled: Bool) {
        lastManualKeyboardDragAt = .distantPast
        syncFromSystem()
        guard state.keyboardBacklight.supported, state.keyboardBacklight.autoBrightnessSupported else { return }
        let ok = adapter.setKeyboardAutoBrightness(enabled)
        syncFromSystem()
        if ok && enabled {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.syncFromSystem()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [weak self] in
                self?.syncFromSystem()
            }
        }
        if !ok {
            onError?("无法更改键盘自动背光", "系统未能更新键盘背光自动调节设置，请稍后重试。")
        }
    }

    func sleepDisplays() {
        if !adapter.sleepDisplays() {
            onError?("无法息屏", "系统未能执行显示器休眠指令，请稍后重试。")
        }
    }
}
