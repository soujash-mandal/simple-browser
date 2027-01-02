import AppKit

/// What there is to know and to change about the site, under the button at the start of the address field.
final class SitePanel: NSPanel, NSWindowDelegate {
  static let width: CGFloat = 320
  private unowned let browser: Browser
  private(set) var shown: String? // The site, as SitePermissions names it
  private(set) var closedAt = 0.0 // When a click outside closed it
  private weak var button: SiteButton?
  private let back = BarView() // Clear, over the glass
  private var controls: [NSControl] = []

  init(_ browser: Browser) {
    self.browser = browser
    super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    isReleasedWhenClosed = false
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    animationBehavior = .none
    collectionBehavior = [.fullScreenAuxiliary, .transient]
    delegate = self
    setAccessibilityLabel("Site Permissions")
    contentView = glass(around: back)
  }

  override var canBecomeKey: Bool { true }
  var isOpen: Bool { shown != nil }

  /// Under its button, in line with the start of the address field.
  func open(for page: URL, under button: SiteButton) {
    guard let window = button.window, let host = page.host, let site = SitePermissions.site(of: page) else { return }
    shown = site
    self.button = button
    let height = fill(site, host, page)
    let place = window.convertToScreen(button.convert(button.bounds, to: nil)), screen = window.screen?.visibleFrame ?? place
    let x = max(screen.minX + Style.gap, min(place.minX - 4, screen.maxX - Style.gap - SitePanel.width))
    setFrame(NSRect(x: x, y: max(screen.minY + Style.gap, place.minY - Style.gap - height), width: SitePanel.width, height: height), display: true)
    if parent !== window { parent?.removeChildWindow(self); window.addChildWindow(self, ordered: .above) }
    makeKeyAndOrderFront(nil)
    makeFirstResponder(nil)
    invalidateShadow()
    button.isOpen = true
  }

  func hide() {
    guard isOpen else { return }
    shown = nil
    button?.isOpen = false
    let window = parent, hadKeys = isKeyWindow
    makeFirstResponder(nil)
    parent?.removeChildWindow(self)
    orderOut(nil)
    if hadKeys { window?.makeKey() }
  }

  /// It closes when the tab moves on to another site.
  func refresh() { if isOpen, SitePermissions.site(of: browser.webPage) != shown { hide() } }

  func windowDidResignKey(_ notification: Notification) {
    guard isOpen else { return }
    closedAt = ProcessInfo.processInfo.systemUptime
    hide()
  }

  /// Gives the height.
  private func fill(_ site: String, _ host: String, _ page: URL) -> CGFloat {
    back.subviews.forEach { $0.removeFromSuperview() }
    let isSafe = page.scheme?.lowercased() == "https" && browser.active.page.hasOnlySecureContent
    let name = label(SiteIcon.site(of: host), 14, .semibold, wraps: false), icon = NSImageView(), lock = NSImageView()
    let connection = label(isSafe ? "Connection is secure" : "Connection is not secure", 12, color: isSafe ? Style.dim : Style.text, wraps: false)
    icon.image = SiteIcon.face(of: Bookmark(id: UUID(), title: name.stringValue, url: page)) // As for a shortcut
    icon.imageScaling = .scaleProportionallyUpOrDown
    lock.image = NSImage(systemSymbolName: isSafe ? "lock.fill" : "lock.open.fill", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 10, weight: .medium))
    lock.contentTintColor = isSafe ? .systemGreen : .systemOrange
    for view in [icon, lock] { view.setAccessibilityElement(false) }
    name.lineBreakMode = .byTruncatingMiddle
    name.toolTip = SitePermissions.name(of: site)
    let list = PermissionList(site), lines = [BarView(.separatorColor), BarView(.separatorColor)]
    let clear = PanelRow("Clear Cookies and Site Data…", symbol: "trash") { [weak self] in
      guard let self else { return }
      hide()
      browser.askToClearData(of: host, in: browser.active.page)
    }
    let settings = PanelRow("Site Settings…", symbol: "gearshape") { [weak self] in
      guard let self else { return }
      hide()
      browser.openSettings(of: site)
    }
    ([icon, name, lock, connection, list, clear, settings] + lines).forEach(back.addSubview)
    controls = list.choices + [clear, settings]

    let gap = Style.gap, left = 2 * gap, width = SitePanel.width - 2 * left
    icon.frame = NSRect(x: left, y: left, width: 36, height: 36)
    name.frame = NSRect(x: left + 46, y: left, width: width - 46, height: 18)
    lock.frame = NSRect(x: left + 47, y: left + 20, width: 14, height: 14)
    connection.frame = NSRect(x: left + 62, y: left + 19, width: width - 62, height: 16)
    var y = left + 36 + 12
    lines[0].frame = NSRect(x: left, y: y, width: width, height: 1)
    y += 1 + gap / 2
    list.frame = NSRect(x: left, y: y, width: width, height: list.height(width))
    y = list.frame.maxY + gap / 2
    lines[1].frame = NSRect(x: left, y: y, width: width, height: 1)
    y += 1 + gap
    for row in [clear, settings] {
      row.frame = NSRect(x: gap, y: y, width: SitePanel.width - 2 * gap, height: Style.control)
      y += Style.control
    }
    return y + gap
  }

  // MARK: Keys

  override func cancelOperation(_ sender: Any?) { hide() }
  override func keyDown(with event: NSEvent) {
    switch event.keyCode {
    case 53: hide() // Esc
    case 125: move(1)
    case 126: move(-1)
    case 48: move(event.modifierFlags.contains(.shift) ? -1 : 1)
    default: super.keyDown(with: event)
    }
  }
  private func move(_ by: Int) {
    let now = controls.firstIndex { $0 === firstResponder } ?? (by > 0 ? -1 : 0)
    makeFirstResponder(controls[(now + by + controls.count) % controls.count])
  }
}
