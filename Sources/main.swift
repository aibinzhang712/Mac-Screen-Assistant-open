import Cocoa
import ApplicationServices
import SwiftUI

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
 let cleaning = CleaningSession()
 lazy var keyboard = KeyboardMonitor(brightness: displayBrightness, maximize: windowMaximizeShortcut, cleaning: cleaning)
 private var deferredNotice: InlineNoticeModel?
 private var pendingMenuBarChange: DispatchWorkItem?
 private var wakeObserver: NSObjectProtocol?
 private var sleepObserver: NSObjectProtocol?
 private var screensAsleep = false
 private var shuttingDown = false
 private var lastControlsRefresh = -Double.infinity
 private var retirePanels: DispatchWorkItem?
 private var resizingScheduled = false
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
 var darkModeSwitchingHintWorkItem: DispatchWorkItem?
 private let menuBarModeDefaultsKey = "menuBarModeEnabled"
 let state = SettingsState()
 let keepAwake = KeepAwakeController()
 let systemDarkMode = SystemDarkModeController()
 let displayBrightness = DisplayBrightnessController()
 let displayFeatures = DisplayFeaturesController()
 let brightnessHUD = ExternalBrightnessHUDController()
 let windowMaximizeShortcut = WindowMaximizeShortcutController()
 let windowMaximizeFeedback = WindowMaximizeFeedback()
 lazy var theaterMode = TheaterModeController(environment: AppTheaterModeEnvironment(app: self))
 lazy var playerMonitor = PlayerFullScreenMonitor(
  isTheaterModeActive: { [weak self] in self?.theaterMode.hasSession ?? false },
  setTheaterMode: { [weak self] enabled in self?.theaterMode.setEnabled(enabled, source: .automatic) }
 )
 lazy var startup = StartupManager(homeURL:FileManager.default.homeDirectoryForCurrentUser,
                                   bundleURL:Bundle.main.bundleURL,
                                   executableURL:Bundle.main.executableURL!)
 func refreshStartup() {
  let status = startup.status
  if state.startup != (status == .enabled) { state.startup = status == .enabled }
  if state.startupSummary != status.detail { state.startupSummary = status.detail }
 }
 func toggleStartup(_ enabled: Bool) {
  do { try startup.setEnabled(enabled); refreshStartup() }
  catch { refreshStartup(); showStartupError(error.localizedDescription) }
 }
 func showNotice(_ notice: InlineNoticeModel) {
  guard state.settingsUpdates.isVisible, window?.isVisible == true, !cleaning.isActive else {
   // A timer or background recovery must never activate the app.
   if notice.kind != .info || deferredNotice == nil {
    deferredNotice = notice
    statusItem?.button?.toolTip = notice.title + " · " + notice.message
   }
   return
  }
  if notice.kind != .info || state.notice == nil { state.notice = notice }
 }
 func presentDeferredNotice() {
  guard !cleaning.isActive, state.settingsUpdates.isVisible, window?.isVisible == true, let notice = deferredNotice else { return }
  deferredNotice = nil
  statusItem?.button?.toolTip = "屏幕助手（左键快速调节，右键菜单）"
  showNotice(notice)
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
     button.toolTip = deferredNotice.map { $0.title + " · " + $0.message } ?? "屏幕助手（左键快速调节，右键菜单）"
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
  let appearance = state.appAppearance.windowAppearance
  popover?.appearance = appearance
  popoverHostingController?.view.appearance = appearance
  centerQuickPanel?.appearance = appearance
  centerQuickPanelHostingController?.view.appearance = appearance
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
  let visible = (statusItem?.button?.window?.screen ?? NSScreen.main)?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
  let width = min(DSLayout.popoverWidth, max(1, floor(visible.width - 24)))
  let limit = min(visible.height, max(240, floor(visible.height - 24)))
  if hosting.rootView.panelWidth != width || hosting.rootView.maxPanelHeight != limit {
   hosting.rootView = MenuBarPopoverView(state: state, panelWidth: width, maxPanelHeight: limit)
  }
  hosting.view.layoutSubtreeIfNeeded()
  let height = min(max(240, ceil(hosting.view.fittingSize.height)), limit)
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
  guard !cleaning.isActive, let button = statusItem?.button else { return }
  closeCenterQuickPanel()
  setSurface(.popover, visible: true)
  refreshVisibleControls()
  let pop = ensurePopover()
  syncPopoverAppearance()
  updatePopoverSize()
  if window?.isVisible != true {
   NSApp.activate(ignoringOtherApps: true)
  }
  pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
  guard pop.isShown else { setSurface(.popover, visible: false); return }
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
  let mouseLocation = NSEvent.mouseLocation
  let screen = (panel.isVisible ? panel.screen : nil) ?? NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
   ?? NSScreen.main
   ?? NSScreen.screens.first
  let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 64, width: 1440, height: 860)
  let maxPanelHeight = min(visibleFrame.height, max(240, floor(visibleFrame.height - 48)))
  let width = min(DSLayout.centerQuickPanelWidth, max(1, floor(visibleFrame.width - 48)))
  if hosting.rootView.panelWidth != width || hosting.rootView.maxPanelHeight != maxPanelHeight {
   hosting.rootView = CenteredQuickControlSurfaceView(state: state, panelWidth: width, maxPanelHeight: maxPanelHeight)
  }
  hosting.view.layoutSubtreeIfNeeded()
  let height = min(max(240, ceil(hosting.view.fittingSize.height)), maxPanelHeight)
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
  guard !cleaning.isActive else { return }
  guard window != nil else { foregroundRequested = true; return }
  lastCenterPanelOutsideCloseAt = 0
  closeStatusBarPopover()
  setSurface(.desktop, visible: true)
  refreshVisibleControls()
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
  if state.desktopUpdates.isVisible { setSurface(.desktop, visible: false) }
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
  guard let closed = notification.object as? NSPopover, closed === popover, !closed.isShown else { return }
  setSurface(.popover, visible: false)
  if let monitor = popoverOutsideClickMonitor {
   NSEvent.removeMonitor(monitor)
   popoverOutsideClickMonitor = nil
  }
 }
 func applicationDidChangeScreenParameters(_ notification: Notification) {
  // The usable frame may change without a display being added or removed.
  schedulePanelLayout()
 }
 func windowDidChangeScreen(_ notification: Notification) {
  guard notification.object as? NSWindow === window else { return }
  schedulePanelLayout()
 }
 func schedulePanelLayout() {
  guard !resizingScheduled else { return }
  resizingScheduled = true
  DispatchQueue.main.async { [weak self] in
   guard let self else { return }
   self.resizingScheduled = false
   self.configureMainWindowFrame(recenter: false)
   if self.popover?.isShown == true { self.updatePopoverSize() }
   if self.centerQuickPanel?.isVisible == true { self.updateCenterQuickPanelFrame() }
  }
 }

 private var controlsVisible: Bool {
  state.settingsUpdates.isVisible || state.desktopUpdates.isVisible || state.popoverUpdates.isVisible
 }

 private func setSurface(_ surface: SettingsState.Surface, visible: Bool) {
  state.setVisible(surface, visible)
  updateRefreshTimer()
  // Keep quick reopens warm, then drop only hidden transient panels. The
  // settings host keeps its scroll position and the model owns the selected tab.
  guard !shuttingDown, !visible, surface != .settings,
        centerQuickPanel != nil || popover != nil else { return }
  retirePanels?.cancel()
  let work = DispatchWorkItem { [weak self] in
   guard let self else { return }
   self.retirePanels = nil
   if !self.state.desktopUpdates.isVisible, self.centerQuickPanel?.isVisible != true {
    self.centerQuickPanel?.contentViewController = nil
    self.centerQuickPanel?.delegate = nil
    self.centerQuickPanel?.close()
    self.centerQuickPanel = nil
    self.centerQuickPanelHostingController = nil
   }
   if !self.state.popoverUpdates.isVisible, self.popover?.isShown != true {
    self.popover?.delegate = nil
    self.popover?.contentViewController = nil
    self.popover = nil
    self.popoverHostingController = nil
   }
  }
  retirePanels = work
  DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: work)
 }

 // Tap disable notifications, explicit rechecks, activation and wake stay immediate.
 // Keep a slower safety check when no control is visible. Cleaning always takes priority.
 private func updateRefreshTimer() {
  guard !shuttingDown, window != nil else { return }
  if screensAsleep && !cleaning.isActive {
   timer?.invalidate()
   timer = nil
   return
  }
  let interval: TimeInterval = (controlsVisible || cleaning.isActive) ? 3 : (state.ready ? 30 : 10)
  if timer?.isValid == true, timer?.timeInterval == interval { return }
  timer?.invalidate()
  let task = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
   guard let self else { return }
   self.check()
   if self.controlsVisible && !self.cleaning.isActive && !self.screensAsleep {
    self.displayFeatures.syncFromSystem()
   }
  }
  task.fireDate = Date().addingTimeInterval(interval)
  task.tolerance = interval * 0.15
  RunLoop.main.add(task, forMode: .common)
  timer = task
 }

 func refreshVisibleControls(force: Bool = false) {
  // Opening a panel can also cause didBecomeActive and didBecomeKey in the same turn.
  let now = ProcessInfo.processInfo.systemUptime
  guard force || now - lastControlsRefresh > 0.15 else { return }
  lastControlsRefresh = now
  check()
  systemDarkMode.syncFromSystem()
  displayBrightness.syncNativeBrightnesses()
  displayBrightness.refreshExternalBrightnesses()
  displayFeatures.syncFromSystem()
 }
 func applicationDidFinishLaunching(_ n:Notification) {
  AppIcon.apply()
  installMenu()
  window=NSWindow(contentRect:NSRect(x:0,y:0,width:DSLayout.mainWindowWidth,height:620),styleMask:[.titled,.closable,.miniaturizable,.fullSizeContentView],backing:.buffered,defer:false)
  state.settingsWindow = window
  window.title="屏幕助手"
  window.titleVisibility = .hidden
  window.titlebarAppearsTransparent=true
  window.isMovableByWindowBackground = true
  window.isOpaque=false; window.backgroundColor = .clear
  window.isReleasedWhenClosed=false; window.delegate=self
  state.systemDarkMode = systemDarkMode.isDark
  AppAppearanceMode.migrateLegacyPreference()
  keyboard.onStatus = { [weak self] status in
   guard let self else { return }
   self.state.permissionGranted = status != .unauthorized
   self.state.ready = status == .ready
   self.state.status = status.message
   self.updateRefreshTimer()
   self.schedulePanelLayout()
  }
  cleaning.onEnded = { [weak self] in
   self?.keyboard.resetKeys()
   self?.updateRefreshTimer()
   self?.presentDeferredNotice()
  }
  systemDarkMode.startObservingAppAppearance(NSApp)
  systemDarkMode.onChange = { [weak self] dark in
   guard let self else { return }
   self.state.systemDarkMode = dark
  }
  systemDarkMode.onSwitchingChange = { [weak self] switching in
   guard let self else { return }
   self.darkModeSwitchingHintWorkItem?.cancel()
   self.darkModeSwitchingHintWorkItem = nil
   if switching {
    let workItem = DispatchWorkItem { [weak self] in
     guard let self, self.systemDarkMode.isSwitching else { return }
     self.state.systemDarkModeSwitching = true
    }
    self.darkModeSwitchingHintWorkItem = workItem
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: workItem)
   } else if self.state.systemDarkModeSwitching {
    self.state.systemDarkModeSwitching = false
   }
  }
  systemDarkMode.onError = { [weak self] error in self?.showSystemDarkModeError(error) }
  state.setSystemDarkMode = { [weak self] enabled in self?.theaterMode.noteUserChange(.appearance); self?.systemDarkMode.setDarkMode(enabled) }
  state.autoBrightness = displayFeatures.state.autoBrightness
  state.trueTone = displayFeatures.state.trueTone
  state.nightShift = displayFeatures.state.nightShift
  state.displayMirror = displayFeatures.state.displayMirror
  state.displayMirrorSummary = displayFeatures.state.displayMirrorSummary
  state.menuBarVisibility = displayFeatures.state.menuBarVisibility
  state.keyboardBacklight = displayFeatures.state.keyboardBacklight
  displayFeatures.onChange = { [weak self] features in
   guard let self else { return }
   let keyboardSupportChanged = self.state.keyboardBacklight.supported != features.keyboardBacklight.supported
   if self.state.autoBrightness != features.autoBrightness { self.state.autoBrightness = features.autoBrightness }
   if self.state.trueTone != features.trueTone { self.state.trueTone = features.trueTone }
   if self.state.nightShift != features.nightShift { self.state.nightShift = features.nightShift }
   if self.state.displayMirror != features.displayMirror { self.state.displayMirror = features.displayMirror }
   if self.state.displayMirrorSummary != features.displayMirrorSummary { self.state.displayMirrorSummary = features.displayMirrorSummary }
   if self.state.menuBarVisibility != features.menuBarVisibility { self.state.menuBarVisibility = features.menuBarVisibility }
   if self.state.keyboardBacklight != features.keyboardBacklight { self.state.keyboardBacklight = features.keyboardBacklight }
   if keyboardSupportChanged { self.schedulePanelLayout() }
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
  state.setAutoBrightness = { [weak self] enabled in self?.theaterMode.noteUserChange(.autoBrightness); self?.displayFeatures.setAutoBrightness(enabled) }
  state.setTrueTone = { [weak self] enabled in self?.theaterMode.noteUserChange(.trueTone); self?.displayFeatures.setTrueTone(enabled) }
  state.setNightShift = { [weak self] enabled in self?.theaterMode.noteUserChange(.nightShift); self?.displayFeatures.setNightShift(enabled) }
  state.setDisplayMirror = { [weak self] enabled in self?.displayFeatures.setDisplayMirror(enabled) }
  state.setMenuBarVisibility = { [weak self] mode in
   self?.theaterMode.noteUserChange(.menuBar)
   self?.applyMenuBarVisibility(mode)
  }
  state.setKeyboardBrightness = { [weak self] value in self?.theaterMode.noteUserChange(.keyboard); self?.displayFeatures.setKeyboardBrightness(value) }
  state.setKeyboardAutoBrightness = { [weak self] enabled in self?.theaterMode.noteUserChange(.keyboard); self?.displayFeatures.setKeyboardAutoBrightness(enabled) }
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
   if !active, self?.theaterMode.hasSession == false {
    DispatchQueue.main.async { [weak self] in self?.playerMonitor.evaluateNow() }
   }
  }
  theaterMode.onManualChange = { [weak self] active in
   self?.playerMonitor.notifyTheaterModeManuallyChanged(isActive: active)
  }
  theaterMode.onNotice = { [weak self] message in
   self?.showNotice(InlineNoticeModel(kind: .warning, title: "观影模式", message: message, placement: .screen))
  }
  state.setTheaterMode = { [weak self] enabled in self?.theaterMode.setEnabled(enabled) }
  state.autoTheaterFullScreen = playerMonitor.isEnabled
  state.setAutoTheaterFullScreen = { [weak self] enabled in
   guard let self else { return }
   self.playerMonitor.isEnabled = enabled
   self.state.autoTheaterFullScreen = enabled
  }
  state.windowMaximizeEnabled = windowMaximizeShortcut.isEnabled
  state.windowMaximizeExclusions = windowMaximizeShortcut.exclusions
  state.setWindowMaximizeExclusions = { [weak self] values in
   self?.windowMaximizeShortcut.exclusions = values
   self?.state.windowMaximizeExclusions = values
  }
  windowMaximizeShortcut.onMaximized = { [weak self] screen in
   guard let self, !self.cleaning.isActive, self.state.ready else { return }
   self.windowMaximizeFeedback.show(on: screen)
  }
  state.setWindowMaximizeEnabled = { [weak self] enabled in
   guard let self else { return }
   self.windowMaximizeShortcut.isEnabled = enabled
   self.state.windowMaximizeEnabled = enabled
   if !enabled { self.windowMaximizeFeedback.hideImmediately() }
  }
  state.openMainWindow = { [weak self] in self?.closePopover(); self?.showWindow() }
  state.setAwake = { [weak self] enabled in self?.theaterMode.noteUserChange(.awake); self?.toggleAwake(enabled) }
  state.setAwakeDuration = { [weak self] duration in self?.theaterMode.noteUserChange(.awake); self?.setAwakeDuration(duration) }
  state.activateAwakeWithDuration = { [weak self] duration in self?.theaterMode.noteUserChange(.awake); self?.activateAwakeWithDuration(duration) }
  state.setStartup = { [weak self] enabled in self?.toggleStartup(enabled) }
  state.setDisplayBrightness = { [weak self] id, value in self?.displayBrightness.setBrightness(for: id, value: value) }
  state.clean = { [weak self] in self?.closePopover(); self?.startCleaning() }
  state.permissions = { [weak self] in self?.closePopover(); self?.openSettings() }
  state.recheck = { [weak self] in self?.keyboard.refresh(userRequested: true) }
  state.quit = { [weak self] in self?.exitApp() }
  displayBrightness.onDisplaysChanged = { [weak self] items in
   if self?.state.displays != items { self?.state.displays = items }
  }
  displayBrightness.onError = displayFeatures.onError
  displayBrightness.onTopologyChanged = { [weak self] in
   guard let self else { return }
   self.windowMaximizeShortcut.cancelPendingRequests()
   self.cleaning.screensChanged()
   self.displayFeatures.syncFromSystem()
   self.schedulePanelLayout()
  }
  displayBrightness.onExternalKeyAdjusted = { [weak self] item in
   guard self?.cleaning.isActive == false else { return }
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
  configureMainWindowFrame(recenter: true)
  var startupError: String?
  do { try startup.repairIfInstalled() } catch { startupError=error.localizedDescription }
  refreshStartup()
  if let message=startupError {
   showStartupError(message)
  }
  let savedDuration = UserDefaults.standard.double(forKey:"keepAwakeDuration")
  state.awakeDuration = savedDuration > 0 ? savedDuration : nil
  if !theaterMode.resumeAtLaunch(automaticSessionIsCurrent: { self.playerMonitor.resumeAutomaticSession() }),
     UserDefaults.standard.bool(forKey: "keepAwakeEnabled") {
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
  updateRefreshTimer()
  sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
   forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main
  ) { [weak self] _ in
   self?.screensAsleep = true
   self?.updateRefreshTimer()
  }
  wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
   forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main
  ) { [weak self] _ in
   self?.screensAsleep = false
   self?.displayBrightness.screensDidWake()
   self?.refreshVisibleControls(force: true)
   self?.updateRefreshTimer()
   self?.cleaning.screensChanged()
   self?.schedulePanelLayout()
  }
  playerMonitor.start()
  if foregroundRequested || !CommandLine.arguments.contains("--background") { showCenterQuickPanel() }
 }
 func applyMenuBarVisibility(_ mode: MenuBarVisibilityMode) {
  pendingMenuBarChange?.cancel()
  pendingMenuBarChange = nil
  if mode.hidesOnDesktop, popover?.isShown == true {
   closeStatusBarPopover()
   let pending = DispatchWorkItem { [weak self] in self?.displayFeatures.setMenuBarVisibility(mode) }
   pendingMenuBarChange = pending
   DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: pending)
  } else {
   displayFeatures.setMenuBarVisibility(mode)
  }
 }
 func configureMainWindowFrame(recenter: Bool = false) {
  guard let window else { return }
  let visibleFrame = (window.screen ?? NSScreen.main)?.visibleFrame
   ?? NSRect(x: 0, y: 64, width: 1440, height: 860)
  let targetContentHeight = min(
   DSLayout.mainWindowHeight, max(1, floor(visibleFrame.height - 24)),
   max(440, floor(visibleFrame.height - 72))
  )
  let contentWidth = min(DSLayout.mainWindowWidth, max(1, floor(visibleFrame.width - 24)))
  let targetFrameSize = window.frameRect(
   forContentRect: NSRect(x: 0, y: 0, width: contentWidth, height: targetContentHeight)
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
  setSurface(.settings, visible: true)
  refreshStartup()
  refreshVisibleControls()
  if hostingView == nil {
   let hosting = NSHostingView(rootView: SettingsView(state: state))
   hosting.sizingOptions = []
   hostingView = hosting
   window.contentView = hosting
  }
  configureMainWindowFrame(recenter: false)
  NSApp.setActivationPolicy(.regular)
  AppIcon.apply()
  window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps:true)
  presentDeferredNotice()
 }
 func applicationShouldHandleReopen(_ sender:NSApplication, hasVisibleWindows:Bool) -> Bool {
  toggleCenterQuickPanel()
  return true
 }
 func applicationDidBecomeActive(_ notification:Notification) {
  guard window != nil else { return }
  refreshVisibleControls()
 }
 func windowDidBecomeKey(_ notification:Notification) {
  refreshVisibleControls()
 }
 func applicationDidResignActive(_ notification:Notification) {
  if centerQuickPanel?.isVisible == true {
   closeCenterQuickPanel(triggeredByOutsideClick: true)
  }
 }
 func windowDidMiniaturize(_ notification: Notification) {
  guard (notification.object as? NSWindow) === window else { return }
  setSurface(.settings, visible: false)
 }
 func windowDidDeminiaturize(_ notification: Notification) {
  guard (notification.object as? NSWindow) === window else { return }
  setSurface(.settings, visible: true)
  refreshVisibleControls()
  presentDeferredNotice()
 }
 func applicationDidHide(_ notification: Notification) {
  setSurface(.settings, visible: false)
 }
 func applicationDidUnhide(_ notification: Notification) {
  if window?.isVisible == true && !window.isMiniaturized {
   setSurface(.settings, visible: true)
   refreshVisibleControls()
   presentDeferredNotice()
  }
 }
 func windowWillClose(_ notification:Notification) {
  guard (notification.object as? NSWindow) === window else { return }
  setSurface(.settings, visible: false)
  if state.menuBarMode {
   NSApp.setActivationPolicy(.accessory)
   AppIcon.apply()
  }
 }
 func check() {
  keyboard.refresh()
 }
 @objc func startCleaning() {
  closePopover()
  guard !cleaning.isActive else { return }
  check()
  guard keyboard.isReady else {
   showNotice(InlineNoticeModel(kind: .warning, title: "无法进入屏幕清洁模式",
                                 message: state.status, placement: .clean))
   showWindow()
   return
  }
  brightnessHUD.hideImmediately()
  windowMaximizeFeedback.hideImmediately()
  keyboard.resetKeys()
  cleaning.begin()
  updateRefreshTimer()
 }
 func syncAwakeState() {
  state.awake = keepAwake.enabled
  state.awakeSince = keepAwake.startedAt
  state.awakeExpiresAt = keepAwake.expiresAt
  // Only the session journal can resume a temporary, theater-owned assertion.
  let temporary = theaterMode.ownsTemporaryAwake
  UserDefaults.standard.set(!temporary && keepAwake.enabled && keepAwake.expiresAt == nil, forKey: "keepAwakeEnabled")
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
 func applicationWillTerminate(_ n:Notification){
  shuttingDown = true
  retirePanels?.cancel()
  playerMonitor.stop()
  closePopover()
  brightnessHUD.hideImmediately()
  windowMaximizeFeedback.hideImmediately()
  displayBrightness.restoreAllGammaIfNeeded()
  pendingMenuBarChange?.cancel()
  if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
  if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
  cleaning.onEnded = nil
  keyboard.stop()
  keepAwake.stop()
  timer?.invalidate()
 }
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
let acquiredInstance: Bool
do {
 let cache=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/com.local.nativebrightness/instance.lock")
 instanceGate=try SingleInstance(lockURL:cache)
 acquiredInstance = try instanceGate.acquire()
} catch { fputs("Unable to initialize single-instance lock: \(error)\n",stderr); exit(1) }
let reopenName=Notification.Name("com.local.nativebrightness.showWindow")
if !acquiredInstance {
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
