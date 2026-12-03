import Cocoa

func check(_ condition: Bool, _ message: String = "Assertion failed") {
    precondition(condition, message)
}

func checkNear(_ lhs: Double, _ rhs: Double, tolerance: Double = 1e-6, _ message: String = "") {
    precondition(abs(lhs - rhs) <= tolerance, "\(message) (got \(lhs), expected \(rhs))")
}

// 1. DDCCICodec packet encoding & reply parsing
do {
    let readPkt = DDCCICodec.makeReadPacket(vcp: 0x10)
    check(readPkt == [0x82, 0x01, 0x10, 0x6E ^ 0x51 ^ 0x82 ^ 0x01 ^ 0x10], "Read packet mismatch")

    let writePkt = DDCCICodec.makeWritePacket(vcp: 0x10, value: 0x0064)
    check(writePkt == [0x84, 0x03, 0x10, 0x00, 0x64, 0x6E ^ 0x51 ^ 0x84 ^ 0x03 ^ 0x10 ^ 0x00 ^ 0x64], "Write packet 100 mismatch")

    let write16Pkt = DDCCICodec.makeWritePacket(vcp: 0x10, value: 0x0123)
    check(write16Pkt == [0x84, 0x03, 0x10, 0x01, 0x23, 0x6E ^ 0x51 ^ 0x84 ^ 0x03 ^ 0x10 ^ 0x01 ^ 0x23], "Write packet 16-bit mismatch")

    let validReply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x4B, 0x00]
    let parsed = DDCCICodec.parseReadReply(validReply)
    check(parsed?.current == 75 && parsed?.max == 100, "Valid DDC reply parse failed")

    let clampedReply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x90, 0x00]
    let parsedClamped = DDCCICodec.parseReadReply(clampedReply)
    check(parsedClamped?.current == 100 && parsedClamped?.max == 100, "Clamped DDC reply parse failed")

    check(DDCCICodec.parseReadReply([0x6E, 0x88, 0x02]) == nil, "Short reply should fail")
    check(DDCCICodec.parseReadReply([0x6E, 0x88, 0x01, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x4B, 0x00]) == nil, "Wrong opcode should fail")
    check(DDCCICodec.parseReadReply([0x6E, 0x88, 0x02, 0x01, 0x10, 0x00, 0x00, 0x64, 0x00, 0x4B, 0x00]) == nil, "Error result code should fail")
    check(DDCCICodec.parseReadReply([0x6E, 0x88, 0x02, 0x00, 0x12, 0x00, 0x00, 0x64, 0x00, 0x4B, 0x00]) == nil, "Wrong VCP should fail")
    check(DDCCICodec.parseReadReply([0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]) == nil, "Zero max should fail")

    check(DDCCICodec.normalizedToDDC(0.5, maxValue: 100) == 50)
    check(DDCCICodec.normalizedToDDC(1.5, maxValue: 100) == 100)
    check(DDCCICodec.normalizedToDDC(-0.2, maxValue: 100) == 0)
    checkNear(DDCCICodec.ddcToNormalized(current: 64, maxValue: 100), 0.64)
}

// 2. DisplayBrightnessMath step, gamma, and multi-screen coordinate routing
do {
    checkNear(DisplayBrightnessMath.fineStep, 1.0 / 64.0)
    checkNear(DisplayBrightnessMath.stepped(0.5, isUp: true), 0.5 + 1.0 / 64.0)
    checkNear(DisplayBrightnessMath.stepped(0.5, isUp: false), 0.5 - 1.0 / 64.0)
    checkNear(DisplayBrightnessMath.stepped(0.995, isUp: true), 1.0)
    checkNear(DisplayBrightnessMath.stepped(0.005, isUp: false), 0.0)

    checkNear(Double(DisplayBrightnessMath.gammaTableMax(for: 0.0)), 0.08)
    checkNear(Double(DisplayBrightnessMath.gammaTableMax(for: 1.0)), 1.0)
    check(DisplayBrightnessMath.gammaTableMax(for: 0.5) > DisplayBrightnessMath.gammaTableMax(for: 0.25))

    let screens: [(id: CGDirectDisplayID, frame: NSRect)] = [
        (id: 1, frame: NSRect(x: 0, y: 0, width: 1512, height: 982)),
        (id: 2, frame: NSRect(x: 1512, y: 0, width: 2560, height: 1440)),
        (id: 3, frame: NSRect(x: -2560, y: 538, width: 2560, height: 1440))
    ]
    check(DisplayBrightnessMath.targetDisplayID(at: NSPoint(x: 400, y: 400), screens: screens, fallbackID: 1) == 1)
    check(DisplayBrightnessMath.targetDisplayID(at: NSPoint(x: 2000, y: 700), screens: screens, fallbackID: 1) == 2)
    check(DisplayBrightnessMath.targetDisplayID(at: NSPoint(x: -0.5, y: 700), screens: screens, fallbackID: 1) == 3, "Adjacent left edge should map to screen 3")
    check(DisplayBrightnessMath.targetDisplayID(at: NSPoint(x: 0.0, y: 700), screens: screens, fallbackID: 1) == 1, "Exact x=0 boundary should map to screen 1")
    check(DisplayBrightnessMath.targetDisplayID(at: NSPoint(x: 1512.5, y: 1440.5), screens: screens, fallbackID: 1) == 2)
    check(DisplayBrightnessMath.targetDisplayID(at: NSPoint(x: -500, y: -500), screens: screens, fallbackID: 1) == 1)
}

// 3. Mock adapter tests: probe, keyboard routing, key-up consumption, DDC failure -> Gamma fallback
final class MockDisplayAdapter: DisplaySystemAdapting {
    var screens: [ConnectedScreenInfo] = [
        ConnectedScreenInfo(id: 1, frame: NSRect(x: 0, y: 0, width: 1512, height: 982), name: "Built-in Retina Display", isBuiltin: true, storageKey: "builtin-1"),
        ConnectedScreenInfo(id: 2, frame: NSRect(x: 1512, y: 0, width: 2560, height: 1440), name: "External DDC", isBuiltin: false, storageKey: "ext-ddc-2"),
        ConnectedScreenInfo(id: 3, frame: NSRect(x: -1920, y: 0, width: 1920, height: 1080), name: "External NoDDC", isBuiltin: false, storageKey: "ext-gamma-3")
    ]
    var nativeBrightness: [CGDirectDisplayID: Double] = [1: 0.8]
    var ddcProbeResults: [CGDirectDisplayID: (current: UInt16, max: UInt16)] = [2: (current: 60, max: 100)]
    var shouldDDCWriteSucceed = true
    var ddcWrites: [(id: CGDirectDisplayID, value: UInt16)] = []
    var gammaCalls: [(id: CGDirectDisplayID, brightness: Double)] = []
    var restoredGammaCount = 0
    var savedStorage: [String: Double] = ["ext-gamma-3": 0.5]

    func connectedScreens() -> [ConnectedScreenInfo] { screens }
    func canChangeNativeBrightness(_ displayID: CGDirectDisplayID) -> Bool { displayID == 1 }
    func getNativeBrightness(_ displayID: CGDirectDisplayID) -> Double? { nativeBrightness[displayID] }
    func setNativeBrightness(_ displayID: CGDirectDisplayID, value: Double) -> Bool {
        nativeBrightness[displayID] = value
        return true
    }
    func probeExternalDDC(for screen: ConnectedScreenInfo) -> (current: UInt16, max: UInt16)? {
        ddcProbeResults[screen.id]
    }
    func writeExternalDDC(for displayID: CGDirectDisplayID, value: UInt16) -> Bool {
        ddcWrites.append((displayID, value))
        return shouldDDCWriteSucceed
    }
    func applyGamma(for displayID: CGDirectDisplayID, brightness: Double) {
        gammaCalls.append((displayID, brightness))
    }
    func restoreAllGamma() {
        restoredGammaCount += 1
    }
    func loadSavedBrightness(for storageKey: String) -> Double? { savedStorage[storageKey] }
    func saveBrightness(_ value: Double, for storageKey: String) { savedStorage[storageKey] = value }
}

func pumpMainRunLoop(seconds: TimeInterval) {
    RunLoop.main.run(until: Date().addingTimeInterval(seconds))
}

do {
    let mock = MockDisplayAdapter()
    let controller = DisplayBrightnessController(adapter: mock)
    var adjustedItems: [DisplayBrightnessItem] = []
    controller.onExternalKeyAdjusted = { adjustedItems.append($0) }

    controller.refreshDisplays()
    pumpMainRunLoop(seconds: 0.15)

    check(controller.displays.count == 3, "Should load all 3 displays")
    check(controller.displays[0].mode == .native)
    checkNear(controller.displays[0].brightness, 0.8)
    check(controller.displays[1].mode == .ddc)
    checkNear(controller.displays[1].brightness, 0.6)
    check(controller.displays[2].mode == .gamma)
    checkNear(controller.displays[2].brightness, 0.5)
    check(mock.gammaCalls.contains(where: { $0.id == 3 && abs($0.brightness - 0.5) < 0.001 }), "Initial saved gamma should apply")

    // Native screen key event passes through with Shift+Option
    let nativeDisp = controller.handleBrightnessKey(isUp: true, isKeyDown: true, mouseLocation: NSPoint(x: 500, y: 500))
    check(nativeDisp == .passToSystemWithFineModifiers(displayID: 1), "Mouse on built-in should pass through")

    // External DDC screen key down steps +1/64 and shows HUD; key up consumes without double-stepping
    let ddcDown = controller.handleBrightnessKey(isUp: true, isKeyDown: true, mouseLocation: NSPoint(x: 2000, y: 500))
    guard case .consumedByExternalDisplay(let afterDown) = ddcDown else {
        preconditionFailure("Expected consumedByExternalDisplay")
    }
    checkNear(afterDown.brightness, 0.6 + DisplayBrightnessMath.fineStep)
    let ddcUp = controller.handleBrightnessKey(isUp: true, isKeyDown: false, mouseLocation: NSPoint(x: 2000, y: 500))
    guard case .consumedByExternalDisplay(let afterUp) = ddcUp else {
        preconditionFailure("Expected consumedByExternalDisplay on keyUp")
    }
    checkNear(afterUp.brightness, afterDown.brightness, "KeyUp must not double-step")
    pumpMainRunLoop(seconds: 0.12)
    check(adjustedItems.count == 1, "HUD callback should fire once for keyDown only")
    check(!mock.ddcWrites.isEmpty, "DDC write should execute asynchronously")

    // External Gamma screen key down steps -1/64
    let gammaDown = controller.handleBrightnessKey(isUp: false, isKeyDown: true, mouseLocation: NSPoint(x: -500, y: 500))
    guard case .consumedByExternalDisplay(let gammaItem) = gammaDown else {
        preconditionFailure("Expected consumedByExternalDisplay for gamma display")
    }
    checkNear(gammaItem.brightness, 0.5 - DisplayBrightnessMath.fineStep)
    pumpMainRunLoop(seconds: 0.05)

    // Simulate 3 consecutive DDC write failures -> automatic fallback to Gamma
    mock.shouldDDCWriteSucceed = false
    for step in 1...3 {
        controller.setBrightness(for: 2, value: 0.5 - Double(step) * 0.05)
        pumpMainRunLoop(seconds: 0.07)
    }
    pumpMainRunLoop(seconds: 0.10)
    check(controller.displays[1].mode == .gamma, "3 DDC write failures should degrade mode to .gamma")
    check(mock.gammaCalls.contains(where: { $0.id == 2 }), "Fallback should apply gamma immediately")

    controller.restoreAllGammaIfNeeded()
    check(mock.restoredGammaCount == 1, "restoreAllGamma should be called once")
    controller.restoreAllGammaIfNeeded()
    check(mock.restoredGammaCount == 1, "restoreAllGamma should be idempotent once cleared")
}

print("PASS: DDCCICodec, DisplayBrightnessMath, routing, and DDC->Gamma fallback verified")
