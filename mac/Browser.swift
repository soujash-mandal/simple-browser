import AppKit
import WebKit

@MainActor final class Tab: NSObject {
  let page: WKWebView
  let view = TabView()
  var icon: NSImage?
  var color: NSColor?, mainColor: NSColor? // At the top of the page and of the site, for the bars
  var iconSite = "" // The site the icon belongs to
  var clicked: (what: String, url: String)? // The last click, for Copy for AI
  var error = ""
  let visited = NSMapTable<WKBackForwardListItem, NSURL>.weakToStrongObjects() // What was added to the history
  var own: (page: OwnPage, view: OwnView)? // While it is at one of the app's own pages
  var typed = "" // An address that could not be opened, kept so it can be corrected
  var request: URLRequest? // The last one for the whole page
  var askedAgain = false
  var chosen: URL? // The address someone asked for, until its page arrives
  var saved: SavedTab? // From before the app quit, until the tab is first selected
  var opener: URL? // The page that opened this tab
  let opened = Date()
  var isCleared = false // The history was cleared, so the pages to go back to are not written to a file any more
  var isAsked = false // Someone wanted this tab, or has used it
  var isStale = false // From before a plugin was turned on again
  var press: NewTabs.Press? // The last click on this page
  var triedTab: Date? // When the page last opened a tab, or tried to
  var isFollowing = false // On its way to what was clicked
  var crashed: Date? // When its page last did
  var stopped = "" // The ad site that the page tried to go to
  var videos: [String: Video] = [:] // One for each frame that has one
  var tracks: [String: Track] = [:] { didSet { (view.playing, view.hasNext) = (track?.playing, track?.hasNext == true) } } // The same for what its tab can play or pause
  var used = Date.distantPast // When it was last in front
  let download = VideoDownload()
  weak var browser: Browser?
  var watching: [NSKeyValueObservation] = []
  var sound: PageSound?
  weak var sheet: NSWindow? // A question from the page that is waiting for an answer

  /// At home, or without a page, and without one that is waiting to load.
  var isEmpty: Bool { ownPage == .home || page.url == nil && saved?.address == nil }

  /// Also before the tab has loaded it.
  var ownPage: OwnPage? { OwnPage(saved?.address ?? page.url) }

  var hasSound: Bool { own == nil ? sound?.isPlaying == true : (own?.view as? CollectionsView)?.hasSound == true }

  /// A video from Collections has a player of its own.
  var isMuted: Bool { own == nil ? sound?.isMuted == true : (own?.view as? CollectionsView)?.player?.isMuted == true }
  func toggleMute() { if let own { (own.view as? CollectionsView)?.player?.mute() } else { sound?.isMuted.toggle() } }

  /// The one that plays, or else the one heard of last.
  var track: Track? { tracks.values.max { a, b in a.playing == b.playing ? a.heard < b.heard : b.playing } }

  /// The one the video tools are for.
  var video: Video? {
    videos.values.max { a, b in
      if a.floating != b.floating { return b.floating }
      return a.playing == b.playing ? a.area < b.area : b.playing
    }
  }

  /// An address failed to open, and the page before it is still there.
  var canReturn: Bool {
    guard !error.isEmpty, let item = page.backForwardList.currentItem else { return false }
    return item.url.absoluteString != typed
  }

  /// Answers the page's question with Cancel.
  func dismissSheet() { if let sheet { sheet.sheetParent?.endSheet(sheet, returnCode: .cancel) } }

  init(_ configuration: WKWebViewConfiguration) {
    page = PageView(frame: .zero, configuration: configuration)
    super.init()
    page.allowsBackForwardNavigationGestures = true
    download.tab = self
  }
}

/// Shows the theme's colour past the ends of a page. WebKit keeps the one it was given, so it is set again when the theme changes.
private final class PageView: WKWebView, Painted {
  override init(frame: CGRect, configuration: WKWebViewConfiguration) {
    super.init(frame: frame, configuration: configuration)
    repaint()
  }
  required init?(coder: NSCoder) { fatalError() }
  func paint() { underPageBackgroundColor = Style.ground }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    PageFullScreen.moved(self)
  }
  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    repaint()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in (self?.navigationDelegate as? Browser)?.update() } // The page may have other colours now
  }
  override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
    super.willOpenMenu(menu, with: event)
    (navigationDelegate as? Browser)?.addTabItem(to: menu, of: self)
  }
}

/// How large pages are in a new tab.
@MainActor enum PageSize {
  static let all = [0.9, 1, 1.25]
  static let changed = Notification.Name("PageSizeChanged")

  static var chosen: Double {
    get { all.first { $0 == UserDefaults.standard.double(forKey: "pageSize") } ?? 1 }
    set {
      UserDefaults.standard.set(newValue, forKey: "pageSize")
      NotificationCenter.default.post(name: changed, object: nil)
    }
  }
}

/// Lets the menu have Ctrl+Tab, Ctrl+Shift+Tab, Cmd+Option+Left and Right, and Cmd+1 to Cmd+9 before the page, which could keep them.
final class BrowserWindow: NSWindow {
  private static let digits: Set<UInt16> = [18, 19, 20, 21, 23, 22, 26, 28, 25, 83, 84, 85, 86, 87, 88, 89, 91, 92] // 1 to 9, also on the number pad

  /// Option+T, which would type a † otherwise.
  static func isTabSearch(_ event: NSEvent) -> Bool {
    event.type == .keyDown && event.modifierFlags.intersection([.command, .shift, .option, .control]) == .option && event.charactersIgnoringModifiers?.lowercased() == "t"
  }
  override func sendEvent(_ event: NSEvent) {
    if BrowserWindow.isTabSearch(event), let browser = delegate as? Browser { return browser.searchTabs(nil) }
    super.sendEvent(event)
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
    let isTabNumber = BrowserWindow.digits.contains(event.keyCode) && modifiers == .command
    let isTabArrow = [123, 124].contains(event.keyCode) && modifiers == [.command, .option]
    if event.keyCode == 48 || isTabNumber || isTabArrow, NSApp.mainMenu?.performKeyEquivalent(with: event) == true { return true }
    return super.performKeyEquivalent(with: event)
  }
}

/// The window, with its tabs.
@MainActor final class Browser: NSObject, NSWindowDelegate, NSMenuItemValidation, WKNavigationDelegate, WKUIDelegate {
  let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 716), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
  let content = ColorView(Style.ground) // The page, or what is shown instead
  private var titleBar: TitleBar!
  private let rowBar = BarView() // Has the address row while the tabs are at the top
  private var titlePlace, rowPlace: NSTitlebarAccessoryViewController!
  let message = NSTextField(wrappingLabelWithString: "")
  let home = HomeView() // In an empty tab
  private(set) var strip: TabStrip!
  private(set) var row: AddressRow!
  let bookmarks = BookmarksBar()
  private var bookmarksPlace: NSTitlebarAccessoryViewController!
  private(set) var tabs: [Tab] = []
  private(set) var active: Tab!
  var onClose: () -> Void = {}, onClosing: () -> Void = {} // After and before the tabs are gone
  private var size = PageSize.chosen
  private var barColor: NSColor?
  var clipboard = NSPasteboard.general
  static var dataStore = WKWebsiteDataStore.default()
  private lazy var panel = VideoPanel(self)
  private(set) lazy var picker = FolderPicker(self)
  private(set) lazy var sitePanel = SitePanel(self)
  private let toast = Toast()
  let suggestions = SuggestionList()
  var typing = "" // What was really typed, without the part that was filled in
  var completion: (text: String, url: URL)? // The visited page that the filled-in address stands for

  init(below other: NSWindow? = nil) {
    super.init()
    window.title = "Simple Browser"
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.minSize = NSSize(width: 430, height: 300)
    window.collectionBehavior = .fullScreenPrimary
    window.backgroundColor = Style.ground
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.titlebarSeparatorStyle = .none
    let bar = NSToolbar() // Empty: it keeps the title bar on screen in full screen
    bar.displayMode = .iconOnly // Or macOS keeps room for names below its buttons
    window.toolbarStyle = TitleBar.style
    window.toolbar = bar

    titleBar = TitleBar(window)
    strip = TabStrip(self)
    strip.onMove = { [weak self] in self?.moveTab($0, to: $1) }
    strip.onLeave = { [weak self] in if let active = self?.active { self?.window.makeFirstResponder(active.page) } }
    row = AddressRow(self)
    bookmarks.onOpen = { [weak self] in self?.openBookmark($0, $1) }
    bookmarks.onMove = { Bookmarks.shared.move($0, to: $1) }
    bookmarks.makeMenu = { [weak self] in self?.bookmarkMenu($0) }
    // The rows are part of the title bar, so macOS keeps them together in full screen.
    titlePlace = addToTitleBar(titleBar, .right, TitleBar.height)
    rowPlace = addToTitleBar(rowBar, .bottom, Style.rowHeight)
    bookmarksPlace = addToTitleBar(bookmarks, .bottom, BookmarksBar.height)
    showBookmarks()

    message.alignment = .center
    message.textColor = Style.dim
    message.translatesAutoresizingMaskIntoConstraints = false
    content.addSubview(message)
    home.logo.onClick = { [weak self] in self?.focusAddress(nil) }
    home.onOpen = { [weak self] in self?.openBookmark($0, $1) }
    home.onAdd = { [weak self] in self?.askForShortcut(in: $0) }
    home.onAddFolder = { [weak self] in self?.askForFolder() }
    home.makeMenu = { [weak self] in self?.shortcutMenu($0) }
    home.frame = content.bounds
    home.autoresizingMask = [.width, .height]
    content.addSubview(home)
    window.contentView = WindowContent(content, strip)
    placeTabs()
    NSLayoutConstraint.activate([
      message.centerXAnchor.constraint(equalTo: content.centerXAnchor),
      message.topAnchor.constraint(equalTo: content.topAnchor, constant: 96),
      message.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor, constant: -48),
    ])
    if let other, !other.styleMask.contains(.fullScreen) {
      window.setFrame(other.frame.offsetBy(dx: 30, dy: -30), display: false)
    } else {
      window.center()
    }
    suggestions.onPick = { [weak self] in self?.open($0.url) }
    window.makeKeyAndOrderFront(nil)
    NotificationCenter.default.addObserver(self, selector: #selector(showPlugins), name: Plugins.changed, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(collectionsChanged), name: Collections.changed, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(bookmarksChanged), name: Bookmarks.changed, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(adsChanged), name: AdBlocker.changed, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(searchEngineChanged), name: SearchEngine.changed, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(showVideoTools), name: Collections.progress, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(pageSizeChanged), name: PageSize.changed, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(placeTabs), name: TabPosition.changed, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(ambientChanged), name: Ambient.changed, object: nil)
    Plugins.opened(self)
    newTab(nil)
  }

  @discardableResult private func addToTitleBar(_ view: NSView, _ side: NSLayoutConstraint.Attribute, _ height: CGFloat) -> NSTitlebarAccessoryViewController {
    let accessory = NSTitlebarAccessoryViewController()
    view.frame.size = NSSize(width: window.frame.width, height: height)
    accessory.automaticallyAdjustsSize = false
    accessory.view = view
    accessory.layoutAttribute = side
    accessory.fullScreenMinHeight = height
    window.addTitlebarAccessoryViewController(accessory)
    return accessory
  }

  /// Without bookmarks there is no bar, and Cmd+Shift+B hides it too.
  private func showBookmarks() {
    let all = Bookmarks.shared.all
    let hides = all.isEmpty || Bookmarks.hidesBar
    if hides { bookmarks.drop() }
    bookmarks.show(all)
    hide(bookmarksPlace, hides)
  }

  private func hide(_ place: NSTitlebarAccessoryViewController, _ hides: Bool) {
    guard place.isHidden != hides else { return }
    let frame = window.frame
    place.isHidden = hides
    if !window.styleMask.contains(.fullScreen), window.frame != frame { window.setFrame(frame, display: true) } // The page makes room, not the window
    fitBars()
  }

  /// The tabs go to the side chosen in Settings. Unless that is the top, the address row moves up beside the window buttons.
  @objc private func placeTabs() {
    let position = TabPosition.chosen, isTop = position == .top
    suggestions.hide()
    panel.hide()
    picker.hide()
    sitePanel.hide()
    row.address.abortEditing()
    strip.position = position
    titlePlace.fullScreenMinHeight = TitleBar.height
    titleBar.fit(window)
    strip.start = isTop ? titleBar.start : position.isSide ? 2 * Style.gap + Style.control : Style.gap // At a side, below the search
    row.start = isTop ? Style.gap : titleBar.start
    for (bar, place) in [(strip, isTop ? titleBar : window.contentView), (row, isTop ? rowBar : titleBar)] as [(NSView, NSView?)] {
      guard let place, bar.superview !== place else { continue }
      place.addSubview(bar, positioned: .below, relativeTo: nil) // Behind the window buttons
      bar.frame = place.bounds
      bar.autoresizingMask = place === window.contentView ? [] : [.width, .height]
    }
    hide(rowPlace, !isTop)
    window.contentView?.needsLayout = true
    window.contentView?.layoutSubtreeIfNeeded()
    window.minSize.width = isTop ? 430 : 520 // The window buttons take some of the address row
    if !window.styleMask.contains(.fullScreen), window.frame.width < window.minSize.width { window.setFrame(NSRect(origin: window.frame.origin, size: NSSize(width: window.minSize.width, height: window.frame.height)), display: true) }
    fitBars()
  }

  @objc private func bookmarksChanged() {
    home.show(for: active)
    showBookmarks()
    showVideoTools()
  }

  // MARK: Tabs

  @objc func newTab(_ sender: Any?) { addTab(makeConfiguration()) }

  /// For a link that someone wants in a new tab. Behind, the tab on screen stays.
  func openTab(_ url: URL, from tab: Tab, inFront: Bool) {
    guard VideoDownload.isWeb(url) else { return }
    let page = tab.page.url
    if AdBlocker.isAd(url, from: page) { return showNote("Blocked a jump to \(url.host ?? "")") }
    let new = addTab(makeConfiguration(), inFront: inFront)
    (new.opener, new.isAsked) = (page, true) // Without chosen, as an ad site that the link leads on to stays blocked
    new.page.load(URLRequest(url: url))
    if inFront { window.makeFirstResponder(new.page) }
    update()
  }

  /// For a plugin. Its own pages need the configuration that comes with it.
  func openTab(_ url: URL?, with own: WKWebViewConfiguration?, inFront: Bool) -> Tab {
    own?.userContentController = WKUserContentController()
    let tab = addTab(own ?? makeConfiguration(), inFront: inFront)
    tab.isAsked = true
    if let url {
      tab.chosen = url
      tab.page.load(URLRequest(url: url))
      if inFront { row.address.abortEditing(); window.makeFirstResponder(tab.page) }
    }
    update()
    return tab
  }

  private func makeConfiguration() -> WKWebViewConfiguration {
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = Browser.dataStore
    configuration.applicationNameForUserAgent = UserAgent.name
    configuration.setURLSchemeHandler(OwnPageLoader.shared, forURLScheme: OwnPage.scheme)
    Plugins.prepare(configuration)
    return configuration
  }

  @discardableResult private func addTab(_ configuration: WKWebViewConfiguration, inFront: Bool = true) -> Tab {
    Describer.add(to: configuration.userContentController)
    Media.prepare(configuration)
    NewTabs.add(to: configuration.userContentController)
    Plugins.add(to: configuration.userContentController)
    AdBlocker.prepare(configuration.userContentController, for: nil)
    configuration.preferences.javaScriptCanOpenWindowsAutomatically = false // Only after a click
    configuration.preferences.isElementFullscreenEnabled = true // For videos
    PageFullScreen.setUp
    let tab = Tab(configuration)
    tab.browser = self
    tab.download.browser = self
    tab.page.navigationDelegate = self
    tab.page.uiDelegate = self
    tab.page.pageZoom = PageSize.chosen
    tab.page.frame = content.bounds
    tab.page.autoresizingMask = [.width, .height]
    content.addSubview(tab.page)
    let changed: @Sendable (Plugins.Change?) -> Void = { [weak self, weak tab] what in
      MainActor.assumeIsolated {
        if let tab, let what { Plugins.changed(tab, what) }
        self?.update()
      }
    }
    tab.watching = [
      tab.page.observe(\.title) { _, _ in changed(.title) },
      tab.page.observe(\.url) { _, _ in changed(.url) },
      tab.page.observe(\.isLoading) { _, _ in changed(.loading) },
      tab.page.observe(\.canGoBack) { _, _ in changed(nil) },
      tab.page.observe(\.canGoForward) { _, _ in changed(nil) },
    ]
    tab.sound = PageSound(tab.page) { [weak self] in self?.update() }
    tab.view.onSelect = { [weak self, weak tab] in if let tab { self?.select(tab) } }
    tab.view.onClose = { [weak self, weak tab] in if let tab { self?.closeTogether(tab) } }
    tab.view.onMute = { [weak self, weak tab] in tab?.toggleMute(); self?.update() }
    tab.view.onOrder = { [weak tab] order in if let tab { Media.run(order, in: tab) } }
    tabs.append(tab)
    strip.tabs = tabs.map(\.view)
    Plugins.opened(tab)
    if inFront { select(tab) } else { update() }
    return tab
  }

  func select(_ tab: Tab) {
    strip.unpick()
    panel.hide()
    picker.hide()
    sitePanel.hide()
    let old = active
    if old !== tab, let full = old?.page.window, full !== window { full.cancelOperation(nil) } // Or its video stays over this tab
    active = tab
    old?.used = Date()
    tab.used = Date()
    Plugins.selected(tab, after: old)
    suggestions.hide()
    row.address.abortEditing()
    window.makeFirstResponder(nil) // Or macOS gives the keys of a view that gets hidden to the address, with the old tab's address in it
    let saved = tab.saved
    if let saved { load(saved) }
    update()
    if let own = tab.own { focus(own.view) }
    else if tab.ownPage == .home || tab.page.url == nil && saved?.address == nil { focusAddress(nil) }
    else { window.makeFirstResponder(tab.page) }
    if !home.isHidden { home.logo.play() }
  }

  /// Puts back the tabs from before the app quit. Each page loads when its tab is first selected.
  func restore(_ saved: SavedWindow, isFront: Bool) {
    if let frame = saved.frame, NSScreen.screens.contains(where: { $0.visibleFrame.insetBy(dx: 40, dy: 40).intersects(frame) }) { window.setFrame(frame, display: true) }
    for (index, old) in saved.tabs.enumerated() {
      if index > 0 { newTab(nil) }
      let tab = tabs[index]
      tab.saved = old
      tab.icon = SiteIcon.known(for: old.address)
      tab.iconSite = old.address?.host ?? ""
    }
    select(tabs[min(max(saved.active, 0), tabs.count - 1)])
    if saved.isFullScreen, isFront { window.toggleFullScreen(nil) }
  }

  /// In the active tab.
  private func load(_ saved: SavedTab) {
    defer { active.saved = nil } // Until then, nothing here counts as a visit
    active.page.pageZoom = saved.zoom
    guard let address = saved.address else { return }
    if let state = saved.state {
      active.chosen = address
      active.page.interactionState = state
    }
    let list = active.page.backForwardList
    guard let item = list.currentItem else { return load(address) }
    for item in list.backList + [item] + list.forwardList { active.visited.setObject(item.url as NSURL, forKey: item) } // These were visits before
  }

  /// Reloads the active tab in a new page, as WebKit doesn't let a plugin that was turned on again send anything to the pages from before.
  private func renew(_ old: Tab) {
    guard old === active, let index = tabs.firstIndex(where: { $0 === old }) else { return }
    let tab = addTab(makeConfiguration(), inFront: false)
    var saved = SavedTab(old)
    if old.isCleared { saved.state = nil }
    (tab.saved, tab.icon, tab.iconSite, tab.opener, tab.isAsked) = (saved, old.icon, old.iconSite, old.opener, old.isAsked)
    tab.sound?.isMuted = old.sound?.isMuted == true
    moveTab(tabs.count - 1, to: index)
    select(tab)
    close(old)
  }

  func close(_ tab: Tab) {
    guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
    tab.dismissSheet()
    PageFullScreen.close(tab.page)
    if tabs.count == 1 { return window.close() }
    tabs.remove(at: index)
    Plugins.closed(tab)
    tab.watching = []
    tab.own?.view.stop()
    tab.own?.view.removeFromSuperview()
    tab.page.removeFromSuperview() // The last thing that holds on to the page, so this also stops its sound
    strip.tabs = tabs.map(\.view)
    if tab === active { select(tabs[min(index, tabs.count - 1)]) } else { update() }
  }

  /// With the others that are picked. The active one goes last, so that none of them comes to the front and loads.
  private func closeTogether(_ tab: Tab) {
    let views = strip.together(with: tab.view), all = tabs.filter { views.contains($0.view) }
    for tab in all.filter({ $0 !== active }) + all.filter({ $0 === active }) {
      if tabs.count > 1 { ClosedTabs.add(tab, in: self) } // The last one counts as the window
      close(tab)
    }
  }

  @objc func reopenClosedTab(_ sender: Any?) { ClosedTabs.reopen(in: self) }

  /// It loads as it is selected, as after an update.
  func reopen(_ saved: SavedTab, icon: NSImage?, at index: Int?) {
    let tab = addTab(makeConfiguration(), inFront: false)
    (tab.saved, tab.icon, tab.iconSite, tab.isAsked) = (saved, icon, saved.address?.host ?? "", true)
    if let index, index < tabs.count - 1 { moveTab(tabs.count - 1, to: index) }
    window.makeKeyAndOrderFront(nil)
    select(tab)
  }

  /// In the search above the tabs at a side, and else in a list over this window. Both find the tabs of all windows. Not over a question or a video that fills the screen.
  @objc func searchTabs(_ sender: Any?) {
    guard window.attachedSheet == nil, active.page.window === window else { return }
    suggestions.hide()
    panel.hide()
    picker.hide()
    sitePanel.hide()
    if strip.position.isSide { return strip.toggleSearch(last: tabs.filter { $0 !== active }.max { $0.used < $1.used }?.view) }
    TabSearch.shared.open(over: self)
  }

  private func moveTab(_ from: Int, to: Int) {
    tabs.insert(tabs.remove(at: from), at: to)
    Plugins.moved(tabs[to], from: from, in: self)
    strip.tabs = tabs.map(\.view)
    update()
  }

  @objc func closeTab(_ sender: Any?) { closeTogether(active) }
  @objc func nextTab(_ sender: Any?) { step(1) }
  @objc func previousTab(_ sender: Any?) { step(-1) }

  /// Cmd+1 to Cmd+8 go to that tab, and Cmd+9 to the last one.
  @objc func selectTabByNumber(_ sender: NSMenuItem) {
    let index = sender.tag == 9 ? tabs.count - 1 : sender.tag - 1
    if tabs.indices.contains(index), tabs[index] !== active { select(tabs[index]) }
  }

  private func step(_ by: Int) {
    let index = tabs.firstIndex { $0 === active }!
    select(tabs[(index + by + tabs.count) % tabs.count])
  }

  private var hasPage: Bool { !active.isEmpty || !active.error.isEmpty }
  private var hasSite: Bool { hasPage && active.own == nil }

  /// Adds the tab's page to the history, also when a site changes its address without loading a new page.
  /// Going back, reloading, and a site that keeps changing one page's address don't count as visits.
  private func remember(_ tab: Tab, loaded: Bool = false) {
    guard tab.saved == nil, tab.error.isEmpty, let url = tab.page.url, let item = tab.page.backForwardList.currentItem, item.url == url else { return }
    let title = tab.page.title ?? ""
    let known = tab.visited.object(forKey: item) as URL?
    if known == nil || (loaded && known != url) {
      tab.visited.setObject(url as NSURL, forKey: item)
      History.shared.visit(url, title: title)
    } else if known == url, !title.isEmpty || !tab.page.isLoading {
      History.shared.setTitle(title, for: url)
    }
  }

  /// The old colours stay until the new page has some.
  private func showColor() {
    let isHome = !home.isHidden, hasPage = !isHome && !active.page.isHidden
    let shown = isHome ? Backdrop.chosen.top : hasPage ? active.color : nil, main = hasPage ? active.mainColor : nil
    if shown != barColor {
      barColor = shown
      for case let bar as ColorView in [strip, row, bookmarks, window.contentView] { bar.color = BarColor.fit(shown, isHome ? 100 : Ambient.chosen) }
    }
    if strip.main != main { strip.main = main }
  }

  @objc private func ambientChanged() {
    barColor = nil
    for case let bar as ColorView in [strip, row, bookmarks, window.contentView] { bar.color = Style.ground }
    strip.showMain()
    showColor()
  }

  @objc private func readColor() {
    guard let active, !active.page.isHidden else { return }
    BarColor.read(active.page, icon: active.icon) { [weak self, weak active] color, main in
      guard let self, let active, active.color != color || active.mainColor != main else { return }
      (active.color, active.mainColor) = (color, main)
      if active === self.active { showColor() }
    }
  }

  func update() {
    guard let active else { return }
    for (index, tab) in tabs.enumerated() {
      remember(tab)
      tab.download.follow(tab)
      fitOwnView(tab)
      let own = tab.ownPage, title = own?.title ?? tab.saved?.title ?? tab.page.title ?? ""
      tab.view.address = (tab.saved?.address ?? tab.page.url).map { ($0.host ?? "") + $0.path } ?? ""
      tab.view.show(!title.isEmpty ? title : (tab.saved?.address ?? tab.page.url)?.host ?? "New Tab", icon: tab.isEmpty ? Style.logo : own?.icon ?? tab.icon, selected: tab === active, hasSound: tab.hasSound, isMuted: tab.isMuted)
      tab.view.line.isHidden = tab === active || index + 1 == tabs.count || tabs[index + 1] === active
      tab.page.isHidden = tab !== active || tab.isEmpty || !tab.error.isEmpty || tab.own != nil
    }
    window.title = active.view.title.stringValue
    message.stringValue = active.error
    let wasHome = !home.isHidden
    home.isHidden = !active.isEmpty || !active.error.isEmpty
    if wasHome, home.isHidden, row.address.currentEditor()?.string.isEmpty == true { // Back or Forward, and nothing was typed
      row.address.abortEditing()
      if let own = active.own { focus(own.view) } else { window.makeFirstResponder(active.page) }
    }
    let isArriving = !wasHome && !home.isHidden && active.ownPage == .home
    if isArriving { row.address.abortEditing() } // macOS gave it the keys when the page was hidden, with the old address
    home.show(for: active)
    row.back.isEnabled = canGoBack
    row.forward.isEnabled = active.page.canGoForward
    row.reload.isLoading = active.page.isLoading
    if row.address.currentEditor() == nil { // Not while an address is being typed
      row.address.stringValue = !active.typed.isEmpty ? active.typed : active.isEmpty ? "" : active.page.url?.absoluteString ?? ""
      if isArriving { focusAddress(nil) }
    }
    showColor()
    readColor()
    NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(readColor), object: nil)
    perform(#selector(readColor), with: nil, afterDelay: 1.5) // Many sites fill their page only then
    showIcon()
    showUpdate()
    bookmarks.show(Bookmarks.shared.all) // An icon may have arrived
    showVideoTools()
    showPlugins()
  }

  // MARK: Plugins

  @objc func showPlugins() {
    guard let active else { return }
    row.showPlugins(Plugins.faces(for: active))
    Plugins.showStoreButton(in: active)
  }
  @objc func openPlugins(_ sender: Any?) {
    if let menu = (NSApp.delegate as? AppDelegate)?.makePluginsMenu(for: self) { show(menu, under: row.pluginsButton) }
  }
  @objc func pressPlugin(_ sender: Any?) {
    suggestions.hide()
    panel.hide()
    picker.hide()
    sitePanel.hide()
    if let id = (sender as? PluginButton)?.id ?? (sender as? NSMenuItem)?.representedObject as? String { Plugins.press(id, in: self) }
  }

  // MARK: The app's own pages

  /// In the active tab, so Back leads to the page that was there. At home already, it starts afresh, so the click shows.
  @objc func goHome(_ sender: Any?) {
    let wasHome = !home.isHidden
    go(to: OwnPage.home.url)
    home.open = nil
    if wasHome { home.logo.play() } // Else it did as it appeared
    focusAddress(nil)
  }

  @objc func openHistory(_ sender: Any?) { show(.history) }
  @objc func openCollections(_ sender: Any?) { showNew(.collections) } // There can be many, each at its own folder or site
  @objc func openExtensions(_ sender: Any?) { show(.extensions) }
  @objc func openSettings(_ sender: Any?) { show(.settings) }
  func openSettings(of site: String) { show(.site(site)) }

  /// For what open pages load from now on. What they show already changes with a reload.
  @objc private func adsChanged() {
    for tab in tabs where VideoDownload.isWeb(tab.page.url) { AdBlocker.prepare(tab.page.configuration.userContentController, for: tab.page.url) }
  }

  /// In the tab that has it already, or else in a new or empty one.
  private func show(_ own: OwnPage) {
    if let tab = tabs.first(where: { $0.ownPage == own }) {
      tab.error = ""
      tab.typed = ""
      return select(tab)
    }
    showNew(own)
  }

  /// In a new or empty tab, also when another has it already.
  private func showNew(_ own: OwnPage) {
    if !active.isEmpty { newTab(nil) }
    go(to: own.url)
  }

  /// Adds the view of the own page that the tab is at, and takes it away when the tab moves on.
  private func fitOwnView(_ tab: Tab) {
    let page = tab.error.isEmpty && !tab.isEmpty ? OwnPage(tab.page.url) : nil
    if page != tab.own?.page {
      tab.own?.view.stop()
      tab.own?.view.removeFromSuperview()
      tab.own = page.map { ($0, makeView(for: $0)) }
      if let view = tab.own?.view {
        view.frame = content.bounds
        view.autoresizingMask = [.width, .height]
        content.addSubview(view)
        if tab === active, row.address.currentEditor() == nil { focus(view) }
      } else if tab === active, row.address.currentEditor() == nil {
        window.makeFirstResponder(tab.page)
      }
    }
    tab.own?.view.isHidden = tab !== active
  }

  private func makeView(for page: OwnPage) -> OwnView {
    switch page {
    case .home: preconditionFailure("It looks like an empty tab")
    case .collections: return CollectionsView(self)
    case .extensions: return ExtensionsView(self)
    case .settings: return SettingsView(self)
    case .site(let site): return SiteSettingsView(self, site)
    case .history:
      let view = HistoryView()
      view.onOpen = { [weak self] url, newTab in
        guard let self else { return }
        if newTab { self.newTab(nil) }
        open(url)
      }
      return view
    }
  }

  func bringToFront(_ view: OwnView) {
    guard let tab = tabs.first(where: { $0.own?.view === view }) else { return }
    if tab !== active { select(tab) }
    window.makeKeyAndOrderFront(nil)
  }

  private func focus(_ view: OwnView) {
    if row.address.window?.isKeyWindow == true { window.makeKey() } // In full screen, the address has a window of its own
    view.focus()
  }

  /// While a saved video is open in the active tab.
  private var player: CollectionsView? { (active.own?.view as? CollectionsView).flatMap { $0.player == nil ? nil : $0 } }

  func playSaved(_ file: URL) {
    guard let video = VideoLibrary.video(at: file) else { return showNote("That file isn't there any more") }
    active.page.pauseAllMediaPlayback(completionHandler: nil) // Not two sounds at once
    show(.collections)
    (active.own?.view as? CollectionsView)?.play(video)
  }

  // MARK: Collections

  /// The web page on screen, unless another one is on its way.
  var webPage: URL? {
    guard active.own == nil, active.error.isEmpty, pending == nil, let url = active.page.url, VideoDownload.isWeb(url) else { return nil }
    return url
  }

  /// The page's video, if it is on this Mac already.
  private var downloaded: CollectionItem? { webPage.flatMap { Collections.shared.downloaded($0, title: VideoInfo.clean(active.page.title ?? "")) } }

  /// For a saved video whose page's picture isn't known yet. Only while that page is open anyway.
  func findPicture(for tab: Tab) {
    guard tab.own == nil, tab.error.isEmpty, !tab.page.isLoading, let url = tab.page.url, VideoDownload.isWeb(url), let link = Collections.shared.item(for: url)?.link, link.hasVideo, link.marks == nil else { return }
    let page = tab.page
    Task { await Collections.shared.complete(link, from: page) }
  }

  /// Saves at once, and asks for its folders. For a page that is saved already, it only shows them.
  @objc func savePage(_ sender: Any?) {
    guard let url = webPage else { return }
    let store = Collections.shared, button = row.save
    if closesPicker(button) { return }
    if let item = store.item(for: url) { return picker.open(for: item, isNew: false, under: button) }
    let link = store.save(url, title: VideoInfo.clean(active.page.title ?? ""), hasVideo: active.video != nil || Collections.youTubeID(url) != nil)
    if let item = store.link(link.id) { picker.open(for: item, isNew: true, under: button) }
    let page = active.page
    Task { await store.complete(link, from: page) }
  }

  /// For a card.
  func openPicker(for item: CollectionItem, under view: NSView) { if !closesPicker(view) { picker.open(for: item, isNew: false, under: view, isCard: true) } }

  /// If the click was only to close it.
  private func closesPicker(_ button: NSView) -> Bool {
    suggestions.hide()
    panel.hide()
    let wasOpen = picker.isOpen
    picker.hide()
    sitePanel.hide()
    if picker.button === button, wasOpen || ProcessInfo.processInfo.systemUptime - picker.closedAt < 0.3 { return true }
    if NSApp.mainWindow !== window { window.makeKeyAndOrderFront(nil) }
    return false
  }

  @objc func openSiteCollection(_ sender: Any?) {
    if let site = webPage.map(VideoLibrary.site), Collections.shared.has(site) { openCollection(site) } else { openCollections(sender) }
  }

  func openCollection(_ site: String) {
    showNew(.collections)
    (active.own?.view as? CollectionsView)?.choose(site)
  }

  @objc private func collectionsChanged() {
    for tab in tabs { tab.download.forgetLostFile(); findPicture(for: tab) }
    showVideoTools()
    picker.refresh()
  }

  // MARK: Addresses

  /// The icon at the start of the address field shows at home and while someone types, and belongs to the address that is in it. An empty field and a search have the search engine's logo.
  func showIcon() {
    let shown = row.address.currentEditor()?.string ?? row.address.stringValue, engine = SearchEngine.chosen
    var isSearch = false
    if let url = active.page.url, OwnPage(url) == nil, shown == url.absoluteString, url.host == active.iconSite, let icon = active.icon {
      row.icon.image = icon
    } else {
      let url = typedURL(shown)
      isSearch = url?.absoluteString.hasPrefix(engine.address) ?? true
      row.icon.image = OwnPage(url)?.icon ?? (isSearch ? engine.logo : SiteIcon.known(for: url))
    }
    let isTyping = row.address.currentEditor() != nil && shown != active.page.url?.absoluteString
    row.showsSite = !isTyping && !active.isEmpty && active.ownPage == nil
    row.icon.toolTip = isSearch ? "Searches with \(engine.title)" : nil
  }

  @objc private func searchEngineChanged() {
    row.showEngine()
    showIcon()
  }

  /// What the address field stands for: an address, or else a search. Nothing if it is empty.
  private func typedURL(_ text: String) -> URL? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return completion?.text == text ? completion?.url : Browser.address(from: text) ?? Browser.search(for: text)
  }

  @objc func openAddress(_ sender: Any?) { if let url = typedURL(row.address.stringValue) { open(url) } }

  func openAddressInNewTab() {
    guard let url = typedURL(row.address.stringValue) else { return }
    if OwnPage(url) ?? .home == .home { newTab(nil) } // The others find a tab themselves
    open(url)
  }

  func open(_ url: URL) { if let own = OwnPage(url), own != .home { show(own) } else { go(to: url) } }

  /// In the active tab.
  private func go(to url: URL) {
    suggestions.hide()
    row.address.abortEditing()
    window.makeFirstResponder(active.page)
    completion = nil
    active.error = ""
    active.typed = ""
    load(url)
    update()
  }

  private func load(_ url: URL) {
    active.chosen = url
    active.page.load(URLRequest(url: url))
  }

  static func search(for text: String) -> URL? {
    let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~") // All else is encoded, also + and &
    guard !text.isEmpty, let query = text.addingPercentEncoding(withAllowedCharacters: plain) else { return nil }
    return URL(string: SearchEngine.chosen.address + query)
  }

  /// For the address field, where a plain word is a search. It is an address with a dot, a port or a slash after it.
  static func address(from text: String) -> URL? {
    let word = #"[\p{L}\p{M}\p{N}_-]+"#, name = #"(?![\d.]+(?:[:/?#]|$))"# + word // Not a number, such as 3.14 or 24/7
    let host = #"\[[0-9a-f:.]+\]|\d{1,3}(?:\.\d{1,3}){3}|localhost|\#(name)(?:\.\#(word))+\.?|\#(name)(?=:\d|/)"#
    let form = #"^(?:https?://|\#(OwnPage.scheme)://|(?!mailto:)(?:[^\s@/?#]+@)?(?:\#(host))(?::\d{1,5})?(?:[/?#]|$))"#
    return text.range(of: form, options: [.regularExpression, .caseInsensitive]) == nil ? nil : url(from: text)
  }

  /// Nothing if the text is not an address. It never searches.
  static func url(from text: String) -> URL? {
    guard !text.contains(where: \.isWhitespace) else { return nil }
    if text.range(of: "^[a-z][a-z0-9+.-]*://", options: [.regularExpression, .caseInsensitive]) != nil { // Not one further on, as in example.com/?to=https://example.org
      if let own = OwnPage(URL(string: text)) { return own.url }
      guard let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased()), url.host?.isEmpty == false else { return nil }
      return url
    }
    guard let host = URL(string: "http://" + text)?.host, !host.isEmpty else { return nil }
    let local = host == "localhost" || host.hasSuffix(".localhost") || host.contains(":") || host.range(of: #"^\d+(\.\d+){3}$"#, options: .regularExpression) != nil
    return URL(string: (local ? "http://" : "https://") + text)
  }

  @objc func focusAddress(_ sender: Any?) {
    // In full screen, macOS moves the title bar to a window of its own.
    row.address.window?.makeKey()
    row.address.selectText(nil)
  }

  @objc func copyForAI(_ sender: Any?) {
    let tab = active!
    Task {
      var result = "Couldn't copy"
      if let text = await Describer.describe(tab) {
        clipboard.clearContents()
        clipboard.setString(text, forType: .string)
        result = "Copied, about \((text.utf16.count + 39) / 40 * 10) tokens" // About 4 characters each
      }
      showNote(result)
    }
  }

  /// Looked for whenever the window changes or is used again, so it needs no timer.
  func showUpdate() { row.showUpdate(Update.waiting?.name) }
  @objc func updateApp(_ sender: Any?) { (NSApp.delegate as? AppDelegate)?.updateApp(sender) }

  /// Opens the menu under its button, with their right edges in line.
  @objc func openMenu(_ sender: Any?) {
    if let menu = (NSApp.delegate as? AppDelegate)?.makeMoreMenu(for: self) { show(menu, under: row.menuButton) }
  }

  @objc func openSitePanel(_ sender: Any?) {
    suggestions.hide()
    panel.hide()
    picker.hide()
    let wasOpen = sitePanel.isOpen
    sitePanel.hide()
    if wasOpen || ProcessInfo.processInfo.systemUptime - sitePanel.closedAt < 0.3 { return } // The click was only to close it
    if NSApp.mainWindow !== window { window.makeKeyAndOrderFront(nil) }
    if let page = webPage { sitePanel.open(for: page, under: row.site) }
  }

  private func show(_ menu: NSMenu, under button: NSButton) {
    suggestions.hide()
    if NSApp.mainWindow !== window { window.makeKeyAndOrderFront(nil) } // The menu is about this window
    menu.update() // A tick makes it wider
    menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.maxX - menu.size.width, y: button.bounds.maxY + Style.gap), in: button)
  }

  // MARK: Video tools

  /// The buttons for what the page has. The one for downloads is also there while one runs or has a result that wasn't seen.
  @objc func showVideoTools() {
    guard let active else { return }
    let item = downloaded, download = pageDownload
    switch download.state {
    case .saving(_, let progress): row.download.mark = .progress(progress)
    case .finishing: row.download.mark = .progress(1)
    case .saved where !download.isSeen: row.download.mark = .done
    case .failed where !download.isSeen: row.download.mark = .failed
    default: row.download.mark = item == nil ? .none : .done
    }
    var tip = item?.video?.downloadedText ?? "Download (⌥D)"
    if case .saving(let choice, let progress) = download.state { tip = "\(choice.name): \(VideoPanel.text(progress, download.timeLeft))" }
    if row.download.toolTip != tip { row.download.toolTip = tip }
    let page = webPage, site = page.map(VideoLibrary.site)
    let hasVideo = active.video != nil && active.own == nil && active.error.isEmpty
    row.show(video: hasVideo || panel.shownTab != nil, download: hasVideo || row.download.mark != .none || isShowing(download),
             save: page != nil, isSaved: page.flatMap(Collections.shared.item) != nil, collection: site.flatMap { Collections.shared.has($0) ? $0 : nil }, isMarked: page.flatMap(Bookmarks.shared.bookmark) != nil)
    if panel.shownDownload === active.download, download.isAboutThisPage { panel.item = item ?? page.flatMap(Collections.shared.item) }
    panel.refresh()
    sitePanel.refresh()
  }

  /// The tab's own, or the one that replaces or saves this page's video for its card.
  private var pageDownload: VideoDownload {
    let card = webPage.flatMap(Collections.shared.item)?.link.flatMap { Collections.shared.downloads[$0.id] }
    return !active.download.isRunning && card?.isRunning == true ? card! : active.download
  }

  /// Shows the qualities in place of what the panel has now.
  func replaceQuality(of item: CollectionItem) {
    guard let button = panel.button, let link = item.link ?? webPage.map({ Collections.shared.save($0, title: item.title, hasVideo: true) }) else { return }
    panel.hide()
    panel.open(Collections.shared.download(link, in: self), for: Collections.shared.link(link.id), under: button, withKeys: false)
    showVideoTools()
  }

  func isShowing(_ download: VideoDownload) -> Bool { panel.shownDownload === download }

  @objc func openVideoPanel(_ sender: Any?) {
    if !closesPanel(row.video) { panel.open(for: active, under: row.video); showVideoTools() }
  }

  @objc func openDownload(_ sender: Any?) { openDownload() }

  private func openDownload(withKeys: Bool = false) {
    if closesPanel(row.download) { return }
    let item = downloaded, download = pageDownload
    if case .idle = download.state, item == nil { download.look(picks: true) }
    download.isSeen = true
    row.layoutSubtreeIfNeeded()
    panel.open(download, for: download.isAboutThisPage ? item ?? webPage.flatMap(Collections.shared.item) : nil, under: row.download, withKeys: withKeys)
    showVideoTools()
  }

  /// For a card.
  func openPanel(for download: VideoDownload, of item: CollectionItem, under view: NSView) {
    if !closesPanel(view) { panel.open(download, for: item, under: view, withKeys: false) }
  }

  /// If the click was only to close the panel under that button.
  private func closesPanel(_ button: NSView) -> Bool {
    suggestions.hide()
    let wasOpen = panel.isOpen
    panel.hide()
    picker.hide()
    sitePanel.hide()
    if panel.button === button, wasOpen || ProcessInfo.processInfo.systemUptime - panel.closedAt < 0.3 { return true }
    if NSApp.mainWindow !== window { window.makeKeyAndOrderFront(nil) }
    return false
  }

  /// A short message over the page. `stays` is for something that is still going on, until one with `ends`.
  func showNote(_ text: String, stays: Bool = false, ends: Bool = false, button: String = "Undo", undo: (() -> Void)? = nil) { toast.show(text, stays: stays, ends: ends, button: button, undo: undo, in: content) }

  func useVideoKey(_ key: String, in tab: Tab) {
    guard tab === active, tab.video != nil else { return }
    switch key {
    case "faster": changeSpeed(by: 0.25, note: true)
    case "slower": changeSpeed(by: -0.25, note: true)
    case "normal": changeSpeed(by: 0, note: true)
    case "float": floatVideo(nil)
    case "download":
      guard tab.page.fullscreenState == .notInFullscreen, !panel.isOpen else { return } // The bar is not on screen then
      switch tab.download.state {
      case .failed where downloaded == nil: tab.download.look(picks: true)
      default: break
      }
      openDownload(withKeys: true)
    default: break
    }
  }

  /// 0 is back to the normal speed.
  func changeSpeed(by step: Double, note: Bool = false) {
    let tab = active!
    guard let id = tab.videos.first(where: { $0.value.frame === tab.video?.frame })?.key, let now = tab.video?.speed else { return }
    let speed = step == 0 ? 1 : min(Media.speeds.upperBound, max(Media.speeds.lowerBound, now + step))
    tab.videos[id]?.speed = speed // At once, so a second click counts from here
    if note { showNote("Speed \(speed.formatted(.number.precision(.fractionLength(0...2))))×") }
    Task { _ = await Media.setSpeed(speed, in: tab) }
  }

  @objc func floatVideo(_ sender: Any?) {
    let tab = active!
    Task { if await !Media.toggleFloat(in: tab) { showNote("This video can't float") } }
  }

  // MARK: Zoom

  private static let zooms: [CGFloat] = [0.25, 0.33, 0.5, 0.67, 0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3, 4, 5]
  var zoom: CGFloat { active.page.pageZoom } // Each tab has its own
  var hasZoom: Bool { active.own == nil && !active.isEmpty && active.error.isEmpty }

  private func nextZoom(_ by: Int) -> CGFloat? { by > 0 ? Browser.zooms.first { $0 > zoom + 0.001 } : Browser.zooms.last { $0 < zoom - 0.001 } }
  func canZoom(_ by: Int) -> Bool { hasZoom && nextZoom(by) != nil }

  @objc func zoomIn(_ sender: Any?) { if canZoom(1), let next = nextZoom(1) { active.page.pageZoom = next } }
  @objc func zoomOut(_ sender: Any?) { if canZoom(-1), let next = nextZoom(-1) { active.page.pageZoom = next } }
  @objc func resetZoom(_ sender: Any?) { if hasZoom { active.page.pageZoom = PageSize.chosen } }

  /// A tab that has no web page yet gets the new size too, such as the one with the settings. The others stay as they are.
  @objc private func pageSizeChanged() {
    for tab in tabs where (tab.isEmpty || tab.ownPage != nil) && tab.page.pageZoom == size { tab.page.pageZoom = PageSize.chosen }
    size = PageSize.chosen
  }

  private func showSizeState(_ item: NSMenuItem) -> Bool {
    item.title = PageSize.chosen == 1 ? "Actual Size" : "Usual Size (\(Int(PageSize.chosen * 100))%)"
    return hasZoom && zoom != PageSize.chosen
  }

  private var canGoBack: Bool { active.page.canGoBack || active.canReturn || player != nil }

  @objc func goBack(_ sender: Any?) {
    if let player { return player.goBack() }
    let returns = active.canReturn
    (active.error, active.typed) = ("", "")
    if !returns { active.page.goBack() }
    update()
    if returns, active.own == nil, active.ownPage != .home { window.makeFirstResponder(active.page) }
  }

  @objc func goForward(_ sender: Any?) {
    (active.error, active.typed) = ("", "")
    active.page.goForward()
    update()
  }

  /// An address that is still on its way: the page before it is the one on screen.
  private var pending: URL? {
    active.page.isLoading && active.page.url != active.page.backForwardList.currentItem?.url ? active.page.url : nil
  }

  // Not called reload: WKWebView has its own, which would get the menu's Cmd+R first.
  @objc func reloadPage(_ sender: Any?) {
    if active.page.url == nil, let url = active.page.backForwardList.currentItem?.url, url.absoluteString == active.typed, active.request?.httpMethod ?? "GET" == "GET" {
      active.chosen = url
      active.page.reload() // It crashed. Loading its address would add it to the pages to go back to once more.
    } else if let url = pending ?? Browser.url(from: active.typed) { load(url) } // Not the page before it
    else if let own = active.own { own.view.refresh() }
    else if active.typed.isEmpty, active.error.isEmpty, active.isEmpty { load(OwnPage.home.url); home.logo.play() }
    else if active.typed.isEmpty { active.page.reload() }
  }

  @objc func reloadOrStop(_ sender: Any?) {
    guard active.page.isLoading else { return reloadPage(sender) }
    if let pending { active.typed = pending.absoluteString } // Keep it, so it can be tried again
    active.chosen = nil
    active.page.stopLoading()
    update()
  }

  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    switch item.action {
    case #selector(goBack): canGoBack
    case #selector(goForward): active.page.canGoForward
    case #selector(copyForAI): hasSite
    case #selector(closeTab): showCloseState(item)
    case #selector(reopenClosedTab): !ClosedTabs.all.isEmpty
    case #selector(savePage): webPage != nil
    case #selector(toggleBookmark): showBookmarkState(item)
    case #selector(toggleBookmarksBar): showBarState(item)
    case #selector(zoomIn): canZoom(1)
    case #selector(zoomOut): canZoom(-1)
    case #selector(resetZoom): showSizeState(item)
    case #selector(toggleAds): showAdState(item)
    default: true
    }
  }

  /// For a site that doesn't work without its ads.
  @objc func toggleAds(_ sender: Any?) {
    guard hasSite, let url = active.page.url else { return }
    AdBlocker.toggle(for: url)
    reloadPage(sender)
  }

  private func showCloseState(_ item: NSMenuItem) -> Bool {
    let count = strip.together(with: active.view).count
    item.title = count > 1 ? "Close \(count) Tabs" : "Close Tab"
    return true
  }

  private func showBookmarkState(_ item: NSMenuItem) -> Bool {
    item.title = webPage.flatMap(Bookmarks.shared.bookmark) == nil ? "Bookmark This Page" : "Remove Bookmark"
    return webPage != nil
  }

  private func showBarState(_ item: NSMenuItem) -> Bool {
    item.title = Bookmarks.hidesBar ? "Show Bookmarks Bar" : "Hide Bookmarks Bar"
    return true
  }

  private func showAdState(_ item: NSMenuItem) -> Bool {
    item.state = AdBlocker.isOn(for: active.page.url) ? .on : .off
    return hasSite
  }

  // MARK: Pages

  func webView(_ page: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
    if OwnPage.has(action.request.url) { return decisionHandler(mayOpen(action, in: page) ? .allow : .cancel) }
    if let url = action.request.url, isForApp(url) {
      decisionHandler(.cancel)
      return openApp(for: url, from: action.sourceFrame, in: page)
    }
    if action.targetFrame?.isMainFrame != false, stopAd(action, in: page) || holds(action, in: page) { return decisionHandler(.cancel) }
    if action.navigationType == .reload, action.targetFrame?.isMainFrame == true, active.page === page, active.isStale, !active.download.isRunning, active.request?.httpMethod ?? "GET" == "GET" {
      let tab = active!
      DispatchQueue.main.async { self.renew(tab) }
      return decisionHandler(.cancel)
    }
    if action.targetFrame?.isMainFrame == true {
      tabs.first { $0.page === page }?.request = action.request
      AdBlocker.prepare(page.configuration.userContentController, for: action.request.url)
    }
    decisionHandler(action.shouldPerformDownload ? .download : .allow)
  }

  /// Only the app itself opens its own pages, never a link or a script.
  private func mayOpen(_ action: WKNavigationAction, in page: WKWebView) -> Bool {
    guard action.targetFrame?.isMainFrame == true, let tab = tabs.first(where: { $0.page === page }), let own = OwnPage(action.request.url) else { return false }
    return OwnPage(tab.chosen) == own || action.navigationType == .backForward
  }

  /// Keeps a page from sending someone to an ad site, in this tab or a new one. Addresses they chose themselves always open.
  private func stopAd(_ action: WKNavigationAction, in page: WKWebView) -> Bool {
    guard action.navigationType != .backForward, let url = action.request.url, let tab = tabs.first(where: { $0.page === page }) else { return false }
    let shown = page.backForwardList.currentItem?.url
    let isEmpty = shown?.host == nil
    guard AdBlocker.isAd(url, from: tab.chosen ?? (isEmpty ? tab.opener : shown)), let ad = url.host else { return false }
    if tab.stopped != ad { showNote("Blocked a jump to \(ad)") } // Once, as some pages keep trying
    tab.stopped = ad
    if let chosen = tab.chosen {
      tab.typed = chosen.absoluteString
      tab.chosen = nil
    } else if isEmpty, tab.opener != nil, tabs.count > 1 {
      DispatchQueue.main.async { self.close(tab) } // Opened only for the ad
    }
    return true
  }

  /// Saves only what the site sends as a file, or what can't be shown. Everything else is a page.
  func webView(_ page: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
    let web = ["http", "https"].contains(response.response.url?.scheme ?? "http")
    let answer = response.response as? HTTPURLResponse
    // When WebKit moves a page to another process, the answer can get there without its status and type.
    if web, answer?.statusCode ?? 0 == 0 {
      decisionHandler(.cancel)
      if response.isForMainFrame, let tab = tabs.first(where: { $0.page === page }) { askAgain(tab) }
      return
    }
    if response.isForMainFrame { tabs.first { $0.page === page }?.askedAgain = false }
    if let answer, [204, 205].contains(answer.statusCode) { // Nothing to show, so stay on the page
      if response.isForMainFrame { tabs.first { $0.page === page }?.chosen = nil }
      return decisionHandler(.cancel)
    }
    let isFile = (answer?.value(forHTTPHeaderField: "Content-Disposition") ?? "").lowercased().hasPrefix("attachment")
    decisionHandler(isFile || !response.canShowMIMEType ? .download : .allow)
  }

  /// Once, and never for a form that was sent, as that could send it twice.
  private func askAgain(_ tab: Tab) {
    guard let request = tab.request else { return }
    if !tab.askedAgain, request.httpMethod ?? "GET" == "GET" {
      tab.askedAgain = true
      tab.page.load(request)
    } else {
      tab.askedAgain = false
      tab.error = "The page didn’t arrive. Reload to try again."
      tab.typed = request.url?.absoluteString ?? ""
      update()
    }
  }

  func webView(_ page: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { save(download, from: page) }
  func webView(_ page: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { save(download, from: page) }

  /// Download Image and Download Linked File in the menu of a right-click. WebKit has no public method for these.
  @objc(_webView:contextMenuDidCreateDownload:) func webView(_ page: WKWebView, menuDidCreate download: WKDownload) { save(download, from: page) }

  private func save(_ download: WKDownload, from page: WKWebView) {
    let tab = tabs.first { $0.page === page }
    Download.start(download, from: page.backForwardList.currentItem?.url ?? tab?.opener, in: self)
    tab?.chosen = nil // It was a file, so the page stays
    // A tab that was opened only for the download has nothing to show.
    if tabs.count > 1, page.backForwardList.currentItem == nil, let tab { close(tab) }
  }

  func webView(_ page: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
    guard let tab = tabs.first(where: { $0.page === page }) else { return }
    tab.error = ""
    update()
  }

  func webView(_ page: WKWebView, didCommit navigation: WKNavigation!) {
    guard let tab = tabs.first(where: { $0.page === page }) else { return }
    tab.typed = ""
    tab.chosen = nil
    tab.stopped = ""
    tab.press = nil
    tab.isFollowing = false
    tab.videos = [:]
    tab.tracks = [:]
    remember(tab, loaded: true)
    let site = page.url?.host ?? ""
    if site != tab.iconSite { tab.icon = nil } // Keep it within a site, so it doesn't flicker
    tab.iconSite = site
    update()
  }

  func webView(_ page: WKWebView, didFinish navigation: WKNavigation!) {
    guard let tab = tabs.first(where: { $0.page === page }) else { return }
    Task {
      try? await Task.sleep(for: .seconds(1)) // The video comes a little later than the page
      findPicture(for: tab)
    }
    Task {
      let site = tab.iconSite
      let icon = await SiteIcon.load(for: page)
      guard tab.iconSite == site, let icon else { return } // The tab may have moved on
      tab.icon = icon
      SiteIcon.remember(icon, for: site)
      update()
    }
    Task { if await SiteIcon.loadLarge(for: page, host: page.url?.host ?? "") { Bookmarks.shortcuts.refresh() } }
  }

  func webView(_ page: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
    let error = error as NSError
    if error.code == NSURLErrorCancelled || (error.domain == "WebKitErrorDomain" && error.code == 102) { return } // Stopped, or not a page
    guard let tab = tabs.first(where: { $0.page === page }) else { return }
    tab.chosen = nil
    tab.error = error.localizedDescription
    tab.typed = (error.userInfo[NSURLErrorFailingURLErrorKey] as? URL)?.absoluteString ?? ""
    update()
  }

  /// Loads the page again: now, or when its tab is next selected. If it crashes again soon, or came from a form that would be sent twice, it waits for Reload.
  func webViewWebContentProcessDidTerminate(_ page: WKWebView) {
    guard let tab = tabs.first(where: { $0.page === page }), tab.saved == nil, tab.error.isEmpty else { return }
    let item = page.backForwardList.currentItem
    guard let url = tab.chosen ?? item?.url else { return update() }
    let isAgain = tab.crashed.map { -$0.timeIntervalSinceNow < 30 } ?? false
    tab.crashed = Date()
    tab.dismissSheet()
    PageFullScreen.close(page)
    tab.videos = [:]
    tab.tracks = [:]
    if isAgain || tab.request?.httpMethod ?? "GET" != "GET" {
      tab.error = "The page crashed. Reload to try again."
      tab.typed = url.absoluteString
    } else if tab !== active {
      var saved = SavedTab(tab)
      (saved.address, saved.title) = (url, item?.title ?? "")
      if url == item?.url { saved.state = page.interactionState as? Data }
      tab.saved = saved
    } else if url == item?.url {
      tab.chosen = url // Or its own pages would not open
      page.reload()
    } else {
      load(url)
    }
    update()
  }

  // A link that asks for a new window opens in a new tab.
  func webView(_ page: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
    if OwnPage.has(action.request.url) { return nil }
    guard let from = tabs.first(where: { $0.page === page }), let allowed = allowsTab(for: action, from: from) else { return nil }
    let tab = addTab(configuration)
    (tab.opener, tab.isAsked) = allowed
    return tab.page
  }

  func webViewDidClose(_ page: WKWebView) { if let tab = tabs.first(where: { $0.page === page }) { close(tab) } }

  // MARK: Window

  func windowDidMove(_ notification: Notification) { suggestions.hide() }
  func windowDidResignKey(_ notification: Notification) { suggestions.pause() }
  func windowDidBecomeKey(_ notification: Notification) { resumeSuggestions(); showUpdate(); Plugins.focused(self); active?.used = Date() }
  func windowWillEnterFullScreen(_ notification: Notification) { suggestions.hide(); panel.hide(); picker.hide(); sitePanel.hide() }

  func windowDidResize(_ notification: Notification) {
    strip?.drop() // macOS no longer tells a tab or bookmark when the mouse is let go
    bookmarks.drop()
    home.drop()
    suggestions.hide()
    panel.hide()
    picker.hide()
    sitePanel.hide()
    fitBars()
  }

  private func fitBars() {
    for bar in [titleBar, rowBar, bookmarks] as [NSView?] { bar?.frame.size.width = window.frame.width } // Not there yet when the window is first made
  }

  func windowWillClose(_ notification: Notification) {
    ClosedTabs.add(self)
    onClosing()
    Plugins.closed(self)
    suggestions.hide()
    panel.hide()
    for tab in tabs { tab.dismissSheet(); PageFullScreen.close(tab.page); tab.watching = []; tab.own?.view.stop(); tab.page.removeFromSuperview() }
    onClose()
  }

  func windowDidEnterFullScreen(_ notification: Notification) {
    useFullScreenButtons(true)
    fitBars() // macOS gives them their old width back on the way in
  }

  func windowDidExitFullScreen(_ notification: Notification) { fitBars() }
  func windowWillExitFullScreen(_ notification: Notification) {
    suggestions.hide()
    panel.hide()
    useFullScreenButtons(false)
  }

  func windowDidFailToExitFullScreen(_ window: NSWindow) { useFullScreenButtons(true) }

  private func useFullScreenButtons(_ on: Bool) {
    for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { window.standardWindowButton(kind)?.isHidden = on }
    titleBar.fullScreenButtons.forEach { $0.isHidden = !on }
  }
}
