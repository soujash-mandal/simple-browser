import AppKit

/// What the tiles of the Settings page are made of, besides text and buttons.

func fileSize(_ bytes: Int) -> String { bytes.formatted(.byteCount(style: .file, spellsOutZero: false)) }

/// One bar for everything that was downloaded, split by site, with the names and sizes below it.
final class SpaceBar: BarView, TilePart {
  private static let high: CGFloat = 12, line: CGFloat = 18, colors = [Style.accent, Style.second, Style.third]
  private let parts: [(name: String, bytes: Int)], names: [NSTextField]

  init(_ space: VideoLibrary.Space?) { // None while it is measured
    parts = space?.parts ?? []
    names = parts.map { part in
      let name = label("\(part.name) \(fileSize(part.bytes))", 12, color: Style.dim, wraps: false)
      name.lineBreakMode = .byTruncatingMiddle
      name.toolTip = name.stringValue
      return name
    }
    super.init()
    names.forEach(addSubview)
  }
  required init?(coder: NSCoder) { fatalError() }
  override var mouseDownCanMoveWindow: Bool { false }

  /// Beside each other as long as there is room.
  private func places(_ width: CGFloat) -> [NSRect] {
    var x: CGFloat = 0, y = SpaceBar.high + Style.gap
    return names.map { name in
      let wide = min(width, 12 + ceil(name.intrinsicContentSize.width) + 4)
      if x > 0, x + wide > width { x = 0; y += SpaceBar.line }
      defer { x += wide + 12 }
      return NSRect(x: x, y: y, width: wide, height: SpaceBar.line)
    }
  }
  func height(_ width: CGFloat) -> CGFloat { places(width).last?.maxY ?? SpaceBar.high }

  override func layout() {
    super.layout()
    for (name, place) in zip(names, places(bounds.width)) { name.frame = NSRect(x: place.minX + 10, y: place.minY + 1, width: place.width - 10, height: 16) }
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    let bar = NSRect(x: 0, y: 0, width: bounds.width, height: SpaceBar.high), space = Style.tight
    for (color, place) in zip(SpaceBar.colors, places(bounds.width)) {
      color.setFill()
      NSBezierPath(roundedRect: NSRect(x: place.minX, y: place.midY - 4, width: 8, height: 8), xRadius: 2, yRadius: 2).fill()
    }
    NSBezierPath(roundedRect: bar, xRadius: 6, yRadius: 6).addClip()
    if parts.isEmpty { Style.track.setFill(); return bar.fill() }
    let least: CGFloat = 4, room = bar.width - space * CGFloat(parts.count - 1) - least * CGFloat(parts.count) // Also the smallest can be seen
    let all = CGFloat(parts.map(\.bytes).reduce(0, +))
    var x: CGFloat = 0
    for (color, part) in zip(SpaceBar.colors, parts) {
      let wide = least + room * CGFloat(part.bytes) / all
      color.setFill()
      NSRect(x: x, y: 0, width: wide, height: bar.height).fill(using: .sourceOver)
      x += wide + space
    }
  }
}

/// How many pages the history has, and beside that a bar for each of the last days.
final class HistoryFacts: BarView, TilePart {
  private let number: NSTextField, text: NSTextField, days: DayBars

  init(_ pages: Int, _ days: [Int], until today: Date) {
    number = bigNumber(pages.formatted())
    text = label(pages == 1 ? "page on this Mac" : "pages on this Mac", 12, color: Style.dim, wraps: false)
    self.days = DayBars(days, until: today)
    super.init()
    [number, text, self.days].forEach(addSubview)
  }
  required init?(coder: NSCoder) { fatalError() }
  override var mouseDownCanMoveWindow: Bool { false }
  func height(_ width: CGFloat) -> CGFloat { 76 }

  override func layout() {
    super.layout()
    let left = ceil(max(number.intrinsicContentSize.width, text.intrinsicContentSize.width)) + 4, high = number.intrinsicContentSize.height
    number.frame = NSRect(x: -2, y: 0, width: left, height: high)
    text.frame = NSRect(x: -2, y: high + 8, width: left, height: 16)
    let wide = min(250, bounds.width - left - 2 * Style.gap)
    days.frame = NSRect(x: bounds.width - wide, y: 0, width: wide, height: bounds.height)
  }
}

/// Today is at the end, in blue.
private final class DayBars: BarView {
  private static let text: CGFloat = 18
  private let pages: [Int], days: [Date]
  private var tips: [NSString] = [] // macOS doesn't hold on to them

  init(_ pages: [Int], until today: Date) {
    self.pages = pages
    days = pages.indices.map { Calendar.current.date(byAdding: .day, value: $0 - pages.count + 1, to: today) ?? today }
    super.init()
    setAccessibilityElement(true)
    setAccessibilityRole(.image)
    setAccessibilityLabel("Pages by the day you last visited them. " + pages.indices.map { "\(name($0)): \(pages[$0])" }.joined(separator: ", "))
  }
  required init?(coder: NSCoder) { fatalError() }
  override var mouseDownCanMoveWindow: Bool { false }

  private func name(_ index: Int) -> String { index == pages.count - 1 ? "Today" : days[index].formatted(.dateTime.weekday(.wide)) }
  private var column: CGFloat { bounds.width / CGFloat(pages.count) }

  override func layout() {
    super.layout()
    removeAllToolTips()
    tips = pages.indices.map { "\(name($0)): \(pages[$0].formatted()) page\(pages[$0] == 1 ? "" : "s") last visited that day" as NSString }
    for (index, tip) in tips.enumerated() { addToolTip(NSRect(x: CGFloat(index) * column, y: 0, width: column, height: bounds.height), owner: tip, userData: nil) }
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    let most = max(1, pages.max() ?? 1), high = bounds.height - DayBars.text
    for (index, count) in pages.enumerated() {
      let isToday = index == pages.count - 1, tall = count == 0 ? 2 : max(4, high * CGFloat(count) / CGFloat(most))
      let place = NSRect(x: CGFloat(index) * column + 3, y: high - tall, width: column - 6, height: tall)
      (isToday ? Style.accent : Style.third).setFill()
      NSBezierPath(roundedRect: place, xRadius: min(3, tall / 2), yRadius: min(3, tall / 2)).fill()
      let day = days[index].formatted(.dateTime.weekday(column < 30 ? .narrow : .abbreviated)) as NSString
      let look: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: isToday ? .semibold : .regular), .foregroundColor: isToday ? Style.text : Style.dim]
      day.draw(at: NSPoint(x: place.midX - day.size(withAttributes: look).width / 2, y: high + 3), withAttributes: look)
    }
  }
}

/// The programs that downloads need, and if they are there.
final class ToolList: BarView, TilePart {
  private static let row: CGFloat = 24
  private let rows: [(name: NSTextField, icon: NSImageView, state: NSTextField)]

  init(missing: [String]) {
    rows = VideoDownload.programs.map { program in
      let isThere = !missing.contains(program), icon = NSImageView()
      icon.image = NSImage(systemSymbolName: isThere ? "checkmark.circle.fill" : "exclamationmark.triangle.fill", accessibilityDescription: nil)
      icon.contentTintColor = isThere ? .systemGreen : .systemOrange
      icon.setAccessibilityElement(false)
      return (label(program, 13, wraps: false), icon, label(isThere ? "Ready" : "Missing", 13, wraps: false))
    }
    super.init()
    for row in rows { [row.name, row.icon, row.state].forEach(addSubview) }
  }
  required init?(coder: NSCoder) { fatalError() }
  override var mouseDownCanMoveWindow: Bool { false }
  func height(_ width: CGFloat) -> CGFloat { CGFloat(rows.count) * ToolList.row }

  override func layout() {
    super.layout()
    for (index, row) in rows.enumerated() {
      let y = CGFloat(index) * ToolList.row + 4, wide = ceil(row.state.intrinsicContentSize.width) + 4
      row.state.frame = NSRect(x: bounds.width - wide + 2, y: y, width: wide, height: 16)
      row.icon.frame = NSRect(x: row.state.frame.minX - 17, y: y, width: 16, height: 16)
      row.name.frame = NSRect(x: -2, y: y, width: max(0, row.icon.frame.minX), height: 16)
    }
  }
}

// MARK: Controls

/// A circle with its name. The chosen one has a thick ring.
final class RadioButton: OptionButton {
  private let name: NSAttributedString

  override init(_ name: String, _ now: @escaping () -> Bool, _ pick: @escaping () -> Void) {
    self.name = NSAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: Style.text])
    super.init(name, now, pick)
    layer?.cornerRadius = 6
  }
  required init?(coder: NSCoder) { fatalError() }
  override var fittingSize: NSSize { NSSize(width: 6 + 14 + 9 + ceil(name.size().width) + 8, height: Style.control) }

  override func paint() {
    super.paint()
    layer?.backgroundColor = hovered ? Style.hover.cgColor : nil
    layer?.borderWidth = focused ? 1 : 0
    layer?.borderColor = Style.edge.cgColor
  }

  override func draw(_ dirtyRect: NSRect) {
    let wide: CGFloat = isChosen ? 4.5 : 1.5
    let ring = NSBezierPath(ovalIn: NSRect(x: 6, y: bounds.midY - 7, width: 14, height: 14).insetBy(dx: wide / 2, dy: wide / 2))
    ring.lineWidth = wide
    (isChosen ? Style.accent : Style.dim).setStroke()
    ring.stroke()
    name.draw(at: NSPoint(x: 29, y: ((bounds.height - name.size().height) / 2).rounded()))
  }
}

final class SwitchButton: OptionButton {
  override init(_ name: String, _ now: @escaping () -> Bool, _ pick: @escaping () -> Void) {
    super.init(name, now, pick)
    setAccessibilityRole(.checkBox)
    setAccessibilitySubrole(.switch)
    layer?.cornerRadius = 12
  }
  required init?(coder: NSCoder) { fatalError() }
  override var fittingSize: NSSize { NSSize(width: 38, height: 24) }

  override func paint() {
    super.paint()
    layer?.borderWidth = focused ? 1 : 0
    layer?.borderColor = Style.edge.cgColor
  }

  override func draw(_ dirtyRect: NSRect) {
    let all = bounds.insetBy(dx: 2, dy: 2)
    (isChosen ? Style.accent : Style.third).setFill()
    NSBezierPath(roundedRect: all, xRadius: all.height / 2, yRadius: all.height / 2).fill()
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: isChosen ? all.maxX - 18 : all.minX + 2, y: all.midY - 8, width: 16, height: 16)).fill()
  }
}

/// Parts beside each other, or below each other when there is no room.
final class PartRow: BarView, TilePart {
  private let parts: [NSView]
  init(_ parts: [NSView]) {
    self.parts = parts
    super.init()
    parts.forEach(addSubview)
  }
  required init?(coder: NSCoder) { fatalError() }
  override var mouseDownCanMoveWindow: Bool { false }

  private func places(_ width: CGFloat) -> [NSRect] {
    let sizes = parts.map(\.fittingSize)
    if sizes.map(\.width).reduce(CGFloat(parts.count - 1) * Style.gap, +) <= width {
      let high = sizes.map(\.height).max() ?? 0
      var x: CGFloat = 0
      return sizes.map { size in
        defer { x += size.width + Style.gap }
        return NSRect(x: x, y: ((high - size.height) / 2).rounded(), width: size.width, height: size.height)
      }
    }
    var y: CGFloat = 0
    return sizes.map { size in
      defer { y += size.height + Style.gap }
      return NSRect(x: 0, y: y, width: min(width, size.width), height: size.height)
    }
  }
  func height(_ width: CGFloat) -> CGFloat { places(width).map(\.maxY).max() ?? 0 }
  override func layout() {
    super.layout()
    for (part, place) in zip(parts, places(bounds.width)) { part.frame = place }
  }
}

final class RadioList: BarView, TilePart {
  private let buttons: [RadioButton]
  init(_ name: String, _ buttons: [RadioButton]) {
    self.buttons = buttons
    super.init()
    buttons.forEach(addSubview)
    setAccessibilityElement(true)
    setAccessibilityRole(.radioGroup)
    setAccessibilityLabel(name)
  }
  required init?(coder: NSCoder) { fatalError() }
  override var mouseDownCanMoveWindow: Bool { false }
  func height(_ width: CGFloat) -> CGFloat { CGFloat(buttons.count) * Style.control }
  override func layout() {
    super.layout()
    for (index, button) in buttons.enumerated() { button.frame = NSRect(origin: NSPoint(x: -6, y: CGFloat(index) * Style.control), size: button.fittingSize) }
  }
}

/// What a switch is for, with the switch at the right.
final class SwitchRow: BarView, TilePart {
  private let text: NSTextField, button: SwitchButton
  init(_ text: String, _ button: SwitchButton) {
    self.text = label(text, 13, wraps: false)
    self.button = button
    super.init()
    self.text.setAccessibilityElement(false) // The switch says it
    [self.text, button].forEach(addSubview)
  }
  required init?(coder: NSCoder) { fatalError() }
  override var mouseDownCanMoveWindow: Bool { false }
  func height(_ width: CGFloat) -> CGFloat { 24 }
  override func layout() {
    super.layout()
    button.frame = NSRect(x: bounds.width - 36, y: 0, width: 38, height: 24)
    text.frame = NSRect(x: -2, y: 4, width: max(0, button.frame.minX - Style.gap), height: 16)
  }
}

/// How strong Ambient Mode is, beside a small window that shows it on a red site.
final class AmbientControl: BarView, TilePart {
  let slider = AmbientSlider()
  private let number = bigNumber("100%"), picture = AmbientPicture()

  init() {
    super.init()
    [number, slider, picture].forEach(addSubview)
    slider.target = self
    slider.action = #selector(slid)
    show()
  }
  required init?(coder: NSCoder) { fatalError() }
  override var mouseDownCanMoveWindow: Bool { false }
  func height(_ width: CGFloat) -> CGFloat { 112 }

  func show() {
    slider.integerValue = Ambient.chosen
    number.attributedStringValue = bigNumber("\(Ambient.chosen)%").attributedStringValue
    picture.needsDisplay = true
  }
  @objc private func slid() { Ambient.chosen = Int(slider.doubleValue.rounded()); show() }

  override func layout() {
    super.layout()
    let wide = min(200, (bounds.width * 0.4).rounded()), room = max(0, bounds.width - wide - 3 * Style.gap)
    number.frame = NSRect(x: -2, y: 16, width: room, height: number.intrinsicContentSize.height)
    slider.frame = NSRect(x: 0, y: number.frame.maxY + 12, width: room, height: 24)
    picture.frame = NSRect(x: bounds.width - wide, y: 0, width: wide, height: bounds.height)
  }
}

final class AmbientSlider: NSSlider {
  init() {
    super.init(frame: .zero)
    (minValue, maxValue, isContinuous) = (0, 100, true)
    setAccessibilityLabel("Ambient Mode, in percent")
  }
  required init?(coder: NSCoder) { fatalError() }
  override var mouseDownCanMoveWindow: Bool { false }
  override var acceptsFirstResponder: Bool { true }
  override var canBecomeKeyView: Bool { true }
  override func becomeFirstResponder() -> Bool { scrollToFocus(60); return super.becomeFirstResponder() }
  override func keyDown(with event: NSEvent) {
    guard event.keyCode == 123 || event.keyCode == 124 else { return super.keyDown(with: event) }
    integerValue += event.keyCode == 123 ? -5 : 5
    sendAction(action, to: target)
  }
}

private final class AmbientPicture: BarView {
  init() {
    super.init()
    border = Style.border
    layer?.borderWidth = 1
    layer?.cornerRadius = 10
    layer?.masksToBounds = true
    setAccessibilityElement(false)
  }
  required init?(coder: NSCoder) { fatalError() }
  override var mouseDownCanMoveWindow: Bool { false }

  override func draw(_ dirtyRect: NSRect) {
    let all = bounds, site = Style.hex(0xd6213f), bar: CGFloat = 24, side = (all.width * 0.3).rounded(), percent = Ambient.chosen
    func fill(_ color: NSColor, _ rect: NSRect, _ radius: CGFloat = 0) {
      color.setFill()
      NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
    }
    let deep = Style.isDark(effectiveAppearance) ? nil : BarColor.deep(site, percent)
    fill(BarColor.fit(site, percent), all)
    for (index, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() { fill(color, NSRect(x: 9 + 9 * CGFloat(index), y: 9, width: 5, height: 5), 2.5) }
    fill(Style.chosen, NSRect(x: side + 8, y: 7, width: all.width - side - 16, height: 10), 5)
    fill(deep ?? BarColor.fit(site, percent), NSRect(x: 5, y: bar + 2, width: side - 5, height: all.height - bar - 7), 7)
    for line in 0..<4 { fill(deep == nil ? Style.chosen : NSColor(white: 1, alpha: 0.25), NSRect(x: 11, y: bar + 11 + 14 * CGFloat(line), width: side - 17, height: 6), 3) }
    fill(Style.ground, NSRect(x: side + 5, y: bar, width: all.width, height: all.height))
    fill(site, NSRect(x: side + 5, y: bar, width: all.width, height: 26))
    for line in 0..<3 { fill(Style.chosen, NSRect(x: side + 15, y: bar + 38 + 13 * CGFloat(line), width: (all.width - side - 30) * (line == 2 ? 0.6 : 1), height: 6), 3) }
  }
}
