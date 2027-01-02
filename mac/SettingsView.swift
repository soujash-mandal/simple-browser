import AppKit

/// What can be set for the whole app, as a board of tiles that show how it is set now. Each change counts at once, and the page follows those made in the menus.
final class SettingsView: BarView, OwnView {
  private static let width: CGFloat = 980, space: CGFloat = 12

  private struct State: Equatable {
    var theme: Theme
    var backdrop: Backdrop
    var position: TabPosition
    var engine: SearchEngine
    var sites: [String] // Where ads are not blocked
    var downloads: VideoLibrary.Space?
    var pages: Int
    var days: [Int] // Pages by the day they were last visited, today at the end
    var today: Date
    var listAge: String
    var saved: Int // In the collections
    var folders: Int
    var missing: [String] // Programs that downloads need
    var size: Double
    var quality: VideoQuality
    var hasBookmarks: Bool
    var pairs: [[String]] // Sites that may open tabs
    var permissions: [String] // What sites may use
    var plugins: [Bool] // If each is on
    var update: String?
    var hasToWait: Bool
  }

  private weak var browser: Browser?
  private let scroll = NSScrollView()
  private let all = BarView()
  private var tiles: [SettingsTile] = []
  private let theme = ChoiceControl("Theme", Theme.allCases.map(\.title), { Theme.allCases.firstIndex(of: .chosen) }) { Theme.chosen = Theme.allCases[$0] }
  private let accents = Accent.allCases.map(AccentButton.init), backdrops = Backdrop.allCases.map(BackdropButton.init), positions = TabPosition.allCases.map(TabPositionButton.init)
  private let ambient = AmbientControl()
  private let engines = SearchEngine.allCases.map(EngineButton.init)
  private let starts = [("An empty tab", false), ("My last tabs", true)].map { title, last in RadioButton(title, { SavedWindow.opensLastTabs == last }) { SavedWindow.opensLastTabs = last } }
  private let sizes = ChoiceControl("Page size", PageSize.all.map { "\(Int($0 * 100))%" }, { PageSize.all.firstIndex(of: PageSize.chosen) }) { PageSize.chosen = PageSize.all[$0] }
  private let qualities = ChoiceControl("Video quality", VideoQuality.allCases.map(\.title), { VideoQuality.allCases.firstIndex(of: .chosen) }) { VideoQuality.chosen = VideoQuality.allCases[$0] }
  private let bar = SwitchButton("Show the bookmarks bar", { !Bookmarks.hidesBar }) { Bookmarks.hidesBar.toggle() }
  private var part = History.Part.all // To clear
  private lazy var clearParts = ChoiceControl("How much to clear", History.Part.allCases.map(\.title), { [weak self] in History.Part.allCases.firstIndex { $0 == self?.part } }) { [weak self] in self?.part = History.Part.allCases[$0] }
  private var controls: [NSControl] = []
  private var state: State?
  private var downloads: VideoLibrary.Space? // None until it is measured
  private var isMeasuring = false
  private var clock: Timer?

  init(_ browser: Browser) {
    self.browser = browser
    super.init(Style.page)
    scroll.documentView = all
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.scrollerStyle = .overlay
    scroll.automaticallyAdjustsContentInsets = false
    addSubview(scroll)
    let center = NotificationCenter.default
    for name in [Theme.changed, SearchEngine.changed, AdBlocker.changed, History.changed, VideoLibrary.changed, Collections.changed, Bookmarks.changed, NewTabs.changed, SitePermissions.changed, PageSize.changed, Backdrop.changed, TabPosition.changed, Ambient.changed, Plugins.changed, NSApplication.didBecomeActiveNotification] {
      center.addObserver(self, selector: #selector(refresh), name: name, object: nil)
    }
    for control in starts { control.onPick = { [weak self] in self?.refresh() } }
    qualities.onPick = { [weak self] in self?.refresh() }
    refresh()
  }
  required init?(coder: NSCoder) { fatalError() }

  override var mouseDownCanMoveWindow: Bool { false }
  override func mouseDown(with event: NSEvent) {} // Nothing gets through to the page below
  override func viewDidUnhide() { super.viewDidUnhide(); refresh() }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    clock?.invalidate()
    guard window != nil else { return }
    clock = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } } // Nothing tells when a new version is there
  }

  func focus() { layoutSubtreeIfNeeded(); scroll.focus(controls.first { !$0.visibleRect.isEmpty } ?? theme) } // Not always the top, as it may be scrolled from before
  func stop() { clock?.invalidate() }

  @objc func refresh() {
    if isHidden { return } // In a tab at the back. It catches up when it is shown
    measure()
    [theme, sizes, qualities, clearParts].forEach { $0.show() }
    ambient.show()
    (accents + engines + starts + [bar] + backdrops + positions).forEach { $0.show() }
    let days = History.shared.lastVisits(days: 7)
    let new = State(theme: .chosen, backdrop: .chosen, position: .chosen, engine: .chosen, sites: AdBlocker.sitesWithAds, downloads: downloads, pages: History.shared.count, days: days.map(\.pages), today: days.last?.day ?? Date(),
                    listAge: SettingsView.age(of: AdBlocker.listDate), saved: Collections.shared.items.filter { $0.link != nil }.count, folders: Collections.shared.folders.count,
                    missing: VideoDownload.programs.filter { VideoDownload.find($0) == nil }, size: PageSize.chosen, quality: .chosen, hasBookmarks: !Bookmarks.shared.all.isEmpty, pairs: NewTabs.pairs,
                    permissions: SitePermissions.all.map { "\($0)" }, plugins: Plugins.all.map(\.isOn),
                    update: Update.waiting?.name, hasToWait: Update.hasToWait)
    guard new != state else { return }
    state = new
    let place = controls.firstIndex { $0 === window?.firstResponder }
    tiles.forEach { $0.removeFromSuperview() }
    tiles = makeTiles(new)
    tiles.forEach(all.addSubview)
    for (control, next) in zip(controls, controls.dropFirst() + controls.prefix(1)) { control.nextKeyView = next }
    needsLayout = true
    guard let place else { return }
    layoutSubtreeIfNeeded()
    scroll.focus(controls[min(place, controls.count - 1)]) // The one that took its place
  }

  /// Away from the screen's thread, as there can be many files.
  private func measure() {
    guard !isMeasuring else { return }
    isMeasuring = true
    let folder = VideoLibrary.folder
    Task { [weak self] in
      let found = await Task.detached { VideoLibrary.space(in: folder) }.value
      guard let self else { return }
      isMeasuring = false
      if downloads != found { downloads = found; refresh() }
    }
  }

  static func age(of list: Date?, now: Date = Date()) -> String {
    guard let list else { return "The ad list has not been downloaded yet, so most ads still show." }
    let calendar = Calendar.current
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: list), to: calendar.startOfDay(for: now)).day ?? 0
    return "Ad list from \(days < 1 ? "today" : days == 1 ? "yesterday" : "\(days) days ago"), renewed every 3 days."
  }

  private func makeTiles(_ state: State) -> [SettingsTile] {
    let blocks = state.sites.map { site in TextButton("Block Ads", "Block ads on \(site)") { AdBlocker.block(site) } }
    let finder = TextButton("Show in Finder", "Show downloads in Finder") { VideoLibrary.open() }
    finder.toolTip = (VideoLibrary.folder.path as NSString).abbreviatingWithTildeInPath
    let clear = TextButton("Clear…", "Clear History…") { [weak self] in if let self { (NSApp.delegate as? AppDelegate)?.askToClear(part) } }
    let stops = state.pairs.map { pair in TextButton("Stop", "Stop \(pair[0]) from opening tabs to \(pair[1])") { NewTabs.forget(pair) } }
    let given = SitePermissions.all
    let changes = given.map { site, what, _ in
      let button = TextButton("Change", "Change \(what.title) for \(SitePermissions.name(of: site))") {}
      button.run = { [weak button] in if let button { SitePermissions.menu(what, for: site).popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + Style.tight), in: button) } }
      return button
    }
    let update = state.update.map { new in
      let button = TextButton("Update to \(new)" + (state.hasToWait ? " After the Download" : "")) { NSApp.sendAction(#selector(AppDelegate.updateApp(_:)), to: nil, from: nil) }
      button.isEnabled = !state.hasToWait
      return button
    }
    let extensions = TextButton("Open Extensions") { [weak self] in self?.browser?.openExtensions(nil) }
    let collections = TextButton("Open Collections") { [weak self] in self?.browser?.openCollections(nil) }
    let command = "brew install " + state.missing.joined(separator: " ")
    let copy = state.missing.isEmpty ? nil : TextButton("Copy Command", "Copy \(command)") { [weak self] in
      self?.browser?.clipboard.clearContents()
      self?.browser?.clipboard.setString(command, forType: .string)
      self?.browser?.showNote("Copied. Paste it in Terminal.")
    }
    controls = [theme] + accents + engines + positions + [ambient.slider] + blocks + [collections] + [copy].compactMap { $0 }
    controls += (Plugins.isSupported ? [extensions] : []) + [finder, clearParts, clear] + starts + [sizes, qualities, bar] + stops
    controls += changes + backdrops + [update].compactMap { $0 }

    let rows = zip(given, changes).map { one, button in (SitePermissions.name(of: one.site), "\(one.what.title): \(one.isAllowed ? "allowed" : "blocked")" as String?, button) }
    let permissions: [NSView] = rows.isEmpty ? [label("No site has asked for your location, camera or microphone yet.", 13)] : [SiteList(rows)]
    let count = state.sites.count
    let ads = count == 0 ? "Ads are blocked on every site" : "Ads are blocked everywhere except on \(count) site\(count == 1 ? "" : "s")"
    let size = (state.downloads.map { fileSize($0.bytes) } ?? " ").split(whereSeparator: \.isWhitespace).map(String.init)
    let files = state.downloads.map { "\($0.files.formatted()) file\($0.files == 1 ? "" : "s") in Movies" } ?? " "
    let quality = switch state.quality {
    case .ask: "You choose the quality each time."
    case .best: "Saves the largest one that plays in every Mac app."
    case .hd: "Saves 1080p, or the next one below it."
    case .sound: "Saves only the sound, as M4A."
    }
    let saved = "saved page\(state.saved == 1 ? "" : "s")" + (state.folders == 0 ? "" : ", \(state.folders) folder\(state.folders == 1 ? "" : "s")")
    let off = state.plugins.filter { !$0 }.count
    let added = "extension\(state.plugins.count == 1 ? "" : "s")" + (off == 0 ? "" : ", \(off) off")
    return [
      SettingsTile("Theme", "circle.lefthalf.filled", 2, [ThemePicture(state.theme)], end: PartRow([theme, AccentRow(accents)])),
      SettingsTile("Search engine", "magnifyingglass", 2, [EngineName(state.engine), label("Words you type in the address bar go here when you press Return.", 12, color: Style.dim)], end: EngineRow(engines)),
      SettingsTile("Tabs", "rectangle.split.3x1", 4, [PictureRow("Where the tabs are", zip(positions, TabPosition.allCases).map { ($0, $1.title) })]),
      SettingsTile("Ambient Mode", "circle.hexagongrid", 4, [ambient], end: label("How much of a site's colour the tabs and the bars take on. At 0% they keep the colour of the theme.", 12, color: Style.dim)),
      SettingsTile("Ads", "checkmark.shield", 2, [label(ads, 17, .semibold)] + (count == 0 ? [] : [SiteList(zip(state.sites, blocks).map { ($0, nil, $1) })]) + [label(state.listAge, 12, color: Style.dim)],
                   end: label("To show ads on a site, open it and turn off Block Ads on This Site in the menu." + (count == 0 ? "" : " Pages that are open change when you reload them."), 12, color: Style.dim)),
      SettingsTile("Collections", "rectangle.stack", 1, [bigNumber(state.saved.formatted()), label(saved, 12, color: Style.dim)], end: collections),
      SettingsTile("Video tools", "wrench.and.screwdriver", 1, [ToolList(missing: state.missing)] + (copy == nil ? [] : [label(command.replacingOccurrences(of: "-", with: "\u{2011}"), 12, color: Style.dim)]),
                   end: copy ?? label("Downloads of videos use these.", 12, color: Style.dim)),
      SettingsTile("Extensions", "puzzlepiece.extension", 4, Plugins.isSupported ? [bigNumber(state.plugins.count.formatted()), label(added, 12, color: Style.dim)] : [label("Extensions need macOS 15.4 or newer.", 13)],
                   end: Plugins.isSupported ? extensions : nil),
      SettingsTile("Downloads", "arrow.down.circle", 2, [bigNumber(size.first ?? " ", size.dropFirst().joined(separator: " ")), label(files, 12, color: Style.dim), SpaceBar(state.downloads)], end: finder),
      SettingsTile("History", "clock", 2, [HistoryFacts(state.pages, state.days, until: state.today)], end: PartRow([clearParts, clear])),
      SettingsTile("App opens with", "macwindow", 1, [RadioList("App opens with", starts)]),
      SettingsTile("Page size", "textformat.size", 1, [bigNumber("\(Int(state.size * 100))%"), label("in new tabs, and with Cmd+0", 12, color: Style.dim)], end: sizes),
      SettingsTile("Video downloads", "film", 2, [label(quality, 13)] + (state.quality == .ask ? [] : [label("Replace Quality still shows the whole list for a saved video.", 12, color: Style.dim)]), end: qualities),
      SettingsTile("Bookmarks bar", "bookmark", 2, [SwitchRow("Show it below the address", bar)], end: label(state.hasBookmarks ? "The same as Cmd+Shift+B." : "It shows once you have a bookmark. Click the bookmark button beside the address to add one.", 12, color: Style.dim)),
      SettingsTile("Sites that may open tabs", "plus.square.on.square", 2, state.pairs.isEmpty ? [label("You haven't allowed any site to open another one.", 13)] : [SiteList(zip(state.pairs, stops).map { ($0[0], "May open tabs to \($0[1])", $1) })],
                   end: label("When a new tab is stopped, Open in the note allows it from then on.", 12, color: Style.dim)),
      SettingsTile("Site permissions", "hand.raised", 4, permissions,
                   end: label("A site has to ask first. For the site you are on, this is also in the menu, under Site Permissions.", 12, color: Style.dim)),
      SettingsTile("New tab", "sparkles", 2, [PictureRow("Background of a new tab", zip(backdrops, Backdrop.allCases).map { ($0, $1.title) })]),
      SettingsTile("Shortcuts worth knowing", "keyboard", 2, [KeyList([("Copy the page for an AI chat", "⌘⇧C", "Command Shift C"), ("Save the page to Collections", "⌘D", "Command D"), ("Float the video on top", "⌥P", "Option P")])]),
      SettingsTile("", "", 4, [AboutRow(update)]),
    ]
  }

  override func layout() {
    super.layout()
    scroll.frame = bounds
    let isNarrow = bounds.width < 700, margin = (isNarrow ? 2 : 3) * Style.gap, space = SettingsView.space, columns = isNarrow ? 2 : 4
    let width = min(SettingsView.width, max(0, bounds.width - 2 * margin)), left = ((bounds.width - width) / 2).rounded()
    let column = (width - space * CGFloat(columns - 1)) / CGFloat(columns)
    var y = margin, rest = tiles[...]
    while !rest.isEmpty {
      var row: [(tile: SettingsTile, x: CGFloat, width: CGFloat)] = [], used = 0
      while let tile = rest.first, used + min(tile.span, columns) <= columns {
        let span = min(tile.span, columns)
        row.append((tile, left + CGFloat(used) * (column + space), column * CGFloat(span) + space * CGFloat(span - 1)))
        used += span
        rest.removeFirst()
      }
      let height = row.map { $0.tile.height($0.width) }.max() ?? 0
      for (tile, x, width) in row { tile.frame = NSRect(x: x, y: y, width: width, height: height) }
      y += height + space
    }
    all.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(y - space + margin, bounds.height))
  }
}

// MARK: Tiles

/// A part of a tile whose height depends on its width.
protocol TilePart: NSView { func height(_ width: CGFloat) -> CGFloat }

/// A rounded box with a small title, its parts below each other, and maybe one more at the bottom.
private final class SettingsTile: BarView {
  let span: Int // In columns
  private static let inset = 2 * Style.gap, space: CGFloat = 12
  private let icon = NSImageView(), name: NSTextField
  private let parts: [NSView], end: NSView?

  init(_ title: String, _ symbol: String, _ span: Int, _ parts: [NSView], end: NSView? = nil) {
    self.span = span
    self.parts = parts
    self.end = end
    name = label(title, 13, .semibold, color: Style.dim, wraps: false)
    super.init(Style.front)
    border = Style.divider
    layer?.borderWidth = 1
    layer?.cornerRadius = 14
    icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
    icon.contentTintColor = Style.dim
    icon.setAccessibilityElement(false)
    ((title.isEmpty ? [] : [icon, name]) + parts + [end].compactMap { $0 }).forEach(addSubview)
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    setAccessibilityLabel(title.isEmpty ? "About" : title)
  }
  required init?(coder: NSCoder) { fatalError() }
  override var mouseDownCanMoveWindow: Bool { false }

  private var top: CGFloat { SettingsTile.inset + (name.superview == nil ? 0 : 16 + SettingsTile.space) }

  private func size(_ part: NSView, _ width: CGFloat) -> NSSize {
    if let part = part as? TilePart { return NSSize(width: width, height: part.height(width)) }
    if let text = part as? NSTextField { return NSSize(width: width, height: textHeight(text, width)) }
    return NSSize(width: min(width, part.fittingSize.width), height: part.fittingSize.height)
  }

  func height(_ width: CGFloat) -> CGFloat {
    let room = width - 2 * SettingsTile.inset
    return top + (parts + [end].compactMap { $0 }).map { size($0, room).height }.reduce(-SettingsTile.space) { $0 + $1 + SettingsTile.space } + SettingsTile.inset
  }

  override func layout() {
    super.layout()
    let inset = SettingsTile.inset, room = bounds.width - 2 * inset
    icon.frame = NSRect(x: inset, y: inset, width: 16, height: 16)
    name.frame = NSRect(x: inset + 16 + Style.gap - 2, y: inset, width: room - 16 - Style.gap, height: 16)
    var y = top
    for part in parts {
      // A text field starts 2 points in
      part.frame = NSRect(origin: NSPoint(x: part is NSTextField ? inset - 2 : inset, y: y), size: size(part, room))
      y = part.frame.maxY + SettingsTile.space
    }
    guard let end else { return }
    let last = size(end, room)
    end.frame = NSRect(origin: NSPoint(x: end is NSTextField ? inset - 2 : inset, y: bounds.height - inset - last.height), size: last)
  }
}

@MainActor func label(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight = .regular, color: NSColor = Style.text, wraps: Bool = true) -> NSTextField {
  let label = wraps ? NSTextField(wrappingLabelWithString: text) : NSTextField(labelWithString: text)
  label.font = .systemFont(ofSize: size, weight: weight)
  label.textColor = color
  label.isSelectable = false
  return label
}

@MainActor func textHeight(_ text: NSTextField, _ width: CGFloat) -> CGFloat {
  ceil(text.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)).height ?? 16)
}

@MainActor func bigNumber(_ number: String, _ unit: String = "") -> NSTextField {
  let text = NSMutableAttributedString(string: number, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 30, weight: .bold), .foregroundColor: Style.text, .kern: -0.6])
  if !unit.isEmpty { text.append(NSAttributedString(string: " " + unit, attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: Style.text])) }
  return NSTextField(labelWithAttributedString: text)
}

/// A small window in the colours of a theme. For Same as Mac, it is half light and half dark.
private final class ThemePicture: BarView, TilePart {
  private let theme: Theme

  init(_ theme: Theme) {
    self.theme = theme
    super.init()
    border = Style.border
    layer?.borderWidth = 1
    layer?.cornerRadius = 10
    layer?.masksToBounds = true
    setAccessibilityElement(false)
  }
  required init?(coder: NSCoder) { fatalError() }
  override var mouseDownCanMoveWindow: Bool { false }
  func height(_ width: CGFloat) -> CGFloat { 112 }

  override func draw(_ dirtyRect: NSRect) {
    if theme != .dark { draw(.aqua, in: bounds) }
    if theme != .light { draw(.darkAqua, in: theme == .dark ? bounds : NSRect(x: bounds.midX, y: 0, width: bounds.width / 2, height: bounds.height)) }
  }

  private func draw(_ look: NSAppearance.Name, in part: NSRect) {
    NSGraphicsContext.saveGraphicsState()
    part.clip()
    NSAppearance(named: look)?.performAsCurrentDrawingAppearance {
      let all = bounds, middle = all.midX
      func fill(_ color: NSColor, _ rect: NSRect, _ radius: CGFloat = 0) {
        color.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
      }
      fill(Style.ground, all)
      fill(Style.strip, NSRect(x: 0, y: 0, width: all.width, height: 34))
      for (index, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() { fill(color, NSRect(x: 10 + 9 * CGFloat(index), y: 5.5, width: 5, height: 5), 2.5) }
      fill(Style.front, NSRect(x: all.width * 0.14, y: 20, width: all.width * 0.72, height: 10), 4)
      Style.logo.draw(in: NSRect(x: middle - 13, y: 48, width: 26, height: 26), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
      fill(Style.chosen, NSRect(x: all.width * 0.27, y: 86, width: all.width * 0.46, height: 6), 3)
    }
    NSGraphicsContext.restoreGraphicsState()
  }
}

/// The logo and name of the search engine in use.
private final class EngineName: BarView, TilePart {
  private let logo = NSImageView(), name: NSTextField

  init(_ engine: SearchEngine) {
    name = label(engine.title, 20, .semibold, wraps: false)
    super.init()
    logo.image = engine.logo
    logo.imageScaling = .scaleProportionallyUpOrDown
    logo.setAccessibilityElement(false)
    [logo, name].forEach(addSubview)
  }
  required init?(coder: NSCoder) { fatalError() }
  override var mouseDownCanMoveWindow: Bool { false }
  func height(_ width: CGFloat) -> CGFloat { 44 }

  override func layout() {
    super.layout()
    let high = name.intrinsicContentSize.height
    logo.frame = NSRect(x: 0, y: 0, width: 44, height: 44)
    name.frame = NSRect(x: 56, y: ((44 - high) / 2).rounded(), width: max(0, bounds.width - 56), height: high)
  }
}

private final class EngineRow: BarView, TilePart {
  init(_ buttons: [EngineButton]) {
    super.init()
    for (index, button) in buttons.enumerated() {
      button.frame = NSRect(x: CGFloat(index) * (44 + Style.gap), y: 0, width: 44, height: 44)
      addSubview(button)
    }
    setAccessibilityElement(true)
    setAccessibilityRole(.radioGroup)
    setAccessibilityLabel("Search engine")
  }
  required init?(coder: NSCoder) { fatalError() }
  override var mouseDownCanMoveWindow: Bool { false }
  func height(_ width: CGFloat) -> CGFloat { 44 }
}

/// Sites with a button for each, and maybe a second line about them.
private final class SiteList: BarView, TilePart {
  private static let row: CGFloat = 38
  private let rows: [(icon: NSImageView, name: NSTextField, about: NSTextField?, button: TextButton)]

  init(_ sites: [(String, String?, TextButton)]) {
    rows = sites.map { site, about, button in
      let icon = NSImageView(), name = NSTextField(labelWithString: site)
      icon.image = SiteIcon.known(for: URL(string: "https://\(site)"))
      icon.contentTintColor = Style.dim
      icon.setAccessibilityElement(false)
      name.font = .systemFont(ofSize: 13)
      name.textColor = Style.text
      name.lineBreakMode = .byTruncatingMiddle
      name.toolTip = site
      let second = about.map { label($0, 12, color: Style.dim, wraps: false) }
      second?.lineBreakMode = .byTruncatingMiddle
      second?.toolTip = about
      return (icon, name, second, button)
    }
    super.init()
    for row in rows { [row.icon, row.name, row.about, row.button].compactMap { $0 }.forEach(addSubview) }
  }
  required init?(coder: NSCoder) { fatalError() }
  override var mouseDownCanMoveWindow: Bool { false }
  func height(_ width: CGFloat) -> CGFloat { CGFloat(rows.count) * SiteList.row }

  override func layout() {
    super.layout()
    for (index, row) in rows.enumerated() {
      let middle = (CGFloat(index) + 0.5) * SiteList.row, size = row.button.fittingSize, high = row.name.intrinsicContentSize.height
      row.icon.frame = NSRect(x: 0, y: middle - 8, width: 16, height: 16)
      row.button.frame = NSRect(x: bounds.width - size.width, y: middle - size.height / 2, width: size.width, height: size.height)
      let wide = max(0, row.button.frame.minX - 22 - Style.gap)
      row.name.frame = NSRect(x: 22, y: (row.about == nil ? middle - high / 2 : middle - high).rounded(), width: wide, height: high)
      row.about?.frame = NSRect(x: 22, y: row.name.frame.maxY, width: wide, height: 16)
    }
  }
}

/// The logo, name and version, and at the right the update if there is one. That goes below when there is no room beside it.
private final class AboutRow: BarView, TilePart {
  private let logo = NSImageView(), name = label("Simple Browser", 13, .semibold, wraps: false), version = label("Version \(Update.running?.name ?? "")", 12, color: Style.dim, wraps: false)
  private let tick = NSImageView(), fine = label("Up to Date", 13, wraps: false), update: TextButton?

  init(_ update: TextButton?) {
    self.update = update
    super.init()
    logo.image = Style.logo
    logo.imageScaling = .scaleProportionallyUpOrDown
    logo.setAccessibilityElement(false)
    tick.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)
    tick.contentTintColor = .systemGreen
    tick.setAccessibilityElement(false)
    ([logo, name, version] + (update.map { [$0] } ?? [tick, fine])).forEach(addSubview)
  }
  required init?(coder: NSCoder) { fatalError() }
  override var mouseDownCanMoveWindow: Bool { false }

  private func isBelow(_ width: CGFloat) -> Bool { 44 + name.intrinsicContentSize.width + 2 * Style.gap + (update?.fittingSize.width ?? 0) > width }
  func height(_ width: CGFloat) -> CGFloat { isBelow(width) ? 36 + 12 + Style.control : 36 }

  override func layout() {
    super.layout()
    logo.frame = NSRect(x: 0, y: 2, width: 32, height: 32)
    name.frame = NSRect(x: 42, y: 1, width: name.intrinsicContentSize.width + 4, height: 17) // With some room, or the last letter is cut
    version.frame = NSRect(x: 42, y: 19, width: version.intrinsicContentSize.width + 4, height: 16)
    if let update {
      let size = update.fittingSize
      update.frame = NSRect(x: isBelow(bounds.width) ? 0 : bounds.width - size.width, y: isBelow(bounds.width) ? 48 : 4, width: min(size.width, bounds.width), height: size.height)
    } else {
      let size = fine.intrinsicContentSize
      fine.frame = NSRect(x: bounds.width - size.width - 2, y: 10, width: size.width + 4, height: size.height)
      tick.frame = NSRect(x: fine.frame.minX - 18, y: 10, width: 16, height: 16)
    }
  }
}

// MARK: Controls

extension NSScrollView {
  /// Gives the keys to a control in it, which may be far from what the person looks at, so the page stays where it is.
  func focus(_ control: NSControl) {
    let seen = contentView.bounds.origin
    window?.makeFirstResponder(control)
    contentView.scroll(to: seen)
    reflectScrolledClipView(contentView)
  }
}

extension NSControl {
  /// With some space around it. A click leaves the page where it is, as the control is on screen already.
  func scrollToFocus(_ space: CGFloat) { if NSApp.currentEvent?.type != .leftMouseDown { scrollToVisible(bounds.insetBy(dx: 0, dy: -space)) } }
}

/// One of a few words or numbers.
final class ChoiceControl: NSSegmentedControl {
  private let now: () -> Int?, pick: (Int) -> Void
  var onPick: () -> Void = {}

  init(_ name: String, _ titles: [String], _ now: @escaping () -> Int?, _ pick: @escaping (Int) -> Void) {
    (self.now, self.pick) = (now, pick)
    super.init(frame: .zero)
    segmentCount = titles.count
    for (index, title) in titles.enumerated() { setLabel(title, forSegment: index) }
    trackingMode = .selectOne
    segmentDistribution = .fit
    target = self
    action = #selector(picked)
    setAccessibilityLabel(name)
    show()
  }
  required init?(coder: NSCoder) { fatalError() }

  func show() { selectedSegment = now() ?? 0 }
  @objc private func picked() { pick(selectedSegment); onPick() }

  override var acceptsFirstResponder: Bool { true }
  override var canBecomeKeyView: Bool { true }
  override func becomeFirstResponder() -> Bool { scrollToFocus(60); return super.becomeFirstResponder() }
  override func keyDown(with event: NSEvent) {
    guard event.keyCode == 123 || event.keyCode == 124 else { return super.keyDown(with: event) }
    selectedSegment = min(segmentCount - 1, max(0, selectedSegment + (event.keyCode == 123 ? -1 : 1)))
    picked()
  }
}

/// Something that is on or off, or one of several. What it looks like is up to each kind.
class OptionButton: NSButton, Painted {
  private let now: () -> Bool, pick: () -> Void
  var onPick: () -> Void = {}
  private(set) var hovered = false { didSet { repaint() } }
  private(set) var focused = false { didSet { repaint() } }
  var isChosen: Bool { now() }

  init(_ name: String, _ now: @escaping () -> Bool, _ pick: @escaping () -> Void) {
    (self.now, self.pick) = (now, pick)
    super.init(frame: .zero)
    title = ""
    isBordered = false
    focusRingType = .none
    wantsLayer = true
    target = self
    action = #selector(picked)
    setAccessibilityRole(.radioButton)
    setAccessibilityLabel(name)
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    show()
  }
  required init?(coder: NSCoder) { fatalError() }

  func show() {
    setAccessibilityValue(isChosen ? 1 : 0)
    repaint()
  }
  @objc private func picked() { pick(); onPick(); show() }

  func paint() { needsDisplay = true }
  override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); repaint() }
  override var mouseDownCanMoveWindow: Bool { false }
  override func mouseEntered(with event: NSEvent) { hovered = true }
  override func mouseExited(with event: NSEvent) { hovered = false }
  override var acceptsFirstResponder: Bool { true }
  override var canBecomeKeyView: Bool { true }
  override func becomeFirstResponder() -> Bool { focused = true; scrollToFocus(40); return true }
  override func resignFirstResponder() -> Bool { focused = false; return true }
  override func keyDown(with event: NSEvent) { if [36, 49, 76].contains(event.keyCode) { performClick(nil) } else { super.keyDown(with: event) } }
}

/// One of the search engines, as its logo. The one in use has a ring.
private final class EngineButton: OptionButton {
  init(_ engine: SearchEngine) {
    super.init(engine.title, { engine == .chosen }) { SearchEngine.chosen = engine }
    image = engine.logo?.copy() as? NSImage
    image?.size = NSSize(width: 22, height: 22)
    imagePosition = .imageOnly
    layer?.cornerRadius = 10
    toolTip = engine.title
  }
  required init?(coder: NSCoder) { fatalError() }

  override func paint() {
    layer?.backgroundColor = (hovered || focused ? Style.buttonPressed : Style.buttonHover).cgColor
    layer?.borderWidth = isChosen ? 2 : focused ? 1 : 0
    layer?.borderColor = (isChosen ? Style.accent : Style.edge).cgColor
  }
}

/// A button with text, for the app's own pages.
final class TextButton: NSButton, Painted {
  var run: () -> Void
  private var hovered = false { didSet { repaint() } }
  private var pressed = false { didSet { repaint() } }
  private var focused = false { didSet { repaint() } }
  override var isEnabled: Bool { didSet { showText(); repaint() } }

  init(_ text: String, _ label: String? = nil, _ run: @escaping () -> Void) {
    self.run = run
    super.init(frame: .zero)
    title = text
    isBordered = false
    focusRingType = .none
    wantsLayer = true
    layer?.cornerRadius = Style.radius
    target = self
    action = #selector(clicked)
    setAccessibilityLabel(label ?? text)
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    showText()
    repaint()
  }
  required init?(coder: NSCoder) { fatalError() }

  private func showText() { attributedTitle = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: isEnabled ? Style.text : Style.dim]) }
  override var fittingSize: NSSize { NSSize(width: ceil(attributedTitle.size().width) + 3 * Style.gap, height: Style.control) }
  @objc private func clicked() { run() }

  func paint() {
    layer?.backgroundColor = (isEnabled && (hovered || pressed) ? Style.buttonPressed : Style.buttonHover).cgColor
    layer?.borderWidth = focused ? 1 : 0
    layer?.borderColor = Style.edge.cgColor
  }
  override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); repaint() }
  override var mouseDownCanMoveWindow: Bool { false }
  override func mouseEntered(with event: NSEvent) { hovered = true }
  override func mouseExited(with event: NSEvent) { hovered = false }
  override func mouseDown(with event: NSEvent) { pressed = true; super.mouseDown(with: event); pressed = false }
  override var acceptsFirstResponder: Bool { isEnabled }
  override var canBecomeKeyView: Bool { isEnabled }
  override func becomeFirstResponder() -> Bool { focused = true; scrollToFocus(40); return true }
  override func resignFirstResponder() -> Bool { focused = false; return true }
  override func keyDown(with event: NSEvent) { if [36, 49, 76].contains(event.keyCode) { performClick(nil) } else { super.keyDown(with: event) } }
}
