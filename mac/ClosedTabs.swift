import AppKit

/// The tabs and windows that someone closed, to open them again. Only in memory, so they are gone when the app quits.
@MainActor enum ClosedTabs {
  struct Entry {
    fileprivate let id = UUID()
    let title: String
    let icon: NSImage?
    let address: URL?
    fileprivate let tab: SavedTab?, window: SavedWindow? // One of them
    fileprivate weak var browser: Browser?
    fileprivate let index: Int
  }

  static let changed = Notification.Name("ClosedTabsChanged")
  static let name = "Recently Closed"
  private static let most = 25
  private(set) static var all: [Entry] = [] { didSet { NotificationCenter.default.post(name: changed, object: nil) } } // The latest first

  /// Before it closes. An empty tab is not worth keeping.
  static func add(_ tab: Tab, in browser: Browser) {
    guard !tab.isEmpty, let index = browser.tabs.firstIndex(where: { $0 === tab }) else { return }
    let saved = SavedTab.of(tab)
    guard saved.address != nil else { return }
    add(Entry(title: tab.view.title.stringValue, icon: tab.icon, address: saved.address, tab: saved, window: nil, browser: browser, index: index))
  }

  static func add(_ browser: Browser) {
    guard let first = browser.active.isEmpty ? browser.tabs.first(where: { !$0.isEmpty }) : browser.active else { return }
    let title = first.view.title.stringValue, others = browser.tabs.count - 1
    add(Entry(title: others == 0 ? title : "\(title) and \(others) more", icon: first.icon, address: nil, tab: nil, window: SavedWindow(browser), browser: nil, index: 0))
  }

  private static func add(_ entry: Entry) { all = Array(([entry] + all).prefix(most)) }

  static func forget() { all = [] }

  /// The page was taken out of the history.
  static func forget(_ url: URL) { all.removeAll { $0.address == url } }

  /// The last one, or the one chosen. A tab goes back to its place, in the window in use if its own is gone.
  static func reopen(_ id: UUID? = nil, in browser: Browser) {
    guard let place = id == nil ? all.indices.first : all.firstIndex(where: { $0.id == id }) else { return }
    let entry = all.remove(at: place)
    if let tab = entry.tab {
      let own = (NSApp.delegate as? AppDelegate)?.browsers.first { $0 === entry.browser }
      (own ?? browser).reopen(tab, icon: entry.icon, at: own == nil ? nil : entry.index)
    } else if let window = entry.window, let delegate = NSApp.delegate as? AppDelegate {
      delegate.newWindow(nil)
      delegate.browsers.last?.restore(window, isFront: true)
    }
  }

  static func fill(_ menu: NSMenu, for browser: Browser?) {
    menu.items = all.prefix(10).map { entry in
      let item = ActionItem(entry.title.count > 60 ? entry.title.prefix(59) + "…" : entry.title) { [weak browser] in if let browser { reopen(entry.id, in: browser) } }
      item.image = (entry.icon ?? TabView.noIcon).map { PluginButton.small($0) }
      item.toolTip = entry.address?.absoluteString
      return item
    }
    if menu.items.isEmpty { menu.addItem(NSMenuItem(title: "No Closed Tabs", action: nil, keyEquivalent: "")) }
  }
}
