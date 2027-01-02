import AppKit

/// The list under the address field. It never takes the keyboard, so typing carries on.
final class SuggestionList: NSPanel {
  private(set) var visits: [Visit] = []
  private(set) var chosen: Int? { didSet { rows.enumerated().forEach { $1.isChosen = $0 == chosen } } }
  private var rows: [SuggestionRow] = []
  private(set) var isPaused = false // Hidden only until the window is in use again
  var onPick: (Visit) -> Void = { _ in }

  init() {
    super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    isReleasedWhenClosed = false
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    collectionBehavior = [.fullScreenAuxiliary, .transient]
    let back = BarView(Style.front)
    back.layer?.cornerRadius = Style.radius
    back.layer?.borderWidth = 1
    back.border = Style.border
    back.layer?.masksToBounds = true
    contentView = back
    NotificationCenter.default.addObserver(self, selector: #selector(pause), name: NSApplication.didResignActiveNotification, object: nil)
  }

  override var canBecomeKey: Bool { false }

  func show(_ visits: [Visit], for typed: String, under field: NSView) {
    guard !visits.isEmpty, let window = field.window else { return hide() }
    self.visits = visits
    let place = window.convertToScreen(field.convert(field.bounds, to: nil))
    let height = CGFloat(visits.count) * SuggestionRow.height + Style.gap
    setFrame(NSRect(x: place.minX, y: place.minY - height - Style.gap / 2, width: place.width, height: height), display: false)
    rows.forEach { $0.removeFromSuperview() }
    rows = visits.enumerated().map { index, visit in
      let row = SuggestionRow(visit, typed)
      row.frame = NSRect(x: Style.gap / 2, y: Style.gap / 2 + CGFloat(index) * SuggestionRow.height, width: place.width - Style.gap, height: SuggestionRow.height)
      row.onPick = { [weak self] in self?.onPick(visit) }
      contentView?.addSubview(row)
      return row
    }
    chosen = nil
    if parent !== window { parent?.removeChildWindow(self); window.addChildWindow(self, ordered: .above) }
    orderFront(nil)
  }

  @objc func pause() {
    guard isVisible else { return }
    hide()
    isPaused = true
  }

  func hide() {
    isPaused = false
    parent?.removeChildWindow(self)
    orderOut(nil)
    visits = []
    chosen = nil
  }

  /// Moves through the list, and past either end back to what was typed.
  func step(_ by: Int) -> Visit? {
    let next = (chosen ?? (by > 0 ? -1 : visits.count)) + by
    chosen = visits.indices.contains(next) ? next : nil
    return chosen.map { visits[$0] }
  }
}

final class SuggestionRow: BarView {
  static let height: CGFloat = 32
  private let icon = NSImageView()
  private let text = NSTextField(labelWithString: "")
  private let note: NSTextField // At the end
  private var hovered = false { didSet { showState() } }
  var isChosen = false { didSet { showState() } }
  var onPick: () -> Void = {}

  init(_ visit: Visit, _ typed: String, icon image: NSImage? = nil, note: String = "") {
    self.note = label(note, 12, color: Style.dim, wraps: false)
    super.init()
    layer?.cornerRadius = Style.radius - 2
    icon.image = image ?? SiteIcon.known(for: visit.url)
    icon.contentTintColor = Style.dim
    let line = NSMutableAttributedString(string: visit.title.isEmpty ? visit.short : visit.title, attributes: [.foregroundColor: Style.text])
    if !visit.title.isEmpty { line.append(NSAttributedString(string: "  \(visit.short)", attributes: [.foregroundColor: Style.dim])) }
    line.addAttribute(.font, value: NSFont.systemFont(ofSize: 13), range: NSRange(location: 0, length: line.length))
    for word in Visit.shorten(typed).split(separator: " ") { // The part that was typed stands out
      let found = (line.string as NSString).range(of: String(word), options: .caseInsensitive)
      if found.location != NSNotFound { line.addAttributes([.font: NSFont.systemFont(ofSize: 13, weight: .bold), .foregroundColor: Style.text], range: found) }
    }
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byTruncatingTail
    line.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: line.length))
    text.attributedStringValue = line
    [icon, text, self.note].forEach(addSubview)
    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setAccessibilityLabel(note.isEmpty ? line.string : "\(line.string), \(note)")
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
  }
  required init?(coder: NSCoder) { fatalError() }

  private func showState() { color = isChosen ? Style.suggested : hovered ? Style.hover : nil }

  override func layout() {
    super.layout()
    icon.frame = NSRect(x: Style.gap / 2, y: (bounds.height - 16) / 2, width: 16, height: 16)
    let height = text.intrinsicContentSize.height
    let wide = note.stringValue.isEmpty ? 0 : ceil(note.intrinsicContentSize.width) + Style.gap, small = note.intrinsicContentSize.height
    note.frame = NSRect(x: bounds.width - wide, y: (bounds.height - small) / 2, width: wide, height: small)
    text.frame = NSRect(x: icon.frame.maxX + Style.gap, y: (bounds.height - height) / 2, width: max(0, bounds.width - icon.frame.maxX - 2 * Style.gap - wide), height: height)
  }

  override var mouseDownCanMoveWindow: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
  override func mouseEntered(with event: NSEvent) { hovered = true }
  override func mouseExited(with event: NSEvent) { hovered = false }
  override func mouseUp(with event: NSEvent) { onPick() }
  override func accessibilityPerformPress() -> Bool { onPick(); return true }
}

/// Typing in the address field: finishes the address, and lists visited pages that fit.
extension Browser: NSTextFieldDelegate {
  func controlTextDidBeginEditing(_ notification: Notification) { typing = "" }
  func controlTextDidEndEditing(_ notification: Notification) { suggestions.hide() }

  func controlTextDidChange(_ notification: Notification) {
    guard let editor = row.address.currentEditor() as? NSTextView, !editor.hasMarkedText() else { return }
    let text = editor.string
    let added = text.count > typing.count && text.hasPrefix(typing) // Not after deleting, or it would come straight back
    let atEnd = editor.selectedRange() == NSRange(location: text.utf16.count, length: 0)
    typing = text
    completion = added && atEnd ? History.shared.complete(text) : nil
    if let completion, completion.text != text {
      editor.string = completion.text
      editor.setSelectedRange(NSRange(location: text.utf16.count, length: completion.text.utf16.count - text.utf16.count))
    }
    showSuggestions()
    showIcon()
  }

  private func showSuggestions() { suggestions.show(History.shared.suggest(typing), for: typing, under: row.field) }

  /// Brings the list back after another window or app was in use.
  func resumeSuggestions() {
    if suggestions.isPaused, row.address.window?.isKeyWindow == true, row.address.currentEditor() != nil { showSuggestions() }
  }

  func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
    switch command {
    case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:)):
      guard suggestions.isVisible else { return false }
      let visit = suggestions.step(command == #selector(NSResponder.moveDown(_:)) ? 1 : -1)
      completion = visit.map { ($0.url.absoluteString, $0.url) }
      textView.string = visit?.url.absoluteString ?? typing
      textView.setSelectedRange(NSRange(location: textView.string.utf16.count, length: 0))
      showIcon()
      return true
    case #selector(NSResponder.cancelOperation(_:)):
      // First back to what was typed, then to the page's own address.
      if suggestions.isVisible {
        suggestions.hide()
        textView.string = typing
      } else {
        row.address.abortEditing()
        update()
        focusAddress(nil)
      }
      completion = nil
      showIcon()
      return true
    default:
      return false
    }
  }
}
