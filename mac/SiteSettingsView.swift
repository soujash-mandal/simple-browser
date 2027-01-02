import AppKit

/// What can be set for one site, from the menu at the start of the address field: what it may use, and the data it keeps.
final class SiteSettingsView: BarView, OwnView {
  private static let width: CGFloat = 560, space: CGFloat = 12

  private let scroll = NSScrollView(), all = BarView()
  private let icon = NSImageView(), name: NSTextField, address: NSTextField
  private let permissions: PermissionList, tiles: [SettingsTile]

  init(_ browser: Browser, _ site: String) {
    let host = URL(string: site)?.host ?? ""
    name = label(SiteIcon.site(of: host), 22, .semibold, wraps: false)
    address = label(site, 12, color: Style.dim, wraps: false)
    permissions = PermissionList(site)
    let clear = TextButton("Clear…", "Clear Cookies and Site Data…") { [weak browser] in browser?.askToClearData(of: host) }
    let more = TextButton("Open Settings") { [weak browser] in browser?.openSettings(nil) }
    tiles = [
      SettingsTile("Permissions", "hand.raised", 1, [permissions],
                   end: label("With Ask, the site has to ask first. Reload the page after you change the location.", 12, color: Style.dim)),
      SettingsTile("Cookies and site data", "trash", 1, [label("What the site keeps on this Mac, such as your sign-in.", 13)], end: clear),
      SettingsTile("All sites", "gearshape", 1, [label("The settings of the whole browser, with the permissions of every site.", 13)], end: more),
    ]
    super.init(Style.page)
    if let url = URL(string: site) { icon.image = SiteIcon.face(of: Bookmark(id: UUID(), title: name.stringValue, url: url)) } // As for a shortcut
    icon.imageScaling = .scaleProportionallyUpOrDown
    icon.setAccessibilityElement(false)
    for text in [name, address] { text.lineBreakMode = .byTruncatingMiddle }
    scroll.documentView = all
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.scrollerStyle = .overlay
    scroll.automaticallyAdjustsContentInsets = false
    addSubview(scroll)
    ([icon, name, address] + tiles).forEach(all.addSubview)
    let controls: [NSControl] = permissions.choices + [clear, more]
    for (control, next) in zip(controls, controls.dropFirst() + controls.prefix(1)) { control.nextKeyView = next }
  }
  required init?(coder: NSCoder) { fatalError() }

  override var mouseDownCanMoveWindow: Bool { false }
  override func mouseDown(with event: NSEvent) {} // Nothing gets through to the page below

  func focus() { layoutSubtreeIfNeeded(); scroll.focus(permissions.choices[0]) }
  func stop() {}
  func refresh() { permissions.show() }

  override func layout() {
    super.layout()
    scroll.frame = bounds
    let margin = 3 * Style.gap, width = min(SiteSettingsView.width, max(0, bounds.width - 2 * margin)), left = ((bounds.width - width) / 2).rounded()
    icon.frame = NSRect(x: left, y: margin + 6, width: 32, height: 32)
    name.frame = NSRect(x: left + 42, y: margin, width: max(0, width - 42), height: 28)
    address.frame = NSRect(x: left + 42, y: margin + 28, width: max(0, width - 42), height: 16)
    var y = margin + 44 + 2 * Style.gap
    for tile in tiles {
      tile.frame = NSRect(x: left, y: y, width: width, height: tile.height(width))
      y = tile.frame.maxY + SiteSettingsView.space
    }
    all.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(y - SiteSettingsView.space + margin, bounds.height))
  }
}

/// What a site has to ask for, each with the answer at the right. It follows a change that is made elsewhere.
final class PermissionList: BarView, TilePart {
  private static let row: CGFloat = 40
  private let site: String
  private let rows: [(what: SitePermission, icon: NSImageView, name: NSTextField, choice: ChoiceControl)]
  var choices: [ChoiceControl] { rows.map(\.choice) }

  init(_ site: String) {
    self.site = site
    let values: [Bool?] = [nil, true, false]
    rows = SitePermission.supported.map { what in
      let icon = NSImageView()
      icon.setAccessibilityElement(false)
      return (what, icon, label(what.title, 13, wraps: false), ChoiceControl(what.title, ["Ask", "Allow", "Block"], { values.firstIndex(of: SitePermissions.answer(what, for: site)) }) { SitePermissions.set(values[$0], what, for: site) })
    }
    super.init()
    for row in rows {
      row.choice.selectedSegmentBezelColor = Style.color(NSColor(white: 0.45, alpha: 1), NSColor(white: 0.35, alpha: 1)) // Not blue. macOS makes the text on it white
      [row.icon, row.name, row.choice].forEach(addSubview)
    }
    NotificationCenter.default.addObserver(self, selector: #selector(show), name: SitePermissions.changed, object: nil)
    show()
  }
  required init?(coder: NSCoder) { fatalError() }
  override var mouseDownCanMoveWindow: Bool { false }
  func height(_ width: CGFloat) -> CGFloat { CGFloat(rows.count) * PermissionList.row }

  @objc func show() {
    for row in rows {
      let answer = SitePermissions.answer(row.what, for: site)
      row.choice.show()
      row.icon.image = NSImage(systemSymbolName: row.what.symbol(answer), accessibilityDescription: nil)
      row.icon.contentTintColor = answer == false ? Style.dim : Style.text
    }
  }

  override func layout() {
    super.layout()
    for (index, row) in rows.enumerated() {
      let middle = (CGFloat(index) + 0.5) * PermissionList.row, size = row.choice.fittingSize, high = row.name.intrinsicContentSize.height
      row.icon.frame = NSRect(x: 0, y: middle - 10, width: 20, height: 20)
      row.choice.frame = NSRect(x: bounds.width - size.width, y: (middle - size.height / 2).rounded(), width: size.width, height: size.height)
      row.name.frame = NSRect(x: 28, y: (middle - high / 2).rounded(), width: max(0, row.choice.frame.minX - 28 - Style.gap), height: high)
    }
  }
}
