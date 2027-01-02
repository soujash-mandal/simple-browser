import AppKit

/// Option+T with the tabs at the top or bottom: finds an open tab of any window. Without a word, the tabs used last come first, so Return alone goes back to the last one.
final class TabSearch: NSPanel, NSTextFieldDelegate {
  static let shared = TabSearch()
  private static let most = 8 // Rows that show at once
  private static let top: CGFloat = 44 // The field
  private let field = NSTextField(), glass = NSImageView(), none = label("No open tab has that", 13, color: Style.dim, wraps: false)
  private let back = BarView(Style.front), line = BarView(Style.border)
  private var rows: [SuggestionRow] = []
  private(set) var found: [Tab] = []
  private(set) var chosen = 0
  private var first = 0 // The row at the top
  private var scrolled: CGFloat = 0
  private weak var browser: Browser?

  private init() {
    super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    isReleasedWhenClosed = false
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    animationBehavior = .none
    collectionBehavior = [.fullScreenAuxiliary, .transient]
    back.layer?.cornerRadius = 12
    back.layer?.borderWidth = 1
    back.border = Style.border
    back.layer?.masksToBounds = true
    contentView = back
    glass.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
    glass.contentTintColor = Style.dim
    field.placeholderAttributedString = NSAttributedString(string: "Go to an open tab", attributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: Style.hint])
    field.setAccessibilityLabel("Go to an open tab")
    field.font = .systemFont(ofSize: 15)
    field.textColor = Style.text
    field.isBordered = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.cell?.isScrollable = true
    field.delegate = self
    [glass, field, line, none].forEach(back.addSubview)
  }

  override var canBecomeKey: Bool { true }

  /// The same key closes it.
  override func sendEvent(_ event: NSEvent) {
    if BrowserWindow.isTabSearch(event) { return hide() }
    super.sendEvent(event)
  }
  override func resignKey() { super.resignKey(); hide() }
  override func cancelOperation(_ sender: Any?) { hide() }

  func open(over browser: Browser) {
    self.browser = browser
    field.stringValue = ""
    find()
    browser.window.addChildWindow(self, ordered: .above)
    makeKeyAndOrderFront(nil)
    makeFirstResponder(field)
  }

  func hide() {
    guard parent != nil else { return }
    parent?.removeChildWindow(self)
    orderOut(nil)
    (found, rows) = ([], [])
    back.subviews.filter { $0 is SuggestionRow }.forEach { $0.removeFromSuperview() }
  }

  private func find() {
    let all = (NSApp.delegate as? AppDelegate)?.browsers.flatMap(\.tabs) ?? []
    found = TabSearch.find(field.stringValue, in: all.filter { !field.stringValue.isEmpty || $0 !== browser?.active })
    (chosen, first, scrolled) = (0, 0, 0)
    showRows()
  }

  /// The ones that have every word in their name or address, the best first. A word counts most at the start of the name.
  static func find(_ text: String, in tabs: [Tab]) -> [Tab] {
    let words = plain(text).split(separator: " ")
    let rated = tabs.enumerated().compactMap { index, tab -> (tab: Tab, score: Int, index: Int)? in
      let title = plain(tab.view.title.stringValue), address = plain(Visit.shorten(tab.view.address))
      let rates = words.map { rate($0, title, address) }
      return rates.contains(0) ? nil : (tab, rates.reduce(0, +), index)
    }
    return rated.sorted { ($1.score, $1.tab.used, $0.index) < ($0.score, $0.tab.used, $1.index) }.map(\.tab)
  }
  private static func plain(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
  private static func rate(_ word: Substring, _ title: String, _ address: String) -> Int {
    if title.hasPrefix(word) { return 4 }
    if title.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { $0.hasPrefix(word) }) || address.hasPrefix(word) { return 3 }
    return title.contains(word) ? 2 : address.contains(word) ? 1 : 0
  }

  private func showRows() {
    guard let browser else { return }
    let room = browser.window.frame, width = min(560, room.width - 4 * Style.gap), count = min(found.count, TabSearch.most)
    let height = TabSearch.top + 1 + Style.gap + CGFloat(max(1, count)) * SuggestionRow.height
    setFrame(NSRect(x: (room.midX - width / 2).rounded(), y: room.maxY - 2 * Style.rowHeight - Style.gap - height, width: width, height: height), display: false)
    glass.frame = NSRect(x: 12, y: (TabSearch.top - 18) / 2, width: 18, height: 18)
    let tall = field.intrinsicContentSize.height
    field.frame = NSRect(x: 38, y: (TabSearch.top - tall) / 2, width: width - 50, height: tall)
    line.frame = NSRect(x: 0, y: TabSearch.top, width: width, height: 1)
    none.stringValue = field.stringValue.isEmpty ? "No other tabs are open" : "No open tab has that"
    none.frame = NSRect(x: 12, y: TabSearch.top + 1 + (Style.gap + SuggestionRow.height - 16) / 2, width: width - 24, height: 16)
    none.isHidden = count > 0
    rows.forEach { $0.removeFromSuperview() }
    rows = found.dropFirst(first).prefix(TabSearch.most).enumerated().map { index, tab in
      let address = (tab.saved?.address ?? tab.page.url) ?? OwnPage.home.url
      let row = SuggestionRow(Visit(url: address, title: tab.view.title.stringValue, count: 0, last: .distantPast), field.stringValue, icon: tab.view.icon.image, note: tab.browser === browser ? "" : "Other window")
      row.frame = NSRect(x: Style.gap / 2, y: line.frame.maxY + Style.gap / 2 + CGFloat(index) * SuggestionRow.height, width: width - Style.gap, height: SuggestionRow.height)
      row.onPick = { [weak self, weak tab] in if let tab { self?.go(to: tab) } }
      row.isChosen = first + index == chosen
      back.addSubview(row)
      return row
    }
  }

  private func go(to tab: Tab) {
    hide()
    TabSearch.show(tab)
  }
  static func show(_ tab: Tab) {
    guard let browser = tab.browser, browser.tabs.contains(where: { $0 === tab }) else { return }
    browser.window.makeKeyAndOrderFront(nil)
    if tab !== browser.active { browser.select(tab) }
  }

  func step(_ by: Int) {
    guard !found.isEmpty else { return }
    chosen = (chosen + by + found.count) % found.count
    first = min(max(first, chosen - TabSearch.most + 1), chosen)
    showRows()
  }

  override func scrollWheel(with event: NSEvent) {
    scrolled -= event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / SuggestionRow.height : event.scrollingDeltaY
    let rows = Int(scrolled), next = min(max(0, first + rows), max(0, found.count - TabSearch.most))
    scrolled -= CGFloat(rows)
    if next != first { first = next; showRows() }
  }

  func controlTextDidChange(_ notification: Notification) { find() }

  func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
    switch command {
    case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.insertTab(_:)): step(1)
    case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.insertBacktab(_:)): step(-1)
    case #selector(NSResponder.insertNewline(_:)): if found.indices.contains(chosen) { go(to: found[chosen]) }
    case #selector(NSResponder.cancelOperation(_:)): hide()
    default: return false
    }
    return true
  }
}
