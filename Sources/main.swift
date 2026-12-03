import Cocoa
import ApplicationServices
import SwiftUI
final class CleaningWindow: NSWindow {
 override var canBecomeKey: Bool { true }
 override var canBecomeMain: Bool { true }
}
private final class AppTheaterModeEnvironment: TheaterModeEnvironment {
 private weak var app: ScreenHelperApp?

 init(app: ScreenHelperApp) {
  self.app = app
 }

 func syncStatesBeforeCapture() {
  guard let app else { return }
  app.systemDarkMode.syncFromSystem()
  app.displayFeatures.syncFromSystem()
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
final class QuickControlPanel: NSPanel {
 var onEscape: (() -> Void)?

 override var canBecomeKey: Bool { true }
 override var canBecomeMain: Bool { false }

 override func cancelOperation(_ sender: Any?) {
  onEscape?()
 }

 override func keyDown(with event: NSEvent) {
  if event.keyCode == 53 {
   onEscape?()
   return
  }
  super.keyDown(with: event)
 }
}
final class ScreenHelperApp: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation, NSPopoverDelegate {
 var cleaningWindows: [NSWindow] = []
 let cleaningState = CleaningOverlayState()
 var cleaningMouseMonitor: Any?
 var cleaningHideTimer: Timer?
 var isCursorHidden = false
 var isExitingCleaning = false
 func setCursorHidden(_ hidden: Bool) {
  guard hidden != isCursorHidden else { return }
  if hidden { NSCursor.hide() } else { NSCursor.unhide() }
  isCursorHidden = hidden
 }
 func revealCleaningHUD() {
  guard !cleaningWindows.isEmpty, !isExitingCleaning else { return }
  cleaningHideTimer?.invalidate()
  setCursorHidden(false)
  cleaningState.hudVisible = true
  let timer = Timer(timeInterval: 3, repeats: false) { [weak self] _ in
   guard let self, !self.cleaningWindows.isEmpty, !self.isExitingCleaning else { return }
   self.cleaningState.hudVisible = false
   self.setCursorHidden(true)
  }
  RunLoop.main.add(timer, forMode: .common)
  cleaningHideTimer = timer
 }
 var tap: CFMachPort?
 var timer: Timer?
 var window: NSWindow!
 var hostingView: NSHostingView<SettingsView>?
 var foregroundRequested = false
 var reopenObserver: NSObjectProtocol?
 var statusItem: NSStatusItem?
 var popover: NSPopover?
 var popoverHostingController: NSHostingController<MenuBarPopoverView>?
 var popoverOutsideClickMonitor: Any?
 var centerQuickPanel: QuickControlPanel?
 var centerQuickPanelHostingController: NSHostingController<CenteredQuickControlSurfaceView>?
 var centerPanelGlobalClickMonitor: Any?
 var centerPanelLocalClickMonitor: Any?
 var lastCenterPanelOutsideCloseAt: TimeInterval = 0
 private let menuBarModeDefaultsKey = "menuBarModeEnabled"
 let state = SettingsState()
 let keepAwake = KeepAwakeController()
 let systemDarkMode = SystemDarkModeController()
 let displayBrightness = DisplayBrightnessController()
 let displayFeatures = DisplayFeaturesController()
 let brightnessHUD = ExternalBrightnessHUDController()
 let windowMaximizeShortcut = WindowMaximizeShortcutController()
 lazy var theaterMode = TheaterModeController(environment: AppTheaterModeEnvironment(app: self))
 lazy var playerMonitor = PlayerFullScreenMonitor(
  isTheaterModeActive: { [weak self] in self?.theaterMode.isActive ?? false },
  setTheaterMode: { [weak self] enabled in self?.theaterMode.setEnabled(enabled) }
 )
 lazy var startup = StartupManager(homeURL:FileManager.default.homeDirectoryForCurrentUser,
                                   bundleURL:Bundle.main.bundleURL,
                                   executableURL:Bundle.main.executableURL!)
 func refreshStartup() { state.startup = startup.enabled }
 func toggleStartup(_ enabled: Bool) {
  do { try startup.setEnabled(enabled); refreshStartup() }
  catch { refreshStartup(); showStartupError(error.localizedDescription) }
 }
 func showNotice(_ notice: InlineNoticeModel) {
  if window?.isVisible != true {
   showWindow()
  }
  state.notice = notice
 }
 func showStartupError(_ message: String) {
  showNotice(
   InlineNoticeModel(
    kind: .error,
    title: "无法更改自动启动",
    message: message,
    placement: .general
   )
  )
 }
 func showSystemDarkModeError(_ error: SystemDarkModeError) {
  switch error {
  case .automationPermissionDenied:
   showNotice(
    InlineNoticeModel(
     kind: .warning,
     title: "需要自动化权限",
     message: error.localizedDescription,
     actionTitle: "打开系统设置",
     actionURL: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"),
     placement: .screen
    )
   )
  case .executionFailed:
   showNotice(
    InlineNoticeModel(
     kind: .error,
     title: "未能切换深色模式",
     message: error.localizedDescription,
     placement: .screen
    )
   )
  }
 }
 @objc func openSettings() { NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!) }
 func installMenu() {
  let menu = NSMenu()
  let appItem = NSMenuItem()
  let appMenu = NSMenu(title:"屏幕助手")
  let quit = NSMenuItem(title:"退出屏幕助手", action:#selector(exitApp), keyEquivalent:"q")
  quit.target = self
  appMenu.addItem(quit); appItem.submenu = appMenu; menu.addItem(appItem)

  let featuresItem = NSMenuItem()
  let featuresMenu = NSMenu(title:"功能")
  let theaterModeItem = NSMenuItem(title:"一键观影模式", action:#selector(toggleTheaterModeFromMenu), keyEquivalent:"")
  theaterModeItem.target = self
  let toggleAwakeItem = NSMenuItem(title:"屏幕常亮", action:#selector(toggleAwakeFromMenu), keyEquivalent:"")
  toggleAwakeItem.target = self
  let startCleaningItem = NSMenuItem(title:"开始屏幕清洁", action:#selector(startCleaning), keyEquivalent:"")
  startCleaningItem.target = self
  featuresMenu.addItem(theaterModeItem)
  featuresMenu.addItem(.separator())
  featuresMenu.addItem(toggleAwakeItem)
  featuresMenu.addItem(startCleaningItem)
  featuresItem.submenu = featuresMenu
  menu.addItem(featuresItem)

  let appearanceItem = NSMenuItem()
  let appearanceMenu = NSMenu(title:"外观")
  let toggleSystemDark = NSMenuItem(title:"深色模式", action:#selector(toggleSystemDarkModeFromMenu), keyEquivalent:"")
  toggleSystemDark.target = self
  let menuBarSubmenuItem = NSMenuItem(title:"顶部菜单栏", action:nil, keyEquivalent:"")
  menuBarSubmenuItem.submenu = makeMenuBarVisibilitySubmenu()
  appearanceMenu.addItem(toggleSystemDark)
  appearanceMenu.addItem(menuBarSubmenuItem)
  appearanceItem.submenu = appearanceMenu
  menu.addItem(appearanceItem)

  let windowItem = NSMenuItem()
  let windowMenu = NSMenu(title:"窗口")
  let openMain = NSMenuItem(title:"打开主窗口", action:#selector(openMainWindowFromStatusMenu), keyEquivalent:"")
  openMain.target = self
  let minimize = NSMenuItem(title:"最小化", action:#selector(NSWindow.performMiniaturize(_:)), keyEquivalent:"m")
  let close = NSMenuItem(title:"关闭窗口", action:#selector(closeSettingsWindow), keyEquivalent:"w")
  close.target = self
  windowMenu.addItem(openMain)
  windowMenu.addItem(.separator())
  windowMenu.addItem(minimize)
  windowMenu.addItem(close)
  windowItem.submenu = windowMenu
  menu.addItem(windowItem)
  NSApp.mainMenu = menu
 }
 @objc func closeSettingsWindow() {
  guard cleaningWindows.isEmpty else { return }
  window.performClose(nil)
 }
 @objc func toggleTheaterModeFromMenu() {
  guard cleaningWindows.isEmpty else { return }
  theaterMode.toggle()
 }
 @objc func toggleAwakeFromMenu() {
  guard cleaningWindows.isEmpty else { return }
  toggleAwake(!state.awake)
 }
 @objc func toggleSystemDarkModeFromMenu() {
  guard cleaningWindows.isEmpty else { return }
  systemDarkMode.setDarkMode(!systemDarkMode.isDark)
 }
 @objc func toggleAutoBrightnessFromMenu() {
  guard cleaningWindows.isEmpty, displayFeatures.state.autoBrightness.canToggle else { return }
  displayFeatures.setAutoBrightness(!displayFeatures.state.autoBrightness.enabled)
 }
 @objc func toggleTrueToneFromMenu() {
  guard cleaningWindows.isEmpty, displayFeatures.state.trueTone.canToggle else { return }
  displayFeatures.setTrueTone(!displayFeatures.state.trueTone.enabled)
 }
 @objc func toggleNightShiftFromMenu() {
  guard cleaningWindows.isEmpty, displayFeatures.state.nightShift.canToggle else { return }
  displayFeatures.setNightShift(!displayFeatures.state.nightShift.enabled)
 }
 @objc func toggleDisplayMirrorFromMenu() {
  guard cleaningWindows.isEmpty, displayFeatures.state.displayMirror.canToggle else { return }
  displayFeatures.setDisplayMirror(!displayFeatures.state.displayMirror.enabled)
 }
 @objc func selectMenuBarVisibilityFromMenu(_ sender: NSMenuItem) {
  guard cleaningWindows.isEmpty, let mode = MenuBarVisibilityMode(rawValue: sender.tag) else { return }
  state.setMenuBarVisibility(mode)
 }
 @objc func toggleMenuBarAutoHideFromMenu() {
  guard cleaningWindows.isEmpty else { return }
  let next: MenuBarVisibilityMode = displayFeatures.state.menuBarVisibility == .alwaysHidden ? .alwaysShown : .alwaysHidden
  state.setMenuBarVisibility(next)
 }
 func makeMenuBarVisibilitySubmenu() -> NSMenu {
  let submenu = NSMenu(title: "顶部菜单栏")
  let modes: [(String, MenuBarVisibilityMode)] = [
   ("常驻显示", .alwaysShown),
   ("仅全屏时隐藏", .fullScreenOnly),
   ("自动隐藏", .alwaysHidden)
  ]
  for (title, mode) in modes {
   let item = NSMenuItem(title: title, action: #selector(selectMenuBarVisibilityFromMenu(_:)), keyEquivalent: "")
   item.target = self
   item.tag = mode.rawValue
   submenu.addItem(item)
  }
  submenu.addItem(.separator())
  let quickToggle = NSMenuItem(title: "快速切换自动隐藏", action: #selector(toggleMenuBarAutoHideFromMenu), keyEquivalent: "")
  quickToggle.target = self
  submenu.addItem(quickToggle)
  return submenu
 }
 @objc func sleepDisplaysFromMenu() {
  guard cleaningWindows.isEmpty else { return }
  closePopover()
  DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { [weak self] in
   self?.displayFeatures.sleepDisplays()
  }
 }
 @objc func openMainWindowFromStatusMenu() {
  closePopover()
  showWindow()
 }
 @objc func handleStatusItemClick(_ sender: AnyObject?) {
  guard let event = NSApp.currentEvent else {
   togglePopover()
   return
  }
  let isRightOrControlClick = event.type == .rightMouseUp
   || (event.type == .leftMouseUp && event.modifierFlags.contains(.control))
  if isRightOrControlClick {
   showStatusItemContextMenu()
  } else {
   togglePopover()
  }
 }
 func showStatusItemContextMenu() {
  guard let statusItem, let button = statusItem.button else { return }
  closePopover()
  let menu = NSMenu()
  let openItem = NSMenuItem(title: "打开主窗口", action: #selector(openMainWindowFromStatusMenu), keyEquivalent: "")
  openItem.target = self
  menu.addItem(openItem)
  menu.addItem(.separator())

  let theaterItem = NSMenuItem(title: "一键观影模式", action: #selector(toggleTheaterModeFromMenu), keyEquivalent: "")
  theaterItem.target = self
  menu.addItem(theaterItem)
  menu.addItem(.separator())

  let autoBrightnessItem = NSMenuItem(title: "自动亮度调节", action: #selector(toggleAutoBrightnessFromMenu), keyEquivalent: "")
  autoBrightnessItem.target = self
  menu.addItem(autoBrightnessItem)

  let trueToneItem = NSMenuItem(title: "原彩显示", action: #selector(toggleTrueToneFromMenu), keyEquivalent: "")
  trueToneItem.target = self
  menu.addItem(trueToneItem)

  let nightShiftItem = NSMenuItem(title: "夜览", action: #selector(toggleNightShiftFromMenu), keyEquivalent: "")
  nightShiftItem.target = self
  menu.addItem(nightShiftItem)

  let mirrorItem = NSMenuItem(title: "屏幕镜像", action: #selector(toggleDisplayMirrorFromMenu), keyEquivalent: "")
  mirrorItem.target = self
  menu.addItem(mirrorItem)

  let awakeItem = NSMenuItem(title: "屏幕常亮", action: #selector(toggleAwakeFromMenu), keyEquivalent: "")
  awakeItem.target = self
  menu.addItem(awakeItem)

  let darkItem = NSMenuItem(title: "深色模式", action: #selector(toggleSystemDarkModeFromMenu), keyEquivalent: "")
  darkItem.target = self
  menu.addItem(darkItem)

  let menuBarVisibilityItem = NSMenuItem(title: "顶部菜单栏", action: nil, keyEquivalent: "")
  menuBarVisibilityItem.submenu = makeMenuBarVisibilitySubmenu()
  menu.addItem(menuBarVisibilityItem)

  menu.addItem(.separator())

  let cleanItem = NSMenuItem(title: "开始屏幕清洁", action: #selector(startCleaning), keyEquivalent: "")
  cleanItem.target = self
  menu.addItem(cleanItem)

  let sleepItem = NSMenuItem(title: "立即息屏", action: #selector(sleepDisplaysFromMenu), keyEquivalent: "")
  sleepItem.target = self
  menu.addItem(sleepItem)

  menu.addItem(.separator())

  let quitItem = NSMenuItem(title: "退出屏幕助手", action: #selector(exitApp), keyEquivalent: "q")
  quitItem.target = self
  menu.addItem(quitItem)

  statusItem.menu = menu
  button.performClick(nil)
  statusItem.menu = nil
 }
 func setMenuBarMode(_ enabled: Bool, save: Bool = true) {
  state.menuBarMode = enabled
  if save {
   UserDefaults.standard.set(enabled, forKey: menuBarModeDefaultsKey)
  }
  if enabled {
   if statusItem == nil {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    if let button = item.button {
     button.image = AppIcon.statusBarIcon()
     button.target = self
     button.action = #selector(handleStatusItemClick(_:))
     button.sendAction(on: [.leftMouseUp, .rightMouseUp])
     button.toolTip = "屏幕助手（左键快速调节，右键菜单）"
    }
    statusItem = item
   }
  } else {
   closePopover()
   if let item = statusItem {
    NSStatusBar.system.removeStatusItem(item)
    statusItem = nil
   }
   NSApp.setActivationPolicy(.regular)
   AppIcon.apply()
  }
 }
 func syncPopoverAppearance() {
  let appearance = NSAppearance(named: state.isDarkWindow ? .darkAqua : .aqua)
  popover?.appearance = appearance
  popoverHostingController?.view.appearance = appearance
  centerQuickPanel?.appearance = appearance
  centerQuickPanelHostingController?.view.appearance = appearance
  if centerQuickPanel?.isVisible == true {
   centerQuickPanel?.invalidateShadow()
  }
 }
 func ensurePopover() -> NSPopover {
  if let popover { return popover }
  let pop = NSPopover()
  pop.behavior = .transient
  pop.animates = true
  pop.delegate = self
  let hosting = NSHostingController(rootView: MenuBarPopoverView(state: state))
  popoverHostingController = hosting
  pop.contentViewController = hosting
  popover = pop
  syncPopoverAppearance()
  return pop
 }
 func updatePopoverSize() {
  guard let popover, let hosting = popoverHostingController else { return }
  hosting.view.layoutSubtreeIfNeeded()
  let fitting = hosting.view.fittingSize
  let screenHeight = (statusItem?.button?.window?.screen ?? NSScreen.main)?.visibleFrame.height ?? 900
  let maxPopoverHeight = max(320, floor(screenHeight - 24))
  let width = DSLayout.popoverWidth
  let height = min(max(240, ceil(fitting.height)), maxPopoverHeight)
  popover.contentSize = NSSize(width: width, height: height)
 }
 func togglePopover() {
  if popover?.isShown == true {
   closeStatusBarPopover()
  } else {
   showPopover()
  }
 }
 func showPopover() {
  guard cleaningWindows.isEmpty, let button = statusItem?.button else { return }
  closeCenterQuickPanel()
  check()
  systemDarkMode.syncFromSystem()
  displayBrightness.syncNativeBrightnesses()
  displayFeatures.syncFromSystem()
  let pop = ensurePopover()
  syncPopoverAppearance()
  updatePopoverSize()
  if window?.isVisible != true {
   NSApp.activate(ignoringOtherApps: true)
  }
  pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
  if let popWindow = pop.contentViewController?.view.window {
   popWindow.collectionBehavior.insert([.canJoinAllSpaces, .fullScreenAuxiliary])
   popWindow.level = .popUpMenu
   popWindow.makeKeyAndOrderFront(nil)
   popWindow.orderFrontRegardless()
  }
  if popoverOutsideClickMonitor == nil {
   popoverOutsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
    self?.closeStatusBarPopover()
   }
  }
 }
 func closeStatusBarPopover() {
  if let monitor = popoverOutsideClickMonitor {
   NSEvent.removeMonitor(monitor)
   popoverOutsideClickMonitor = nil
  }
  if popover?.isShown == true {
   popover?.performClose(nil)
  }
 }
 func ensureCenterQuickPanel() -> QuickControlPanel {
  if let centerQuickPanel { return centerQuickPanel }
  let panel = QuickControlPanel(
   contentRect: NSRect(x: 0, y: 0, width: DSLayout.centerQuickPanelWidth, height: 468),
   styleMask: [.borderless],
   backing: .buffered,
   defer: false
  )
  panel.isFloatingPanel = true
  panel.level = .popUpMenu
  panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
  panel.isOpaque = false
  panel.backgroundColor = .clear
  panel.hasShadow = true
  panel.isMovableByWindowBackground = false
  panel.hidesOnDeactivate = false
  panel.isReleasedWhenClosed = false
  panel.delegate = self
  panel.onEscape = { [weak self] in
   self?.closeCenterQuickPanel()
  }
  let hosting = NSHostingController(rootView: CenteredQuickControlSurfaceView(state: state))
  hosting.view.wantsLayer = true
  hosting.view.layer?.cornerRadius = 24
  hosting.view.layer?.cornerCurve = .continuous
  hosting.view.layer?.masksToBounds = true
  centerQuickPanelHostingController = hosting
  panel.contentViewController = hosting
  centerQuickPanel = panel
  syncPopoverAppearance()
  return panel
 }
 func updateCenterQuickPanelFrame() {
  guard let panel = centerQuickPanel, let hosting = centerQuickPanelHostingController else { return }
  hosting.view.layoutSubtreeIfNeeded()
  let fitting = hosting.view.fittingSize
  let mouseLocation = NSEvent.mouseLocation
  let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
   ?? NSScreen.main
   ?? NSScreen.screens.first
  let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 64, width: 1440, height: 860)
  let maxPanelHeight = max(300, floor(visibleFrame.height - 48))
  let width = min(DSLayout.centerQuickPanelWidth, max(480, floor(visibleFrame.width - 48)))
  let height = min(max(240, ceil(fitting.height)), maxPanelHeight)
  let originX = round(visibleFrame.minX + (visibleFrame.width - width) * 0.5)
  let originY = round(visibleFrame.minY + (visibleFrame.height - height) * 0.5)
  let frame = NSRect(x: originX, y: originY, width: width, height: height)
  panel.setFrame(frame, display: true, animate: false)
  panel.invalidateShadow()
 }
 func toggleCenterQuickPanel() {
  if centerQuickPanel?.isVisible == true {
   closeCenterQuickPanel()
   return
  }
  let now = ProcessInfo.processInfo.systemUptime
  if now - lastCenterPanelOutsideCloseAt < 0.35 {
   lastCenterPanelOutsideCloseAt = 0
   return
  }
  showCenterQuickPanel()
 }
 func showCenterQuickPanel() {
  guard cleaningWindows.isEmpty else { return }
  guard window != nil else { foregroundRequested = true; return }
  lastCenterPanelOutsideCloseAt = 0
  closeStatusBarPopover()
  check()
  systemDarkMode.syncFromSystem()
  displayBrightness.syncNativeBrightnesses()
  displayFeatures.syncFromSystem()
  let panel = ensureCenterQuickPanel()
  syncPopoverAppearance()
  updateCenterQuickPanelFrame()
  NSApp.activate(ignoringOtherApps: true)
  let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
  if reduceMotion {
   panel.alphaValue = 1
   panel.makeKeyAndOrderFront(nil)
   panel.orderFrontRegardless()
  } else {
   panel.alphaValue = 0
   panel.makeKeyAndOrderFront(nil)
   panel.orderFrontRegardless()
   NSAnimationContext.runAnimationGroup { ctx in
    ctx.duration = 0.14
    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
    panel.animator().alphaValue = 1
   }
  }
  if centerPanelGlobalClickMonitor == nil {
   centerPanelGlobalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
    self?.closeCenterQuickPanel(triggeredByOutsideClick: true)
   }
  }
  if centerPanelLocalClickMonitor == nil {
   centerPanelLocalClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
    guard let self, let panel = self.centerQuickPanel, panel.isVisible else { return event }
    if let targetWindow = event.window, targetWindow !== panel, targetWindow.level.rawValue < NSWindow.Level.popUpMenu.rawValue {
     self.closeCenterQuickPanel(triggeredByOutsideClick: true)
    }
    return event
   }
  }
 }
 func closeCenterQuickPanel(triggeredByOutsideClick: Bool = false) {
  if let monitor = centerPanelGlobalClickMonitor {
   NSEvent.removeMonitor(monitor)
   centerPanelGlobalClickMonitor = nil
  }
  if let monitor = centerPanelLocalClickMonitor {
   NSEvent.removeMonitor(monitor)
   centerPanelLocalClickMonitor = nil
  }
  if let panel = centerQuickPanel, panel.isVisible {
   if triggeredByOutsideClick {
    lastCenterPanelOutsideCloseAt = ProcessInfo.processInfo.systemUptime
   }
   panel.orderOut(nil)
  }
 }
 func closePopover() {
  closeStatusBarPopover()
  closeCenterQuickPanel()
 }
 func popoverWillShow(_ notification: Notification) {
  if let popWindow = popover?.contentViewController?.view.window {
   popWindow.collectionBehavior.insert([.canJoinAllSpaces, .fullScreenAuxiliary])
   popWindow.level = .popUpMenu
  }
 }
 func popoverDidClose(_ notification: Notification) {
  if let monitor = popoverOutsideClickMonitor {
   NSEvent.removeMonitor(monitor)
   popoverOutsideClickMonitor = nil
  }
 }
 func validateMenuItem(_ menuItem:NSMenuItem) -> Bool {
  switch menuItem.action {
  case #selector(toggleTheaterModeFromMenu):
   menuItem.state = state.theaterMode ? .on : .off
   return cleaningWindows.isEmpty
  case #selector(toggleAwakeFromMenu):
   menuItem.state = state.awake ? .on : .off
   return cleaningWindows.isEmpty
  case #selector(toggleAutoBrightnessFromMenu):
   menuItem.state = displayFeatures.state.autoBrightness.enabled ? .on : .off
   return cleaningWindows.isEmpty && displayFeatures.state.autoBrightness.canToggle
  case #selector(toggleTrueToneFromMenu):
   menuItem.state = displayFeatures.state.trueTone.enabled ? .on : .off
   return cleaningWindows.isEmpty && displayFeatures.state.trueTone.canToggle
  case #selector(toggleNightShiftFromMenu):
   menuItem.state = displayFeatures.state.nightShift.enabled ? .on : .off
   return cleaningWindows.isEmpty && displayFeatures.state.nightShift.canToggle
  case #selector(toggleDisplayMirrorFromMenu):
   menuItem.state = displayFeatures.state.displayMirror.enabled ? .on : .off
   return cleaningWindows.isEmpty && displayFeatures.state.displayMirror.canToggle
  case #selector(selectMenuBarVisibilityFromMenu(_:)):
   menuItem.state = (displayFeatures.state.menuBarVisibility.rawValue == menuItem.tag) ? .on : .off
   return cleaningWindows.isEmpty
  case #selector(toggleMenuBarAutoHideFromMenu):
   menuItem.state = displayFeatures.state.menuBarVisibility == .alwaysHidden ? .on : .off
   return cleaningWindows.isEmpty
  case #selector(sleepDisplaysFromMenu):
   return cleaningWindows.isEmpty
  case #selector(startCleaning):
   return state.ready && cleaningWindows.isEmpty
  case #selector(closeSettingsWindow):
   return window?.isVisible == true && cleaningWindows.isEmpty
  case #selector(toggleSystemDarkModeFromMenu):
   menuItem.state = systemDarkMode.isDark ? .on : .off
   return cleaningWindows.isEmpty
  default:
   return true
  }
 }
 func applyAppAppearance(_ mode: AppAppearanceMode, save: Bool = true) {
  state.appAppearance = mode
  window.appearance = mode.windowAppearance
  syncPopoverAppearance()
  if save { mode.save() }
 }
 func applicationDidFinishLaunching(_ n:Notification) {
  AppIcon.apply()
  installMenu()
  window=NSWindow(contentRect:NSRect(x:0,y:0,width:DSLayout.mainWindowWidth,height:620),styleMask:[.titled,.closable,.miniaturizable,.fullSizeContentView],backing:.buffered,defer:false)
  window.title="屏幕助手"
  window.titleVisibility = .hidden
  window.titlebarAppearsTransparent=true
  window.isMovableByWindowBackground = true
  window.isOpaque=false; window.backgroundColor = .clear
  window.isReleasedWhenClosed=false; window.delegate=self
  state.systemDarkMode = systemDarkMode.isDark
  UserDefaults.standard.removeObject(forKey: AppAppearanceMode.defaultsKey)
  applyAppAppearance(.system, save: false)
  systemDarkMode.startObservingAppAppearance(NSApp)
  systemDarkMode.onChange = { [weak self] dark in
   self?.state.systemDarkMode = dark
   self?.syncPopoverAppearance()
  }
  systemDarkMode.onSwitchingChange = { [weak self] switching in self?.state.systemDarkModeSwitching = switching }
  systemDarkMode.onError = { [weak self] error in self?.showSystemDarkModeError(error) }
  state.setSystemDarkMode = { [weak self] enabled in self?.systemDarkMode.setDarkMode(enabled) }
  state.autoBrightness = displayFeatures.state.autoBrightness
  state.trueTone = displayFeatures.state.trueTone
  state.nightShift = displayFeatures.state.nightShift
  state.displayMirror = displayFeatures.state.displayMirror
  state.menuBarVisibility = displayFeatures.state.menuBarVisibility
  state.keyboardBacklight = displayFeatures.state.keyboardBacklight
  displayFeatures.onChange = { [weak self] features in
   guard let self else { return }
   let keyboardSupportChanged = self.state.keyboardBacklight.supported != features.keyboardBacklight.supported
   self.state.autoBrightness = features.autoBrightness
   self.state.trueTone = features.trueTone
   self.state.nightShift = features.nightShift
   self.state.displayMirror = features.displayMirror
   self.state.menuBarVisibility = features.menuBarVisibility
   self.state.keyboardBacklight = features.keyboardBacklight
   if keyboardSupportChanged {
    DispatchQueue.main.async { [weak self] in
     self?.configureMainWindowFrame(recenter: false)
     if self?.popover?.isShown == true {
      self?.updatePopoverSize()
     }
     if self?.centerQuickPanel?.isVisible == true {
      self?.updateCenterQuickPanelFrame()
     }
    }
   }
  }
  displayFeatures.onError = { [weak self] title, message in
   self?.showNotice(
    InlineNoticeModel(
     kind: .error,
     title: title,
     message: message,
     placement: .screen
    )
   )
  }
  state.setAutoBrightness = { [weak self] enabled in self?.displayFeatures.setAutoBrightness(enabled) }
  state.setTrueTone = { [weak self] enabled in self?.displayFeatures.setTrueTone(enabled) }
  state.setNightShift = { [weak self] enabled in self?.displayFeatures.setNightShift(enabled) }
  state.setDisplayMirror = { [weak self] enabled in self?.displayFeatures.setDisplayMirror(enabled) }
  state.setMenuBarVisibility = { [weak self] mode in
   self?.applyMenuBarVisibility(mode)
  }
  state.setKeyboardBrightness = { [weak self] value in self?.displayFeatures.setKeyboardBrightness(value) }
  state.setKeyboardAutoBrightness = { [weak self] enabled in self?.displayFeatures.setKeyboardAutoBrightness(enabled) }
  state.sleepDisplays = { [weak self] in
   self?.closePopover()
   DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { [weak self] in
    self?.displayFeatures.sleepDisplays()
   }
  }
  state.setMenuBarMode = { [weak self] enabled in self?.setMenuBarMode(enabled) }
  state.theaterMode = theaterMode.isActive
  theaterMode.onChange = { [weak self] active in
   self?.state.theaterMode = active
   self?.playerMonitor.notifyTheaterModeManuallyChanged(isActive: active)
  }
  state.setTheaterMode = { [weak self] enabled in self?.theaterMode.setEnabled(enabled) }
  state.autoTheaterFullScreen = playerMonitor.isEnabled
  state.setAutoTheaterFullScreen = { [weak self] enabled in
   guard let self else { return }
   self.playerMonitor.isEnabled = enabled
   self.state.autoTheaterFullScreen = enabled
  }
  state.windowMaximizeEnabled = windowMaximizeShortcut.isEnabled
  state.setWindowMaximizeEnabled = { [weak self] enabled in
   guard let self else { return }
   self.windowMaximizeShortcut.isEnabled = enabled
   self.state.windowMaximizeEnabled = enabled
  }
  state.openMainWindow = { [weak self] in self?.closePopover(); self?.showWindow() }
  state.setAwake = { [weak self] enabled in self?.toggleAwake(enabled) }
  state.setAwakeDuration = { [weak self] duration in self?.setAwakeDuration(duration) }
  state.activateAwakeWithDuration = { [weak self] duration in self?.activateAwakeWithDuration(duration) }
  state.setStartup = { [weak self] enabled in self?.toggleStartup(enabled) }
  state.setDisplayBrightness = { [weak self] id, value in self?.displayBrightness.setBrightness(for: id, value: value) }
  state.refreshDisplays = { [weak self] in self?.displayBrightness.refreshDisplays() }
  state.clean = { [weak self] in self?.closePopover(); self?.startCleaning() }
  state.permissions = { [weak self] in self?.closePopover(); self?.openSettings() }
  state.recheck = { [weak self] in self?.check() }
  state.quit = { [weak self] in self?.exitApp() }
  displayBrightness.onDisplaysChanged = { [weak self] items in
   guard let self else { return }
   let countChanged = self.state.displays.count != items.count
   self.state.displays = items
   self.displayFeatures.syncFromSystem()
   if countChanged {
    DispatchQueue.main.async { [weak self] in
     self?.configureMainWindowFrame(recenter: false)
     if self?.popover?.isShown == true {
      self?.updatePopoverSize()
     }
     if self?.centerQuickPanel?.isVisible == true {
      self?.updateCenterQuickPanelFrame()
     }
    }
   }
  }
  displayBrightness.onExternalKeyAdjusted = { [weak self] item in
   self?.brightnessHUD.show(for: item)
  }
  displayBrightness.start()
  state.displays = displayBrightness.displays
  keepAwake.onFailure = { [weak self] message in
   self?.syncAwakeState()
   self?.showPowerError(message)
  }
  keepAwake.onExpire = { [weak self] in
   self?.syncAwakeState()
   self?.showNotice(
    InlineNoticeModel(
     kind: .info,
     title: "屏幕常亮已按计划关闭",
     message: "已恢复系统的自动屏保与息屏",
     placement: .screen
    )
   )
  }
  let hosting = NSHostingView(rootView:SettingsView(state:state))
  hosting.sizingOptions = []
  hostingView = hosting
  window.contentView=hosting
  configureMainWindowFrame(recenter: true)
  var startupError: String?
  do { try startup.repairIfInstalled() } catch { startupError=error.localizedDescription }
  refreshStartup()
  if let message=startupError {
   DispatchQueue.main.async { [weak self] in self?.showWindow(); self?.showStartupError(message) }
  }
  let savedDuration = UserDefaults.standard.double(forKey:"keepAwakeDuration")
  state.awakeDuration = savedDuration > 0 ? savedDuration : nil
  if theaterMode.isActive {
   state.awakeDuration = nil
   do {
    try keepAwake.start(duration: nil)
    syncAwakeState()
   } catch {
    syncAwakeState()
    showPowerError(error.localizedDescription)
   }
  } else if UserDefaults.standard.bool(forKey:"keepAwakeEnabled") {
   do {
    try keepAwake.start(duration: nil)
    syncAwakeState()
   } catch {
    syncAwakeState()
    showPowerError(error.localizedDescription)
   }
  }
  check()
  let savedMenuBarMode = UserDefaults.standard.object(forKey: menuBarModeDefaultsKey) == nil
   ? true
   : UserDefaults.standard.bool(forKey: menuBarModeDefaultsKey)
  setMenuBarMode(savedMenuBarMode, save: false)
  timer=Timer.scheduledTimer(withTimeInterval:3,repeats:true){ [weak self] _ in
   self?.check()
   self?.displayFeatures.syncFromSystem()
  }
  playerMonitor.start()
  if foregroundRequested || !CommandLine.arguments.contains("--background") { showCenterQuickPanel() }
  if !AXIsProcessTrusted() { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary) }
 }
 func applyMenuBarVisibility(_ mode: MenuBarVisibilityMode) {
  if mode.hidesOnDesktop, popover?.isShown == true {
   closeStatusBarPopover()
   DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
    self?.displayFeatures.setMenuBarVisibility(mode)
   }
  } else {
   displayFeatures.setMenuBarVisibility(mode)
  }
 }
 func configureMainWindowFrame(recenter: Bool = false) {
  guard let window else { return }
  let visibleFrame = (window.screen ?? NSScreen.main)?.visibleFrame
   ?? NSRect(x: 0, y: 64, width: 1440, height: 860)
  let targetContentHeight = min(
   DSLayout.mainWindowHeight,
   max(440, floor(visibleFrame.height - 72))
  )
  let targetFrameSize = window.frameRect(
   forContentRect: NSRect(x: 0, y: 0, width: DSLayout.mainWindowWidth, height: targetContentHeight)
  ).size

  var nextFrame = window.frame
  if recenter {
   let minX = visibleFrame.minX + 12
   let maxX = max(minX, visibleFrame.maxX - targetFrameSize.width - 12)
   let originX = min(maxX, max(minX, round(visibleFrame.minX + (visibleFrame.width - targetFrameSize.width) * 0.5)))

   let minY = visibleFrame.minY + 16
   let maxY = max(minY, visibleFrame.maxY - targetFrameSize.height - 16)
   let preferredY = round(visibleFrame.minY + (visibleFrame.height - targetFrameSize.height) * 0.54)
   let originY = min(maxY, max(minY, preferredY))

   nextFrame = NSRect(origin: NSPoint(x: originX, y: originY), size: targetFrameSize)
  } else {
   let deltaH = targetFrameSize.height - nextFrame.height
   nextFrame.origin.y -= deltaH
   nextFrame.size = targetFrameSize

   let minX = visibleFrame.minX + 12
   let maxX = max(minX, visibleFrame.maxX - targetFrameSize.width - 12)
   nextFrame.origin.x = min(maxX, max(minX, nextFrame.origin.x))

   let minY = visibleFrame.minY + 12
   let maxY = max(minY, visibleFrame.maxY - targetFrameSize.height - 12)
   nextFrame.origin.y = min(maxY, max(minY, nextFrame.origin.y))
  }

  guard !nextFrame.equalTo(window.frame) else { return }
  window.setFrame(nextFrame, display: true, animate: false)
 }
 func showWindow() {
  closePopover()
  guard let window else { foregroundRequested=true; return }
  systemDarkMode.syncFromSystem()
  displayBrightness.syncNativeBrightnesses()
  displayFeatures.syncFromSystem()
  configureMainWindowFrame(recenter: false)
  AppIcon.apply()
  NSApp.setActivationPolicy(.regular)
  AppIcon.apply()
  window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps:true)
 }
 func applicationShouldHandleReopen(_ sender:NSApplication, hasVisibleWindows:Bool) -> Bool {
  toggleCenterQuickPanel()
  return true
 }
 func applicationDidBecomeActive(_ notification:Notification) {
  check()
  systemDarkMode.syncFromSystem()
  displayBrightness.syncNativeBrightnesses()
  displayFeatures.syncFromSystem()
 }
 func windowDidBecomeKey(_ notification:Notification) {
  check()
  systemDarkMode.syncFromSystem()
  displayBrightness.syncNativeBrightnesses()
  displayFeatures.syncFromSystem()
 }
 func applicationDidResignActive(_ notification:Notification) {
  if centerQuickPanel?.isVisible == true {
   closeCenterQuickPanel(triggeredByOutsideClick: true)
  }
 }
 func windowWillClose(_ notification:Notification) {
  guard (notification.object as? NSWindow) === window else { return }
  if state.menuBarMode {
   NSApp.setActivationPolicy(.accessory)
   AppIcon.apply()
  }
 }
 func check() {
  let granted = AXIsProcessTrusted()
  state.permissionGranted = granted
  if !granted {
   windowMaximizeShortcut.reset()
   if let t=tap { CGEvent.tapEnable(tap:t,enable:false); CFMachPortInvalidate(t); tap=nil }
   if !cleaningWindows.isEmpty { exitCleaning() }
   state.ready=false; state.status="请开启辅助功能权限，以启用亮度键与清洁"; return
  }
  if let activeTap=tap {
   let enabled=CGEvent.tapIsEnabled(tap:activeTap)
   state.ready=enabled
   state.status=enabled ? "亮度键细调已启用" : "键盘监听未就绪，请重新打开程序"
   return
  }
  let callback:CGEventTapCallBack = { _,type,event,ctx in
   guard let ctx=ctx else{return Unmanaged.passUnretained(event)}
   let app=Unmanaged<ScreenHelperApp>.fromOpaque(ctx).takeUnretainedValue()
   if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
    app.windowMaximizeShortcut.reset()
    if let t=app.tap { CGEvent.tapEnable(tap:t,enable:true) }
    if !app.cleaningWindows.isEmpty { DispatchQueue.main.async { app.exitCleaning() } }
    return Unmanaged.passUnretained(event)
   }
   if !app.cleaningWindows.isEmpty && (type == .keyDown || type == .keyUp || type == .flagsChanged || type.rawValue == 14) {
    app.windowMaximizeShortcut.reset()
    return nil
   }
   if type == .keyDown || type == .keyUp {
    if app.windowMaximizeShortcut.handleKeyEvent(type: type, event: event) {
     return nil
    }
    return Unmanaged.passUnretained(event)
   }
   guard type.rawValue == 14, let e=NSEvent(cgEvent:event), e.subtype.rawValue==8 else {return Unmanaged.passUnretained(event)}
   let key=(e.data1 >> 16) & 0xffff
   guard key==2 || key==3 else{return Unmanaged.passUnretained(event)}
   let modifiers:CGEventFlags=[.maskShift,.maskAlternate,.maskCommand,.maskControl]
   guard event.flags.intersection(modifiers).isEmpty else {return Unmanaged.passUnretained(event)}
   let keyState = (e.data1 & 0x0000_ff00) >> 8
   let isKeyDown = keyState == 0xA
   switch app.displayBrightness.handleBrightnessKey(isUp: key == 2, isKeyDown: isKeyDown, mouseLocation: NSEvent.mouseLocation) {
   case .passToSystemWithFineModifiers:
    event.flags=event.flags.union([.maskShift,.maskAlternate])
    return Unmanaged.passUnretained(event)
   case .consumedByExternalDisplay:
    return nil
   }
  }
  let mask = (CGEventMask(1)<<14) | (CGEventMask(1)<<CGEventType.keyDown.rawValue) | (CGEventMask(1)<<CGEventType.keyUp.rawValue) | (CGEventMask(1)<<CGEventType.flagsChanged.rawValue)
  guard let t=CGEvent.tapCreate(tap:.cgSessionEventTap,place:.headInsertEventTap,options:.defaultTap,eventsOfInterest:mask,callback:callback,userInfo:Unmanaged.passUnretained(self).toOpaque()), let src=CFMachPortCreateRunLoopSource(kCFAllocatorDefault,t,0) else {state.ready=false; state.status="键盘监听未就绪，请检查权限或重新打开程序"; return}
  tap=t; CFRunLoopAddSource(CFRunLoopGetMain(),src,.commonModes); CGEvent.tapEnable(tap:t,enable:true); state.ready=true; state.status="亮度键细调已启用"
 }
 @objc func startCleaning() {
  closePopover()
  guard cleaningWindows.isEmpty, !isExitingCleaning else { return }
  guard AXIsProcessTrusted(), let activeTap=tap, CGEvent.tapIsEnabled(tap:activeTap) else {
   let alert=NSAlert(); alert.messageText="无法进入屏幕清洁模式"; alert.informativeText="键盘拦截尚未启用，请先在系统设置中授权并确认状态为已启用。"; alert.addButton(withTitle:"好")
   if window.isVisible { alert.beginSheetModal(for: window) } else { alert.runModal() }
   return
  }
  let screens=NSScreen.screens
  guard !screens.isEmpty else { return }
  isExitingCleaning = false
  brightnessHUD.hideImmediately()
  cleaningState.hudVisible = true
  cleaningState.background = .black
  setCursorHidden(false)
  NSApp.activate(ignoringOtherApps:true)
  for screen in screens {
   let panel=CleaningWindow(contentRect:screen.frame,styleMask:.borderless,backing:.buffered,defer:false)
   panel.isReleasedWhenClosed=false
   panel.acceptsMouseMovedEvents=true
   panel.backgroundColor = .black
   panel.isOpaque=true
   panel.alphaValue = 0
   panel.level = .screenSaver
   panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.stationary]
   let overlay = NSHostingView(rootView: CleaningOverlayView(state: cleaningState) { [weak self] in
    self?.exitCleaning()
   })
   overlay.frame = NSRect(origin:.zero,size:screen.frame.size)
   overlay.autoresizingMask = [.width, .height]
   panel.contentView = overlay
   cleaningWindows.append(panel)
   panel.makeKeyAndOrderFront(nil)
  }
  if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
   for panel in cleaningWindows { panel.alphaValue = 1 }
  } else {
   NSAnimationContext.runAnimationGroup { context in
    context.duration = 0.24
    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
    for panel in cleaningWindows { panel.animator().alphaValue = 1 }
   }
  }
  cleaningMouseMonitor = NSEvent.addLocalMonitorForEvents(
   matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .leftMouseDown, .rightMouseDown, .scrollWheel]
  ) { [weak self] event in
   self?.revealCleaningHUD()
   return event
  }
  revealCleaningHUD()
 }
 @objc func exitCleaning() {
  guard !isExitingCleaning, !cleaningWindows.isEmpty else { return }
  isExitingCleaning = true
  cleaningHideTimer?.invalidate(); cleaningHideTimer=nil
  if let monitor=cleaningMouseMonitor { NSEvent.removeMonitor(monitor); cleaningMouseMonitor=nil }
  setCursorHidden(false)
  let panels=cleaningWindows
  let cleanup = { [weak self] in
   guard let self else { return }
   self.cleaningWindows.removeAll()
   for panel in panels { panel.orderOut(nil); panel.close() }
   self.isExitingCleaning = false
  }
  if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
   cleanup()
  } else {
   NSAnimationContext.runAnimationGroup({ context in
    context.duration = 0.18
    context.timingFunction = CAMediaTimingFunction(name: .easeIn)
    for panel in panels { panel.animator().alphaValue = 0 }
   }, completionHandler: cleanup)
  }
 }
 func syncAwakeState() {
  state.awake = keepAwake.enabled
  state.awakeSince = keepAwake.startedAt
  state.awakeExpiresAt = keepAwake.expiresAt
  UserDefaults.standard.set(keepAwake.enabled && keepAwake.expiresAt == nil, forKey: "keepAwakeEnabled")
 }
 func toggleAwake(_ enabled: Bool) {
  do {
   if enabled { try keepAwake.start(duration: state.awakeDuration) } else { keepAwake.stop() }
   syncAwakeState()
  } catch {
   syncAwakeState()
   showPowerError(error.localizedDescription)
  }
 }
 func setAwakeDuration(_ duration: TimeInterval?) {
  state.awakeDuration = duration
  UserDefaults.standard.set(duration ?? 0, forKey: "keepAwakeDuration")
  if state.awake {
   toggleAwake(true)
  }
 }
 func activateAwakeWithDuration(_ duration: TimeInterval?) {
  state.awakeDuration = duration
  UserDefaults.standard.set(duration ?? 0, forKey: "keepAwakeDuration")
  toggleAwake(true)
 }
 func showPowerError(_ message: String) {
  showNotice(
   InlineNoticeModel(
    kind: .error,
    title: "屏幕常亮未能开启",
    message: message,
    placement: .screen
   )
  )
 }
 @objc func exitApp(){ NSApp.terminate(nil) }
 func applicationWillTerminate(_ n:Notification){playerMonitor.stop();closePopover();brightnessHUD.hideImmediately();displayBrightness.restoreAllGammaIfNeeded();setCursorHidden(false);keepAwake.stop();timer?.invalidate();if let t=tap {CGEvent.tapEnable(tap:t,enable:false); CFMachPortInvalidate(t)}}
}
if CommandLine.arguments.contains("--test-keep-awake") {
 let controller=KeepAwakeController()
 do {
  try controller.start()
  precondition(controller.enabled && controller.assertions.count == 2)
  try controller.start()
  precondition(controller.assertions.count == 2)
  print("ON: assertions created; idempotent start passed")
  fflush(stdout)
  RunLoop.current.run(until:Date(timeIntervalSinceNow:17))
  let probe=Process(); probe.executableURL=URL(fileURLWithPath:"/usr/bin/pmset"); probe.arguments=["-g","assertions"]
  try probe.run(); probe.waitUntilExit()
  controller.stop(); controller.stop()
  precondition(!controller.enabled && controller.assertions.isEmpty)
  print("OFF: assertions released; idempotent stop passed")
  let offProbe=Process(); offProbe.executableURL=probe.executableURL; offProbe.arguments=probe.arguments
  try offProbe.run(); offProbe.waitUntilExit()
  exit(0)
 } catch { fputs("Keep-awake test failed: \(error)\n", stderr); exit(1) }
}
let iconDiagnostic = CommandLine.arguments.contains("--test-app-icon")
if iconDiagnostic {
 let app=NSApplication.shared
 app.setActivationPolicy(.prohibited)
 guard let icon=AppIcon.load(), !icon.representations.isEmpty else { fputs("Unable to load bundled app icon\n",stderr); exit(1) }
 AppIcon.apply()
 guard let data=app.applicationIconImage.tiffRepresentation else { exit(1) }
 let output=URL(fileURLWithPath:CommandLine.arguments.last!)
 try data.write(to:output)
 print("PASS: runtime application icon loaded directly from bundle and assigned")
 exit(0)
}
let instanceGate: SingleInstance
do {
 let cache=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/com.local.nativebrightness/instance.lock")
 instanceGate=try SingleInstance(lockURL:cache)
} catch { fputs("Unable to initialize single-instance lock: \(error)\n",stderr); exit(1) }
let reopenName=Notification.Name("com.local.nativebrightness.showWindow")
if !instanceGate.acquire() {
 if !CommandLine.arguments.contains("--background") {
  DistributedNotificationCenter.default().postNotificationName(reopenName, object:NSUserName(), userInfo:nil, deliverImmediately:true)
 }
 exit(0)
}
let app=NSApplication.shared
let delegate=ScreenHelperApp()
app.delegate=delegate
delegate.reopenObserver=DistributedNotificationCenter.default().addObserver(forName:reopenName,object:NSUserName(),queue:.main) { [weak delegate] _ in
 delegate?.showCenterQuickPanel()
}
app.setActivationPolicy(.accessory)
app.run()
