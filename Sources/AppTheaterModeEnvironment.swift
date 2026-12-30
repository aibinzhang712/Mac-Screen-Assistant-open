import Foundation

final class AppTheaterModeEnvironment: TheaterModeEnvironment {
 private weak var app: ScreenHelperApp?

 init(app: ScreenHelperApp) {
  self.app = app
 }

 func syncStatesBeforeCapture() {
  guard let app else { return }
  app.systemDarkMode.syncFromSystem()
  app.displayFeatures.syncFromSystem()
 }

 var automaticAppearance: Bool? { app?.systemDarkMode.automaticAppearance }
 var appearanceSwitching: Bool { app?.systemDarkMode.isSwitching ?? false }
 var autoBrightnessDisplayKey: String? { app?.displayFeatures.state.autoBrightnessDisplayKey }

 func restoreAutomaticAppearance() {
  app?.systemDarkMode.restoreAutomaticAppearance()
 }

 func isSystemDarkMode() -> Bool {
  app?.systemDarkMode.isDark ?? false
 }

 func trueToneStatus() -> DisplayFeatureStatus {
  app?.displayFeatures.state.trueTone ?? .unsupported
 }

 func autoBrightnessStatus() -> DisplayFeatureStatus {
  app?.displayFeatures.state.autoBrightness ?? .unsupported
 }

 func nightShiftStatus() -> DisplayFeatureStatus {
  app?.displayFeatures.state.nightShift ?? .unsupported
 }

 func keyboardBacklightStatus() -> KeyboardBacklightStatus {
  app?.displayFeatures.state.keyboardBacklight ?? .unsupported
 }

 func menuBarVisibilityMode() -> MenuBarVisibilityMode {
  app?.displayFeatures.state.menuBarVisibility ?? .alwaysShown
 }

 func keepAwakeSnapshot() -> (enabled: Bool, preset: TimeInterval?, remaining: TimeInterval?) {
  guard let app else { return (false, nil, nil) }
  let remaining = app.keepAwake.expiresAt.map { max(0, $0.timeIntervalSinceNow) }
  return (app.keepAwake.enabled, app.state.awakeDuration, remaining)
 }

 func setSystemDarkMode(_ enabled: Bool) {
  app?.systemDarkMode.setDarkMode(enabled)
 }

 func setTrueTone(_ enabled: Bool) {
  app?.displayFeatures.setTrueTone(enabled)
 }

 func setAutoBrightness(_ enabled: Bool) {
  app?.displayFeatures.setAutoBrightness(enabled)
 }

 func setNightShift(_ enabled: Bool) {
  app?.displayFeatures.setNightShift(enabled)
 }

 func setKeyboardBrightness(_ value: Double) {
  app?.displayFeatures.setKeyboardBrightness(value)
 }

 func setKeyboardAutoBrightness(_ enabled: Bool) {
  app?.displayFeatures.setKeyboardAutoBrightness(enabled)
 }

 func setMenuBarVisibility(_ mode: MenuBarVisibilityMode) {
  app?.applyMenuBarVisibility(mode)
 }

 func applyKeepAwake(enabled: Bool, preset: TimeInterval?, activeDuration: TimeInterval?) {
  guard let app else { return }
  app.state.awakeDuration = preset
  UserDefaults.standard.set(preset ?? 0, forKey: "keepAwakeDuration")
  do {
   if enabled {
    try app.keepAwake.start(duration: activeDuration)
   } else {
    app.keepAwake.stop()
   }
   app.syncAwakeState()
  } catch {
   app.syncAwakeState()
   app.showPowerError(error.localizedDescription)
  }
 }
}
