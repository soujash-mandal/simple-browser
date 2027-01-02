import AppKit

/// Light or dark, for the whole app. Web pages are told too, and those that have both follow.
@MainActor enum Theme: String, CaseIterable {
  case mac, light, dark
  static let changed = Notification.Name("ThemeChanged")

  static var chosen: Theme {
    get { UserDefaults.standard.string(forKey: "theme").flatMap(Theme.init) ?? .mac }
    set {
      UserDefaults.standard.set(newValue.rawValue, forKey: "theme")
      newValue.use()
      NotificationCenter.default.post(name: changed, object: nil)
    }
  }

  var title: String { self == .mac ? "Same as Mac" : self == .light ? "Light" : "Dark" }

  /// Everything without an appearance of its own follows the app's, and that follows the Mac's if there is none.
  func use() { NSApp.appearance = self == .mac ? nil : NSAppearance(named: self == .light ? .aqua : .darkAqua) }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
  private(set) var browsers: [Browser] = [] // One for each window

  func applicationDidFinishLaunching(_ notification: Notification) {
    NSWindow.allowsAutomaticWindowTabbing = false // The app has its own tabs
    Theme.chosen.use()
    NSApp.mainMenu = makeMenu()
    Plugins.start { [self] in
      let saved = SavedWindow.take()
      if saved.isEmpty { newWindow(nil) }
      for (index, window) in saved.enumerated().reversed() { // The front one last
        newWindow(nil)
        browsers.last?.restore(window, isFront: index == 0)
      }
      NSApp.activate(ignoringOtherApps: true)
    }
  }

  func applicationDidBecomeActive(_ notification: Notification) { browsers.forEach { $0.resumeSuggestions(); $0.showUpdate() } }

  @objc func newWindow(_ sender: Any?) {
    // A little below and to the right of the current window, so both can be seen.
    let from = browsers.first { $0.window === NSApp.mainWindow }?.window
    let browser = Browser(below: from)
    browser.onClosing = { [weak self, weak browser] in // The app quits with its last window, and by then the tabs are gone
      if let self, let browser, browsers.count == 1, SavedWindow.opensLastTabs { _ = SavedWindow.save([browser]) }
    }
    browser.onClose = { [weak self, weak browser] in self?.browsers.removeAll { $0 === browser } }
    browsers.append(browser)
  }

  /// Reached only while a page's question is open, so Cmd+W can still close a tab that keeps asking.
  @objc func closeTab(_ sender: Any?) {
    browsers.first { $0.window.attachedSheet != nil && $0.window.attachedSheet === NSApp.keyWindow }?.closeTab(sender)
  }

  func applicationWillTerminate(_ notification: Notification) {
    if SavedWindow.opensLastTabs, !browsers.isEmpty { _ = SavedWindow.save(browsers) }
    History.shared.saveNow(wait: true)
    SiteIcon.finish()
    VideoDownload.stopAll()
  }

  // MARK: History

  /// Opens a page in a new tab, or in the current one if that is still empty.
  private func open(_ url: URL) {
    guard let browser = NSApp.orderedWindows.lazy.compactMap({ window in self.browsers.first { $0.window === window } }).first ?? browsers.last else { return }
    if !browser.active.isEmpty { browser.newTab(nil) }
    browser.open(url)
    browser.window.makeKeyAndOrderFront(nil)
  }

  @objc private func openFromMenu(_ item: NSMenuItem) { if let url = item.representedObject as? URL { open(url) } }

  @objc func clearHistory(_ sender: Any?) { askToClear(.all) }

  func askToClear(_ part: History.Part) {
    let start = part.start(), pages = start.map(History.shared.count)
    if pages == 0 { browsers.first { $0.window === NSApp.mainWindow }?.showNote("No pages from \(part.name)"); return }
    let alert = NSAlert()
    (alert.messageText, alert.informativeText) = AppDelegate.question(part, pages: pages ?? 0)
    alert.addButton(withTitle: "Clear History").hasDestructiveAction = true
    alert.addButton(withTitle: "Cancel")
    if alert.runModal() == .alertFirstButtonReturn { clear(since: start) }
  }

  static func question(_ part: History.Part, pages: Int) -> (String, String) {
    if part == .all { return ("Clear all history?", "This can't be undone. Saved videos stay, but start from the beginning again. Cookies stay too, so you stay signed in to sites.") }
    return ("Clear the history from \(part.name)?", "This removes \(pages == 1 ? "the page" : "the \(pages.formatted()) pages") you last visited in that time, even if you had also been there earlier. It can't be undone. Older pages, cookies and your places in saved videos stay.")
  }

  /// Without a start, everything. What sites may do and the places in videos have no dates, so those go only with everything.
  func clear(since start: Date?) {
    browsers.flatMap(\.tabs).forEach { $0.isCleared = true }
    SavedWindow.forget()
    ClosedTabs.forget()
    if let start { return History.shared.remove(since: start) }
    History.shared.removeAll()
    NewTabs.forget()
    SitePermissions.forget()
    VideoPlaces.clear()
  }

  /// Fills in the latest pages each time a History menu opens.
  func menuNeedsUpdate(_ menu: NSMenu) {
    if menu.title == ClosedTabs.name { return ClosedTabs.fill(menu, for: browsers.first { $0.window === NSApp.mainWindow } ?? browsers.last) }
    menu.items.filter { $0.action == #selector(openFromMenu) }.forEach(menu.removeItem)
    let place = menu.indexOfItem(withTarget: nil, andAction: #selector(Browser.openHistory(_:))) + 2 // Below Show All History and the line
    for visit in History.shared.recent().prefix(10).reversed() {
      let title = visit.title.isEmpty ? visit.short : visit.title
      let item = NSMenuItem(title: title.count > 60 ? title.prefix(59) + "…" : title, action: #selector(openFromMenu), keyEquivalent: "")
      item.representedObject = visit.url
      item.toolTip = visit.url.absoluteString
      item.image = SiteIcon.known(for: visit.url)
      menu.insertItem(item, at: place)
    }
  }

  private func makeClosedItem() -> NSMenuItem {
    let menu = NSMenu(title: ClosedTabs.name), holder = NSMenuItem(title: ClosedTabs.name, action: nil, keyEquivalent: "")
    menu.delegate = self
    holder.submenu = menu
    return holder
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

  private func item(_ title: String, _ action: Selector, _ key: String, _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
    item.keyEquivalentModifierMask = modifiers
    return item
  }

  // MARK: Theme

  private func makeThemeItem() -> NSMenuItem {
    let menu = NSMenu(title: "Theme"), holder = NSMenuItem(title: "Theme", action: nil, keyEquivalent: "")
    menu.items = Theme.allCases.map { theme in
      let choice = item(theme.title, #selector(chooseTheme(_:)), "")
      choice.representedObject = theme.rawValue
      return choice
    }
    holder.submenu = menu
    return holder
  }

  @objc private func chooseTheme(_ item: NSMenuItem) { if let theme = Self.theme(of: item) { Theme.chosen = theme } }
  private static func theme(of item: NSMenuItem) -> Theme? { (item.representedObject as? String).flatMap(Theme.init) }

  /// Ticks the theme in use.
  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    if item.action == #selector(chooseTheme) { item.state = Self.theme(of: item) == Theme.chosen ? .on : .off }
    return true
  }

  /// The menu of the button with three dots. Its items go to the window in use, as those of the menu bar do.
  func makePluginsMenu(for browser: Browser) -> NSMenu {
    let menu = NSMenu(title: "Extensions")
    menu.autoenablesItems = false
    menu.items = (browser.active.map(Plugins.faces) ?? []).map { face in
      let press = item(face.label, #selector(Browser.pressPlugin(_:)), "")
      press.representedObject = face.id
      press.image = face.icon.map { PluginButton.small($0) }
      press.isEnabled = face.isEnabled
      press.target = browser
      return press
    }
    if !menu.items.isEmpty { menu.addItem(.separator()) }
    menu.addItem(ActionItem("Find Extensions") { [weak browser] in _ = browser?.openTab(Plugins.store, with: nil, inFront: true) })
    let manage = item("Manage Extensions", #selector(Browser.openExtensions(_:)), "")
    manage.target = browser
    menu.addItem(manage)
    return menu
  }

  func makeMoreMenu(for browser: Browser) -> NSMenu {
    let pages = NSMenu(title: "History")
    pages.items = [item("Show All History", #selector(Browser.openHistory(_:)), "y"), .separator()]
    pages.delegate = self
    let history = NSMenuItem(title: "History", action: nil, keyEquivalent: "")
    history.submenu = pages
    let zoom = NSMenuItem(title: "Zoom", action: nil, keyEquivalent: "")
    zoom.view = ZoomRow(browser)
    let new = Update.waiting
    let version = NSMenuItem(title: "Version \(Update.running?.name ?? "")" + (new == nil ? " (Up to Date)" : ""), action: nil, keyEquivalent: "") // Without an action it is grey
    let menu = NSMenu(title: "Menu")
    menu.items = [
      item("New Tab", #selector(Browser.newTab(_:)), "t"),
      item("New Window", #selector(newWindow(_:)), "n"),
      .separator(),
      history,
      makeClosedItem(),
      item("Save to Collection", #selector(Browser.savePage(_:)), "d"),
      item("Bookmark This Page", #selector(Browser.toggleBookmark(_:)), "d", [.command, .shift]),
      item("Hide Bookmarks Bar", #selector(Browser.toggleBookmarksBar(_:)), "b", [.command, .shift]),
      item("Downloads", #selector(showDownloads(_:)), ""),
      item("Clear History…", #selector(clearHistory(_:)), ""),
      .separator(),
      zoom,
      makeThemeItem(),
      .separator(),
      item("Block Ads on This Site", #selector(Browser.toggleAds(_:)), ""),
      browser.makePermissionsItem(),
      .separator(),
      item("Copy Page for AI", #selector(Browser.copyForAI(_:)), "c", [.command, .shift]),
      .separator(),
      item("Settings…", #selector(Browser.openSettings(_:)), ","),
      .separator(),
      version,
    ]
    if Plugins.isSupported {
      let holder = NSMenuItem(title: "Extensions", action: nil, keyEquivalent: "")
      holder.submenu = makePluginsMenu(for: browser)
      menu.insertItem(holder, at: menu.indexOfItem(withTarget: nil, andAction: #selector(Browser.openSettings(_:))))
    }
    if let new {
      let wait = Update.hasToWait
      let update = NSMenuItem(title: "Update to \(new.name)" + (wait ? " After the Download" : ""), action: wait ? nil : #selector(updateApp(_:)), keyEquivalent: "")
      menu.items = [update, .separator()] + menu.items
    }
    return menu
  }

  @objc func updateApp(_ sender: Any?) {
    let waits = Update.hasToWait
    Update.restart(browsers)
    browsers.first { $0.window === NSApp.mainWindow }?.showNote(waits ? "Update once the download is done" : "Couldn't update. Quit the app and open it again.")
  }

  @objc func showDownloads(_ sender: Any?) { VideoLibrary.open() }

  private func makeMenu() -> NSMenu {
    let zoomInToo = item("Zoom In", #selector(Browser.zoomIn(_:)), "=") // The same key without Shift
    zoomInToo.isHidden = true
    zoomInToo.allowsKeyEquivalentWhenHidden = true
    let tabArrows = [("Next Tab", #selector(Browser.nextTab(_:)), NSRightArrowFunctionKey), ("Previous Tab", #selector(Browser.previousTab(_:)), NSLeftArrowFunctionKey)].map { title, action, arrow in
      let key = item(title, action, String(UnicodeScalar(arrow)!), [.command, .option])
      key.isHidden = true
      key.allowsKeyEquivalentWhenHidden = true
      return key
    }
    let tabKeys = (1...9).map { number in // Hidden, as nine more items would only fill the menu
      let key = item("Tab \(number)", #selector(Browser.selectTabByNumber(_:)), String(number))
      key.tag = number
      key.isHidden = true
      key.allowsKeyEquivalentWhenHidden = true
      return key
    }
    let menus: [(String, [NSMenuItem])] = [
      ("Simple Browser", [
        item("About Simple Browser", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
        .separator(),
        item("Settings…", #selector(Browser.openSettings(_:)), ","),
        .separator(),
        item("Hide Simple Browser", #selector(NSApplication.hide(_:)), "h"),
        item("Quit Simple Browser", #selector(NSApplication.terminate(_:)), "q"),
      ]),
      ("File", [
        item("New Window", #selector(newWindow(_:)), "n"),
        item("New Tab", #selector(Browser.newTab(_:)), "t"),
        item("Open Address", #selector(Browser.focusAddress(_:)), "l"),
        item("Save to Collection", #selector(Browser.savePage(_:)), "d"),
        item("Bookmark This Page", #selector(Browser.toggleBookmark(_:)), "d", [.command, .shift]),
        item("Close Tab", #selector(Browser.closeTab(_:)), "w"),
        item("Reopen Closed Tab", #selector(Browser.reopenClosedTab(_:)), "t", [.command, .shift]),
      ]),
      ("Edit", [
        item("Undo", Selector(("undo:")), "z"),
        item("Redo", Selector(("redo:")), "z", [.command, .shift]),
        .separator(),
        item("Cut", #selector(NSText.cut(_:)), "x"),
        item("Copy", #selector(NSText.copy(_:)), "c"),
        item("Paste", #selector(NSText.paste(_:)), "v"),
        item("Select All", #selector(NSText.selectAll(_:)), "a"),
        .separator(),
        item("Copy for AI", #selector(Browser.copyForAI(_:)), "c", [.command, .shift]),
      ]),
      ("View", [
        item("Reload", #selector(Browser.reloadPage(_:)), "r"),
        item("Hide Bookmarks Bar", #selector(Browser.toggleBookmarksBar(_:)), "b", [.command, .shift]),
        item("Block Ads on This Site", #selector(Browser.toggleAds(_:)), ""),
        item("Collections", #selector(Browser.openCollections(_:)), "j"),
        item("Extensions", #selector(Browser.openExtensions(_:)), ""),
        .separator(),
        item("Actual Size", #selector(Browser.resetZoom(_:)), "0"),
        item("Zoom In", #selector(Browser.zoomIn(_:)), "+"),
        zoomInToo,
        item("Zoom Out", #selector(Browser.zoomOut(_:)), "-"),
        .separator(),
        makeThemeItem(),
        .separator(),
        item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
      ]),
      ("History", [
        item("Back", #selector(Browser.goBack(_:)), "["),
        item("Forward", #selector(Browser.goForward(_:)), "]"),
        item("Home", #selector(Browser.goHome(_:)), "h", [.command, .shift]),
        item("Show All History", #selector(Browser.openHistory(_:)), "y"),
        .separator(),
        .separator(),
        makeClosedItem(),
        item("Clear History…", #selector(clearHistory(_:)), ""),
      ]),
      ("Window", [
        item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
        item("Zoom", #selector(NSWindow.performZoom(_:)), ""),
        .separator(),
        item("Go to Open Tab…", #selector(Browser.searchTabs(_:)), "t", .option),
        item("Next Tab", #selector(Browser.nextTab(_:)), "\t", .control),
        item("Previous Tab", #selector(Browser.previousTab(_:)), "\t", [.control, .shift]),
      ] + tabArrows + tabKeys),
    ]
    let main = NSMenu()
    for (title, items) in menus {
      let menu = NSMenu(title: title)
      menu.items = items
      let holder = NSMenuItem()
      holder.submenu = menu
      main.addItem(holder)
      if title == "Window" { NSApp.windowsMenu = menu }
      if title == "History" { menu.delegate = self }
    }
    return main
  }
}
