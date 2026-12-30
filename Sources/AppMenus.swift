import Cocoa

extension ScreenHelperApp {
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
  guard !cleaning.isActive else { return }
  window.performClose(nil)
 }
 @objc func toggleTheaterModeFromMenu() {
  guard !cleaning.isActive else { return }
  theaterMode.toggle()
 }
 @objc func toggleAwakeFromMenu() {
  guard !cleaning.isActive else { return }
  state.setAwake(!state.awake)
 }
 @objc func toggleSystemDarkModeFromMenu() {
  guard !cleaning.isActive else { return }
  state.setSystemDarkMode(!systemDarkMode.isDark)
 }
 @objc func toggleAutoBrightnessFromMenu() {
  guard !cleaning.isActive, displayFeatures.state.autoBrightness.canToggle else { return }
  state.setAutoBrightness(!displayFeatures.state.autoBrightness.enabled)
 }
 @objc func toggleTrueToneFromMenu() {
  guard !cleaning.isActive, displayFeatures.state.trueTone.canToggle else { return }
  state.setTrueTone(!displayFeatures.state.trueTone.enabled)
 }
 @objc func toggleNightShiftFromMenu() {
  guard !cleaning.isActive, displayFeatures.state.nightShift.canToggle else { return }
  state.setNightShift(!displayFeatures.state.nightShift.enabled)
 }
 @objc func toggleDisplayMirrorFromMenu() {
  guard !cleaning.isActive, displayFeatures.state.displayMirror.canToggle else { return }
  state.setDisplayMirror(!displayFeatures.state.displayMirror.enabled)
 }
 @objc func selectMenuBarVisibilityFromMenu(_ sender: NSMenuItem) {
  guard !cleaning.isActive, let mode = MenuBarVisibilityMode(rawValue: sender.tag) else { return }
  state.setMenuBarVisibility(mode)
 }
 @objc func toggleMenuBarAutoHideFromMenu() {
  guard !cleaning.isActive else { return }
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
  guard !cleaning.isActive else { return }
  state.sleepDisplays()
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
  displayFeatures.syncFromSystem()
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
 func validateMenuItem(_ menuItem:NSMenuItem) -> Bool {
  switch menuItem.action {
  case #selector(toggleTheaterModeFromMenu):
   menuItem.state = state.theaterMode ? .on : .off
   return !cleaning.isActive
  case #selector(toggleAwakeFromMenu):
   menuItem.state = state.awake ? .on : .off
   return !cleaning.isActive
  case #selector(toggleAutoBrightnessFromMenu):
   menuItem.state = displayFeatures.state.autoBrightness.enabled ? .on : .off
   return !cleaning.isActive && displayFeatures.state.autoBrightness.canToggle
  case #selector(toggleTrueToneFromMenu):
   menuItem.state = displayFeatures.state.trueTone.enabled ? .on : .off
   return !cleaning.isActive && displayFeatures.state.trueTone.canToggle
  case #selector(toggleNightShiftFromMenu):
   menuItem.state = displayFeatures.state.nightShift.enabled ? .on : .off
   return !cleaning.isActive && displayFeatures.state.nightShift.canToggle
  case #selector(toggleDisplayMirrorFromMenu):
   menuItem.state = displayFeatures.state.displayMirror.enabled ? .on : .off
   return !cleaning.isActive && displayFeatures.state.displayMirror.canToggle
  case #selector(selectMenuBarVisibilityFromMenu(_:)):
   menuItem.state = (displayFeatures.state.menuBarVisibility.rawValue == menuItem.tag) ? .on : .off
   return !cleaning.isActive
  case #selector(toggleMenuBarAutoHideFromMenu):
   menuItem.state = displayFeatures.state.menuBarVisibility == .alwaysHidden ? .on : .off
   return !cleaning.isActive
  case #selector(sleepDisplaysFromMenu):
   return !cleaning.isActive
  case #selector(startCleaning):
   return state.ready && !cleaning.isActive
  case #selector(closeSettingsWindow):
   return window?.isVisible == true && !cleaning.isActive
  case #selector(toggleSystemDarkModeFromMenu):
   menuItem.state = systemDarkMode.isDark ? .on : .off
   return !cleaning.isActive
  default:
   return true
  }
 }
}
