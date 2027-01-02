import AppKit

enum Style {
  static let gap: CGFloat = 8 // Every margin, and every space between controls
  static let tight: CGFloat = 2 // Between buttons that belong together
  static let control: CGFloat = 28
  static let radius: CGFloat = 8
  static let stripHeight: CGFloat = 40 // The height macOS gives a compact title bar
  static let piece: CGFloat = 36 // A round piece of glass with buttons, or with the address. As high as in Finder
  static let rowHeight = piece + 2 * gap
  static let island: CGFloat = 18 // The corners of the tabs at a side, in line with those of the window

  // Each colour is for dark, then for light. They follow the view they are drawn in.
  static let strip = color(gray(0.09), hex(0xe4e4e6)) // The bars, in the pictures of the settings
  static let onGlass = color(gray(0.9), hex(0x48484c)) // The names and the address there. Stronger than dim, as the page's colour is behind it
  static let front = color(gray(0.18), hex(0xfbfbfc)) // What comes over a page. Also the selected tab and the address, where macOS has no Liquid Glass
  static let page = color(gray(0.09), .white) // The app's own pages
  static let raised = color(gray(0.18), hex(0xebebed)) // Fields, buttons and cards on those
  static let ground = color(gray(0.09), .white) // An empty tab, and what is behind a web page
  static let text = color(gray(0.93), hex(0x1f1f21))
  static let dim = color(gray(0.62), hex(0x616165))
  static let hint = color(.placeholderTextColor, hex(0x616165)) // In an empty field
  static let border = color(gray(0.3), hex(0xd3d3d6))
  static let split = tint(0.26, 0.2) // Between Back and Forward
  static let arrow = color(.white, hex(0x1f1f21)), arrowOff = tint(0.6, 0.6) // Back and Forward. macOS makes a button that is off fainter still
  static let divider = color(gray(0.18), hex(0xd3d3d6)) // Between two parts of a page
  static let shade = color(NSColor(white: 0, alpha: 0.35), NSColor(white: 0, alpha: 0.12)) // Over what is behind an open folder
  static let hover = tint(0.08, 0.06) // Under the mouse
  static let chosen = tint(0.14, 0.08)
  static let suggested = tint(0.16, 0.08) // The suggestion that the keyboard is at
  static let buttonHover = tint(0.1, 0.06)
  static let buttonPressed = tint(0.2, 0.14)
  static let edge = tint(0.5, 0.5) // Around what the keyboard is at
  static let track = tint(0.15, 0.15) // Of a progress line
  static let buttonTrack = tint(0.25, 0.2) // The same in a button
  static let fill = tint(0.85, 0.75)
  static let second = tint(0.55, 0.45), third = tint(0.3, 0.25) // Parts of a chart, after the accent colour
  static let logoTop = color(.white, hex(0x4a4a50))
  static let logoBottom = color(NSColor(srgbRed: 0.886, green: 0.886, blue: 0.906, alpha: 1), hex(0x232326))
  static let blue = NSColor(srgbRed: 0.184, green: 0.486, blue: 0.965, alpha: 1) // As in the logo
  static let accent = ofAccent { color, _ in color }
  static let accentText = ofAccent { $0.blended(withFraction: $1 ? 0.4 : 0.3, of: $1 ? .white : .black) ?? $0 }
  static let accentPlate = ofAccent { $0.withAlphaComponent($1 ? 0.24 : 0.12) } // Behind that text
  static let night = NSAppearance(named: .darkAqua) // For what is dark in both themes, such as the player

  /// Made from the accent colour in use, for dark or light.
  private static func ofAccent(_ change: @escaping (NSColor, Bool) -> NSColor) -> NSColor {
    NSColor(name: nil) { look in
      var color = blue
      look.performAsCurrentDrawingAppearance { color = Accent.chosen.color.usingColorSpace(.sRGB) ?? blue }
      return change(color, isDark(look))
    }
  }
  static func isDark(_ look: NSAppearance) -> Bool { look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
  static func color(_ dark: NSColor, _ light: NSColor) -> NSColor { NSColor(name: nil) { isDark($0) ? dark : light } }
  private static func tint(_ white: CGFloat, _ black: CGFloat) -> NSColor { color(NSColor(white: 1, alpha: white), NSColor(white: 0, alpha: black)) }
  private static func gray(_ white: CGFloat) -> NSColor { NSColor(white: white, alpha: 1) }
  static func hex(_ rgb: Int) -> NSColor { NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1) }

  static func hint(_ text: String) -> NSAttributedString { NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: hint]) }

  /// The app's logo, for a tab without a page. The S is really cut out, so the tab shows through.
  static let logo: NSImage = {
    let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false, drawingHandler: drawLogo)
    image.cacheMode = .never // Drawn each time, in the colours of the theme
    return image
  }()
  private static func drawLogo(_ all: NSRect) -> Bool {
    guard let context = NSGraphicsContext.current?.cgContext else { return false }
    context.beginTransparencyLayer(auxiliaryInfo: nil) // So that only the logo is cut, not what is behind it
    NSGradient(starting: logoTop, ending: logoBottom)?.draw(in: NSBezierPath(ovalIn: all), angle: -90)
    context.setBlendMode(.destinationOut)
    context.setStrokeColor(.black)
    context.setLineWidth(2.1)
    context.addPath(LogoView.path(CGPoint(x: 8, y: 8), bend: 1.65, reach: 8))
    context.strokePath()
    context.endTransparencyLayer()
    return true
  }
}

/// A view with colours in its layers. A layer keeps the colour it was given, so these are set again when the theme changes.
protocol Painted: NSView { func paint() }

extension Painted {
  func repaint() {
    CATransaction.begin()
    CATransaction.setDisableActions(true) // At once, like everything else
    effectiveAppearance.performAsCurrentDrawingAppearance(paint)
    CATransaction.commit()
  }
}

class ColorView: NSView, Painted {
  var color: NSColor? { didSet { repaint() } }
  var border: NSColor? { didSet { repaint() } }

  init(_ color: NSColor? = nil) {
    self.color = color
    super.init(frame: .zero)
    wantsLayer = true
    repaint()
  }
  required init?(coder: NSCoder) { fatalError() }

  func paint() {
    layer?.backgroundColor = color?.cgColor
    layer?.borderColor = border?.cgColor
  }
  override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); repaint() }
}

/// A view that lays out from the top left, and moves the window when it is dragged.
class BarView: ColorView {
  override var isFlipped: Bool { true }
  override var mouseDownCanMoveWindow: Bool { true }
}

/// A small button with one of Apple's symbols, all at one size and weight.
class IconButton: NSButton, Painted {
  fileprivate var hovered = false { didSet { repaint() } }
  fileprivate var pressed = false { didSet { repaint() } }
  override var isEnabled: Bool { didSet { repaint() } }

  init(_ symbol: String, _ label: String, _ target: AnyObject, _ action: Selector, size: CGFloat = 14) {
    super.init(frame: NSRect(x: 0, y: 0, width: Style.control, height: Style.control))
    image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
      .withSymbolConfiguration(.init(pointSize: size, weight: .medium))
    imagePosition = .imageOnly
    isBordered = false
    contentTintColor = Style.text
    toolTip = label
    self.target = target
    self.action = action
    wantsLayer = true
    layer?.cornerRadius = Style.radius
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
  }
  required init?(coder: NSCoder) { fatalError() }

  override var mouseDownCanMoveWindow: Bool { false }
  override func mouseEntered(with event: NSEvent) { hovered = true }
  override func mouseExited(with event: NSEvent) { hovered = false }
  override func mouseDown(with event: NSEvent) {
    pressed = true
    super.mouseDown(with: event) // Returns when the mouse is let go
    pressed = false
  }

  func paint() { layer?.backgroundColor = isEnabled && (hovered || pressed) ? (pressed ? Style.buttonPressed : Style.buttonHover).cgColor : nil }
  override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); repaint() }
}

extension NSView {
  /// Moves here from where it was. The view itself is in its new place at once.
  func slide(from old: CGFloat, down: Bool = false) {
    let new = down ? frame.minY : frame.minX
    guard old != new, !ReloadButton.reduceMotion else { return }
    let slide = CABasicAnimation(keyPath: down ? "position.y" : "position.x")
    slide.fromValue = old - new
    slide.toValue = 0
    slide.isAdditive = true // So a slide that is still going runs on smoothly
    slide.duration = 0.15
    slide.timingFunction = CAMediaTimingFunction(name: .easeOut)
    layer?.add(slide, forKey: nil)
  }
}

/// An arrow that turns while the page loads, when a click stops the load instead.
/// It is drawn here, because Apple's symbol is not centred on its circle and would wobble.
final class ReloadButton: IconButton {
  static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
  private let arrow = CAShapeLayer()
  private var began: CFTimeInterval = 0
  private var ends: CFTimeInterval = 0 // macOS can keep a finished animation around, so its presence says little

  var isLoading = false {
    didSet {
      guard isLoading != oldValue else { return }
      toolTip = isLoading ? "Stop loading" : "Reload"
      setAccessibilityLabel(toolTip)
      turn()
    }
  }
  override var isEnabled: Bool { didSet { arrow.opacity = isEnabled ? 1 : 0.35 } }

  init(_ target: AnyObject, _ action: Selector) {
    super.init("arrow.clockwise", "Reload", target, action)
    image = nil
    setAccessibilityLabel("Reload")
    // In points from the middle: most of a circle, then the head of the arrow.
    let shape = CGMutablePath()
    shape.addArc(center: .zero, radius: 5.75, startAngle: 0.3, endAngle: -0.75, clockwise: false)
    shape.addLine(to: CGPoint(x: 6, y: -2.2))
    shape.move(to: CGPoint(x: 6, y: -6.2))
    shape.addLine(to: CGPoint(x: 6, y: -2.2))
    shape.addLine(to: CGPoint(x: 2, y: -2.2))
    arrow.path = shape
    arrow.fillColor = nil
    arrow.lineWidth = 1.5
    arrow.lineCap = .round
    arrow.lineJoin = .round
    setFrameSize(frame.size) // Places the arrow
    layer?.addSublayer(arrow)
    repaint()
  }
  required init?(coder: NSCoder) { fatalError() }

  override func paint() {
    super.paint()
    arrow.strokeColor = Style.text.cgColor
  }

  /// Turns until the load ends, then finishes the turn it is on, so it always shows and comes to rest upright.
  private func turn() {
    guard window != nil else { return }
    let now = arrow.convertTime(CACurrentMediaTime(), from: nil)
    if now >= ends || arrow.animation(forKey: "turn") == nil {
      guard isLoading else { return }
      began = now
    }
    let animation: CABasicAnimation
    if ReloadButton.reduceMotion {
      animation = CABasicAnimation(keyPath: "opacity") // A gentle fade, out and back
      animation.toValue = 0.4
      animation.duration = 0.6
      animation.autoreverses = true
    } else {
      animation = CABasicAnimation(keyPath: "transform.rotation.z")
      animation.byValue = 2 * Double.pi
      animation.duration = 0.9
    }
    let length = animation.duration * (animation.autoreverses ? 2 : 1)
    animation.beginTime = began // The same start as before, so a change never jumps
    let turns = isLoading ? .infinity : max(1, ceil((now - began) / length))
    animation.repeatCount = Float(turns)
    ends = began + turns * length
    arrow.add(animation, forKey: "turn")
  }

  override func setFrameSize(_ size: NSSize) {
    super.setFrameSize(size)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    arrow.position = CGPoint(x: size.width / 2, y: size.height / 2)
    CATransaction.commit()
  }
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); turn() } // Going in or out of full screen stops it
}

/// A button that opens a menu, as soon as the mouse is down.
class OpenerButton: IconButton {
  override func mouseDown(with event: NSEvent) {
    guard isEnabled else { return }
    pressed = true
    sendAction(action, to: target) // Returns when the menu closes
    pressed = false
    hovered = window.map { bounds.contains(convert($0.mouseLocationOutsideOfEventStream, from: nil)) } ?? false // The menu kept the mouse to itself
  }

  /// Three in a column, which Apple has no symbol for.
  static func dots(_ size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
      for place in [-1.0, 0, 1] { NSBezierPath(ovalIn: NSRect(x: 8 - size / 2, y: 8 + place * size * 5 / 3 - size / 2, width: size, height: size)).fill() }
      return true
    }
    image.isTemplate = true
    return image
  }
}

/// Two switches. While the panel is open they are full, with their knobs at the other side. Without the accent colour, as the owner didn't like it there.
final class SiteButton: OpenerButton {
  var isOpen = false { didSet { if isOpen != oldValue { setAccessibilityExpanded(isOpen); repaint() } } }
  private let tracks = CAShapeLayer(), knobs = [CALayer(), CALayer()]

  init(_ target: AnyObject, _ action: Selector) {
    super.init("switch.2", "Site Permissions", target, action)
    image = nil
    setAccessibilityLabel("Site Permissions")
    let shape = CGMutablePath(), middle = Style.control / 2
    for y in [-3.9, 3.9] { shape.addRoundedRect(in: CGRect(x: middle - 7, y: middle + y - 2.9, width: 14, height: 5.8), cornerWidth: 2.9, cornerHeight: 2.9) }
    tracks.path = shape
    tracks.lineWidth = 1.3
    layer?.addSublayer(tracks)
    for knob in knobs {
      knob.bounds = CGRect(x: 0, y: 0, width: 5.8, height: 5.8)
      knob.cornerRadius = 2.9
      layer?.addSublayer(knob)
    }
    setAccessibilityExpanded(false)
    repaint()
  }
  required init?(coder: NSCoder) { fatalError() }

  override func paint() {
    super.paint()
    if isOpen, !hovered { layer?.backgroundColor = Style.chosen.cgColor }
    let color = Style.text.cgColor, middle = Style.control / 2
    CATransaction.begin()
    CATransaction.setDisableActions(ReloadButton.reduceMotion || window == nil)
    CATransaction.setAnimationDuration(0.22)
    CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
    tracks.strokeColor = color
    tracks.fillColor = isOpen ? color : color.copy(alpha: 0)
    tracks.opacity = isEnabled ? 1 : 0.35
    for (knob, side) in zip(knobs, [-1.0, 1]) {
      knob.backgroundColor = isOpen ? Style.front.cgColor : color
      knob.transform = isOpen ? CATransform3DMakeScale(0.72, 0.72, 1) : CATransform3DIdentity
      knob.opacity = tracks.opacity
      knob.position = CGPoint(x: middle + side * (isOpen ? -4.1 : 4.1), y: middle + side * 3.9)
    }
    CATransaction.commit()
  }
}

/// For a plugin: its own icon, and the few letters or digits that it wants to show.
final class PluginButton: OpenerButton {
  let id: String
  private let badge = NSTextField(labelWithString: "")

  init(_ id: String, _ target: AnyObject, _ action: Selector) {
    self.id = id
    super.init("puzzlepiece.extension", "", target, action)
    badge.font = .systemFont(ofSize: 8, weight: .bold)
    badge.textColor = .white
    badge.alignment = .center
    badge.wantsLayer = true
    badge.layer?.cornerRadius = 3
    addSubview(badge)
    repaint()
  }
  required init?(coder: NSCoder) { fatalError() }

  static func small(_ icon: NSImage) -> NSImage {
    let image = icon.copy() as? NSImage ?? icon
    image.size = NSSize(width: 16, height: 16)
    return image
  }

  func show(_ face: PluginFace) {
    if let icon = face.icon { image = PluginButton.small(icon) }
    toolTip = face.label
    setAccessibilityLabel(face.badge.isEmpty ? face.label : "\(face.label), \(face.badge)")
    isEnabled = face.isEnabled
    badge.stringValue = face.badge
    badge.isHidden = face.badge.isEmpty
    let wide = min(bounds.width, ceil(badge.intrinsicContentSize.width) + 2)
    badge.frame = NSRect(x: bounds.width - wide, y: bounds.height - 11, width: wide, height: 11)
  }

  override func paint() {
    super.paint()
    badge.layer?.backgroundColor = Style.accent.cgColor
  }
}

/// For the newer build that is waiting. It shares a plate with the menu's button. Hidden when there is none.
final class UpdateButton: IconButton {
  init(_ target: AnyObject, _ action: Selector) {
    super.init("arrow.clockwise", "Update", target, action)
    image = nil
    imagePosition = .noImage
    toolTip = nil // Until there is a version to name
    isHidden = true
    repaint()
    frame.size.width = ceil(attributedTitle.size().width) + 20
  }
  required init?(coder: NSCoder) { fatalError() }

  override func paint() {
    super.paint()
    attributedTitle = NSAttributedString(string: "Update", attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: Style.accentText])
  }
}

/// A plus after the last tab. At a side it is a row as wide as the tabs, with its name, and its key under the mouse. So is what was closed.
final class RowButton: IconButton {
  private let icon = NSImageView(), name: NSTextField, key: NSTextField
  var isRow = false {
    didSet {
      imagePosition = isRow ? .noImage : .imageOnly
      if !isRow { frame.size = NSSize(width: Style.control, height: Style.control) }
      repaint()
    }
  }

  init(_ symbol: String, _ text: String, _ keys: String, _ target: AnyObject, _ action: Selector) {
    name = label(text, 12, wraps: false)
    key = label(keys, 12, color: Style.onGlass, wraps: false)
    super.init(symbol, text, target, action)
    title = "" // Else macOS writes "Button" when there is no image
    setAccessibilityLabel(text)
    icon.image = image
    [icon, name, key].forEach { $0.setAccessibilityElement(false); addSubview($0) } // The button says it
    repaint()
  }
  required init?(coder: NSCoder) { fatalError() }
  override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

  override func paint() {
    super.paint()
    [icon, name].forEach { $0.isHidden = !isRow }
    key.isHidden = !isRow || !hovered
    name.textColor = hovered ? Style.text : Style.onGlass // As in the tabs
    icon.contentTintColor = name.textColor
  }

  override func layout() {
    super.layout()
    let height = name.intrinsicContentSize.height, wide = ceil(key.intrinsicContentSize.width)
    icon.frame = NSRect(x: Style.gap, y: (bounds.height - 16) / 2, width: 16, height: 16)
    key.frame = NSRect(x: bounds.width - Style.gap - wide, y: (bounds.height - height) / 2, width: wide, height: height)
    name.frame = NSRect(x: icon.frame.maxX + Style.gap, y: key.frame.minY, width: max(0, key.frame.minX - icon.frame.maxX - Style.gap), height: height)
  }
}

/// The line of the menu that sets how large the page is. The menu stays open, so it can be clicked again.
final class ZoomRow: BarView {
  private let browser: Browser
  private let name = NSTextField(labelWithString: "Zoom")
  private let percent = NSTextField(labelWithString: "")
  private var less, more, full: IconButton!

  init(_ browser: Browser) {
    self.browser = browser
    super.init()
    let on = browser.window.styleMask.contains(.fullScreen)
    less = IconButton("minus", "Zoom Out", self, #selector(zoomOut), size: 12)
    more = IconButton("plus", "Zoom In", self, #selector(zoomIn), size: 12)
    full = IconButton(on ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", on ? "Exit Full Screen" : "Enter Full Screen", self, #selector(fullScreen), size: 12)
    name.font = .menuFont(ofSize: 0)
    percent.font = .monospacedDigitSystemFont(ofSize: NSFont.menuFont(ofSize: 0).pointSize, weight: .regular)
    percent.alignment = .center
    [name, less, percent, more, full].forEach(addSubview)
    frame.size = NSSize(width: 250, height: Style.control)
    autoresizingMask = .width
    show()
  }
  required init?(coder: NSCoder) { fatalError() }

  private func show() {
    less.isEnabled = browser.canZoom(-1)
    more.isEnabled = browser.canZoom(1)
    percent.stringValue = "\(Int((browser.zoom * 100).rounded()))%"
    percent.textColor = browser.hasZoom ? .labelColor : .disabledControlTextColor
    name.textColor = percent.textColor
  }

  @objc private func zoomIn() { browser.zoomIn(nil); show() }
  @objc private func zoomOut() { browser.zoomOut(nil); show() }
  @objc private func fullScreen() {
    enclosingMenuItem?.menu?.cancelTracking()
    browser.window.perform(#selector(NSWindow.toggleFullScreen(_:)), with: nil, afterDelay: 0) // Once the menu is gone
  }

  override func layout() {
    super.layout()
    var x = bounds.width - Style.gap - Style.control
    full.frame.origin = NSPoint(x: x, y: 0)
    x -= Style.gap + Style.control
    more.frame.origin = NSPoint(x: x, y: 0)
    let height = percent.intrinsicContentSize.height
    x -= 48
    percent.frame = NSRect(x: x, y: (bounds.height - height) / 2, width: 48, height: height)
    less.frame.origin = NSPoint(x: x - Style.control, y: 0)
    let ticked = enclosingMenuItem?.menu?.items.contains { $0.state == .on } == true // Then macOS moves the other names to the right
    let start: CGFloat = ticked ? 28 : 14
    name.frame = NSRect(x: start, y: percent.frame.minY, width: max(0, less.frame.minX - start), height: height)
  }
}

/// What lights up is smaller than what can be clicked, so it stays clear of the next tab.
private final class CloseButton: IconButton {
  static let side: CGFloat = 20, around: CGFloat = 5
  private let light = CALayer()
  var isPlain = false { didSet { if isPlain != oldValue { repaint() } } } // Only a sign, without a click of its own

  override func layout() {
    super.layout()
    light.frame = bounds.insetBy(dx: CloseButton.around, dy: CloseButton.around)
  }
  override func paint() {
    if light.superlayer == nil { light.cornerRadius = 6; layer?.insertSublayer(light, at: 0) }
    light.backgroundColor = !isPlain && (hovered || pressed) ? (pressed ? Style.buttonPressed : Style.buttonHover).cgColor : nil
  }

  func show(_ symbol: String, _ label: String) {
    guard toolTip != label else { return }
    image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?.withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
    toolTip = label
    setAccessibilityLabel(label)
  }
}

/// Back or Forward, with the measures and colours of Finder's.
private final class ArrowButton: IconButton {
  var onLight: () -> Void = {}
  private(set) var isLit = false
  private let light = CALayer(), isBack: Bool

  init(_ symbol: String, _ label: String, _ target: AnyObject, _ action: Selector, isBack: Bool) {
    self.isBack = isBack
    super.init(symbol, label, target, action, size: 16)
    light.cornerRadius = 14
    layer?.insertSublayer(light, at: 0)
    guard let arrow = image else { return }
    image = NSImage(size: NSSize(width: arrow.size.width + 2, height: arrow.size.height), flipped: false) { arrow.draw(in: NSRect(x: isBack ? 2 : 0, y: 0, width: $0.width - 2, height: $0.height)); return true } // A little closer to the line
    image?.isTemplate = true
  }
  required init?(coder: NSCoder) { fatalError() }

  override func layout() {
    super.layout()
    light.frame = NSRect(x: isBack ? 4 : 2, y: 4, width: 30, height: 28)
  }
  override func paint() {
    isLit = isEnabled && (hovered || pressed)
    light.backgroundColor = isLit ? (pressed ? Style.buttonPressed : Style.buttonHover).cgColor : nil
    contentTintColor = isEnabled ? Style.arrow : Style.arrowOff
    onLight()
  }
}

#if compiler(>=6.2) // Older versions of Xcode don't know it
@available(macOS 26, *) private final class PlateGlass: NSGlassEffectView {
  var movesWindow = false
  override var mouseDownCanMoveWindow: Bool { movesWindow }
}
#endif

/// A piece of Liquid Glass on a bar, behind the selected tab, the address and the buttons.
@MainActor private func glassPlate(_ radius: CGFloat = Style.radius, movesWindow: Bool = false) -> NSView {
  #if compiler(>=6.2)
  if #available(macOS 26, *) {
    let glass = PlateGlass()
    glass.cornerRadius = radius
    glass.movesWindow = movesWindow
    return glass
  }
  #endif
  let plate = ColorView(Style.front)
  plate.layer?.cornerRadius = radius
  return plate
}

final class TabView: BarView {
  let title = NSTextField(labelWithString: "New Tab")
  let icon = NSImageView()
  private(set) var sound: NSButton! // While the page makes sound, or is muted
  private(set) var replay: NSButton!, play: NSButton!, next: NSButton! // At a side, under the mouse
  var playing: Bool? { didSet { if playing != oldValue { showPlay() } } } // None without a video or music
  var hasNext = false { didSet { if hasNext != oldValue { needsLayout = true } } }
  let line = BarView(Style.border) // Between two tabs that are not selected
  var address = "" // For the search at a side
  var onSelect: () -> Void = {}
  var onClose: () -> Void = {}, onMute: () -> Void = {}, onOrder: (Media.Order) -> Void = { _ in }
  private var close: CloseButton!
  private(set) var selected = false { didSet { if selected != oldValue { showState(); strip?.needsLayout = true } } }
  private var hovered = false { didSet { if hovered != oldValue { showState() } } }
  fileprivate(set) var picked = false { didSet { if picked != oldValue { setAccessibilitySelected(picked); showState() } } } // With others, to close them together
  var isMarked = false { didSet { if isMarked != oldValue { showState() } } } // Where Return goes from the search
  private var isNarrow = false
  private var isSmall: Bool { !selected && bounds.width < TabView.leastSelected } // Only the icon, in the middle
  private var wasJustSelected = false // By the click before this one
  static let least: CGFloat = 36 // Room for the icon
  static let leastSelected: CGFloat = 64 // And for the close button
  private static let gap = Style.gap / 2 // All around what lights up under the mouse, the same as above the selected tab
  private let plate = glassPlate() // Behind it while it is selected
  private let inside = NSView() // For the mouse. The tab itself can't clip, because of its curves, and then macOS takes the whole window for its visible part

  init() {
    super.init()
    title.font = .systemFont(ofSize: 12)
    title.lineBreakMode = .byTruncatingTail
    close = CloseButton("xmark", "Close Tab", self, #selector(closeClicked), size: 9)
    sound = CloseButton("speaker.wave.2.fill", "Mute Tab", self, #selector(soundClicked), size: 11)
    replay = CloseButton("arrow.counterclockwise", "Play from the Start", self, #selector(replayClicked), size: 11)
    play = CloseButton("play.fill", "Play", self, #selector(playClicked), size: 11)
    next = CloseButton("forward.end.fill", "Next", self, #selector(nextClicked), size: 11)
    for button in [sound, replay, play, next] { button?.contentTintColor = Style.text }
    sound.isHidden = true
    inside.clipsToBounds = true
    inside.autoresizingMask = [.width, .height]
    [plate, inside, icon, sound, title, replay, play, next, close, line].forEach(addSubview)
    setAccessibilityElement(true)
    setAccessibilityRole(.radioButton)
    inside.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    showState()
  }
  required init?(coder: NSCoder) { fatalError() }

  static let noIcon = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)

  func show(_ text: String, icon image: NSImage?, selected: Bool, hasSound: Bool, isMuted: Bool) {
    icon.image = image ?? TabView.noIcon
    icon.contentTintColor = Style.dim
    if title.stringValue != text { title.stringValue = text; strip?.needsLayout = true } // It may now be found, or no longer
    self.selected = selected
    if hovered { needsDisplay = true } // The line beside it may come or go
    if sound.isHidden == (hasSound || isMuted) { sound.isHidden.toggle(); needsLayout = true }
    (sound as? CloseButton)?.show(isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", isMuted ? "Unmute Tab" : "Mute Tab")
    toolTip = text
    setAccessibilityLabel(isMuted ? "\(text), muted" : hasSound ? "\(text), playing sound" : text)
    setAccessibilityValue(selected)
  }

  /// Only the selected tab and the one under the mouse can be closed, so the others have more room for their names.
  private func showState() {
    title.textColor = selected || hovered || picked || isMarked ? Style.text : Style.onGlass
    close.contentTintColor = title.textColor
    needsLayout = true
    needsDisplay = true
  }

  private func showPlay() {
    (play as? CloseButton)?.show(playing == true ? "pause.fill" : "play.fill", playing == true ? "Pause" : "Play")
    needsLayout = true
  }

  /// Also after the tabs have moved under a mouse that stands still.
  func findMouse() { hovered = NSApp.isActive && window.map { inside.visibleRect.contains(inside.convert($0.mouseLocationOutsideOfEventStream, from: nil)) } ?? false }
  override func mouseEntered(with event: NSEvent) { hovered = true }
  override func mouseExited(with event: NSEvent) { hovered = false }

  override func layout() {
    super.layout()
    let middle = position.isSide ? bounds.height / 2 : Style.stripHeight / 2 - frame.minY // At the top, in line with the window buttons
    let gap = box.minX
    close.isHidden = !selected && !hovered || isSmall
    let reach = CloseButton.side + 2 * CloseButton.around
    close.frame = NSRect(x: bounds.width - gap - 6 - CloseButton.side - CloseButton.around, y: middle - reach / 2, width: reach, height: reach)
    let height = title.intrinsicContentSize.height
    icon.frame = NSRect(x: isSmall ? ((bounds.width - 16) / 2).rounded(.down) : gap + Style.gap, y: middle - 8, width: 16, height: 16)
    var left = icon.frame.maxX + Style.gap
    var right = close.frame.minX
    isNarrow = right - left < 40 // Then the sound icon takes the place of the site's icon
    icon.isHidden = isNarrow && !sound.isHidden
    if close.isHidden { right = max(left, bounds.width - gap - Style.gap) }
    (sound as? CloseButton)?.isPlain = isNarrow
    let step = 18 + Style.gap / 2, place = { (x: CGFloat) in NSRect(x: x - reach / 2, y: middle - reach / 2, width: reach, height: reach) } // Each a little wider than its sign, for the click
    sound.frame = isNarrow ? icon.frame : place(left + 7)
    if !isNarrow, !sound.isHidden { left += step }
    // Some of the name stays. Without room for all, the first to go is replay, and then next
    let room = !position.isSide || !hovered || playing == nil || isNarrow ? 0 : Int((right - left - 20) / step)
    play.isHidden = room < 1
    next.isHidden = room < 2 || !hasNext
    replay.isHidden = room < (hasNext ? 3 : 2)
    for button in [next!, play!, replay!] where !button.isHidden {
      button.frame = place(right - 9)
      right -= step
    }
    title.frame = NSRect(x: left, y: middle - height / 2, width: max(0, right - left), height: height)
    title.isHidden = isSmall || title.frame.width < 12 // Not half a letter
    line.frame = position.isSide ? .zero : NSRect(x: bounds.width - 1, y: middle - 8, width: 1, height: 16)
    plate.frame = box
    plate.isHidden = !selected || position.isSide // There all tabs are on one piece of glass
  }

  override func draw(_ dirtyRect: NSRect) {
    guard selected ? position.isSide : hovered || picked || isMarked else { return }
    (picked || selected ? Style.chosen : Style.hover).setFill()
    NSBezierPath(roundedRect: box, xRadius: Style.radius, yRadius: Style.radius).fill()
    guard isMarked else { return }
    Style.onGlass.setStroke()
    NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: Style.radius - 0.5, yRadius: Style.radius - 0.5).stroke()
  }

  private var position: TabPosition { strip?.position ?? .top }

  /// What lights up under the mouse, and the glass of the selected tab.
  private var box: NSRect {
    if position.isSide { return bounds.insetBy(dx: Style.gap, dy: 1) }
    let end = line.isHidden ? bounds.width : bounds.width - 1
    return NSRect(x: TabView.gap, y: TabView.gap - frame.minY, width: max(0, end - 2 * TabView.gap), height: Style.stripHeight - 2 * TabView.gap)
  }

  override var mouseDownCanMoveWindow: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  /// The close button takes up most of a narrow tab, so there it only closes the tab if the mouse doesn't drag it.
  override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : button(at: convert(point, from: superview)) ?? self }
  /// The closest one, as they overlap a little.
  private func button(at point: NSPoint) -> NSView? {
    isNarrow ? nil : [close, sound, replay, play, next].compactMap { $0 }.filter { $0.hitTest(point) != nil }.min { abs($0.frame.midX - point.x) < abs($1.frame.midX - point.x) }
  }
  private func isOnClose(_ event: NSEvent) -> Bool { close.frame.contains(convert(event.locationInWindow, from: nil)) }
  override func mouseDown(with event: NSEvent) {
    let keys = event.modifierFlags.intersection([.shift, .command])
    if !keys.isEmpty { strip?.pick(self, range: keys.contains(.shift)); return }
    strip?.press(self, event)
    if event.clickCount < 2 { wasJustSelected = !selected } // It gets wider then, so a double click could end on the close button
    close.pressed = isNarrow && !close.isHidden && !wasJustSelected && isOnClose(event)
    if !close.pressed { onSelect() }
  }
  override func mouseDragged(with event: NSEvent) {
    guard strip?.drag(event) == true, close.pressed else { return }
    close.pressed = false
    onSelect()
  }
  override func mouseUp(with event: NSEvent) {
    strip?.drop()
    guard close.pressed else { return }
    close.pressed = false
    if isOnClose(event) { onClose() }
  }
  override func menu(for event: NSEvent) -> NSMenu? {
    let menu = NSMenu(), count = strip?.together(with: self).count ?? 1
    menu.addItem(ActionItem(count > 1 ? "Close \(count) Tabs" : "Close Tab") { [weak self] in self?.onClose() })
    if count == 1, !sound.isHidden, let text = sound.toolTip { menu.addItem(ActionItem(text) { [weak self] in self?.onMute() }) }
    return menu
  }
  private var strip: TabStrip? { superview?.superview as? TabStrip }
  override func accessibilityPerformPress() -> Bool { onSelect(); return true }
  @objc private func closeClicked() { onClose() }
  @objc private func soundClicked() { onMute() }
  @objc private func replayClicked() { onOrder(.replay) }
  @objc private func playClicked() { onOrder(.togglePlay) }
  @objc private func nextClicked() { onOrder(.playNext) }
}

/// Where the tabs are in the window. Away from the top, the address row takes their place beside the window buttons.
enum TabPosition: String, CaseIterable {
  case top, bottom, left, right
  static let changed = Notification.Name("TabPositionChanged")

  static var chosen: TabPosition {
    get { UserDefaults.standard.string(forKey: "tabPosition").flatMap(TabPosition.init) ?? .top }
    set {
      guard newValue != chosen else { return }
      UserDefaults.standard.set(newValue.rawValue, forKey: "tabPosition")
      NotificationCenter.default.post(name: changed, object: nil)
    }
  }

  var title: String { rawValue.capitalized }
  var isSide: Bool { self == .left || self == .right } // Then the tabs are below each other
}

/// The top of the window, behind the red, yellow and green buttons. It has the tabs, or the address row when those are elsewhere.
final class TitleBar: BarView {
  /// macOS hides a window's own buttons in full screen. These are real ones too, and take their place there.
  let fullScreenButtons: [NSButton]
  private let kinds: [NSWindow.ButtonType]
  var start: CGFloat { fullScreenButtons[2].frame.maxX + Style.gap } // Where there is room beside them

  init(_ window: NSWindow) {
    let kinds: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
    self.kinds = kinds
    fullScreenButtons = kinds.compactMap { NSWindow.standardWindowButton($0, for: window.styleMask) }
    super.init()
    for (kind, button) in zip(kinds, fullScreenButtons) {
      button.target = window
      button.isHidden = true
      addSubview(button)
    }
    fullScreenButtons[0].action = #selector(NSWindow.performClose(_:))
    fullScreenButtons[1].isEnabled = false // macOS can't minimize a window in full screen
    fullScreenButtons[2].action = #selector(NSWindow.toggleFullScreen(_:))
  }

  /// The address row is higher than the tabs, and macOS moves the window buttons with it.
  static var height: CGFloat { TabPosition.chosen == .top ? Style.stripHeight : Style.rowHeight }
  static var style: NSWindow.ToolbarStyle { TabPosition.chosen == .top ? .unifiedCompact : .unified }
  func fit(_ window: NSWindow) {
    let height = TitleBar.height
    window.toolbarStyle = TitleBar.style
    frame.size.height = height
    window.layoutIfNeeded()
    for (kind, button) in zip(kinds, fullScreenButtons) {
      guard let own = window.standardWindowButton(kind) else { continue }
      button.frame = NSRect(x: own.frame.minX, y: (height - own.frame.height) / 2, width: own.frame.width, height: own.frame.height)
    }
  }
  required init?(coder: NSCoder) { fatalError() }
}

/// All below the title bar: the page, and the tabs when they are not at the top.
final class WindowContent: BarView {
  let page: NSView
  private let strip: TabStrip
  private let handle = WidthHandle()

  init(_ page: NSView, _ strip: TabStrip) {
    self.page = page
    self.strip = strip
    super.init(Style.ground)
    [page, handle].forEach(addSubview)
    page.wantsLayer = true
    page.layer?.masksToBounds = true
    page.layer?.cornerCurve = .continuous
  }
  required init?(coder: NSCoder) { fatalError() }

  override func layout() {
    super.layout()
    let position = strip.superview === self ? strip.position : .top
    let size = position.isSide ? WidthHandle.width(in: bounds.width) + 2 * Style.gap : Style.stripHeight
    var tabs = NSRect.zero, rest = bounds
    handle.isHidden = !position.isSide
    if position != .top {
      let side: CGRectEdge = position == .left ? .minXEdge : position == .right ? .maxXEdge : .maxYEdge
      (tabs, rest) = bounds.divided(atDistance: size, from: side)
      strip.frame = position.isSide ? NSRect(x: tabs.minX + Style.gap, y: Style.gap, width: tabs.width - 2 * Style.gap, height: max(0, tabs.height - 2 * Style.gap)) : tabs
      handle.frame = NSRect(x: position == .left ? strip.frame.maxX : tabs.minX, y: 0, width: Style.gap, height: tabs.height) // Beside the page, which has cursors of its own
    }
    if position.isSide { // The page is an island too, as high as the tabs
      rest = NSRect(x: position == .left ? rest.minX : rest.minX + Style.gap, y: strip.frame.minY, width: max(0, rest.width - Style.gap), height: strip.frame.height)
    }
    page.layer?.cornerRadius = position.isSide ? Style.island : 0
    if page.frame != rest { page.frame = rest }
  }
}

/// Between the page and the tabs at a side. Dragging it makes the tabs wider or narrower in all windows, and a double click gives them their first width back.
final class WidthHandle: BarView {
  private static let key = "sideTabsWidth", least: CGFloat = 130, most: CGFloat = 480
  private var grip: CGFloat = 0 // How far from the edge of the tabs the mouse took it

  /// The chosen one, as far as it leaves room for the page.
  static func width(in room: CGFloat) -> CGFloat {
    let chosen = CGFloat(UserDefaults.standard.double(forKey: key))
    return chosen == 0 ? (room < 700 ? least : 210) : max(least, min(chosen, most, room - 320)).rounded()
  }
  private static func choose(_ width: CGFloat?) {
    if let width { UserDefaults.standard.set(Double(max(least, min(width, most)).rounded()), forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
    for window in NSApp.windows { (window.contentView as? WindowContent)?.needsLayout = true }
  }

  init() {
    super.init()
    toolTip = "Drag to resize the tabs"
    setAccessibilityElement(true)
    setAccessibilityRole(.splitter)
    setAccessibilityLabel("Width of the tabs")
  }
  required init?(coder: NSCoder) { fatalError() }

  override var mouseDownCanMoveWindow: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }

  private var now: CGFloat { WidthHandle.width(in: superview?.bounds.width ?? 0) }
  private func width(at event: NSEvent) -> CGFloat {
    guard let all = superview else { return 0 }
    let x = all.convert(event.locationInWindow, from: nil).x
    return TabPosition.chosen == .left ? x : all.bounds.width - x
  }
  override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2 { WidthHandle.choose(nil) }
    grip = width(at: event) - now
  }
  override func mouseDragged(with event: NSEvent) { WidthHandle.choose(width(at: event) - grip) }
  override func accessibilityValue() -> Any? { now }
  override func accessibilityPerformIncrement() -> Bool { WidthHandle.choose(now + 20); return true }
  override func accessibilityPerformDecrement() -> Bool { WidthHandle.choose(now - 20); return true }
}

/// The row of tabs. At the top it fills the title bar, and at a side the tabs are below each other.
/// With many tabs they shrink to their icons, and the selected one stays wider. Once those don't fit either, the row scrolls.
final class TabStrip: BarView, NSTextFieldDelegate {
  var tabs: [TabView] = [] {
    didSet {
      oldValue.filter { !tabs.contains($0) }.forEach { $0.removeFromSuperview() }
      tabs.filter { $0.superview !== row }.forEach(row.addSubview)
      if let held, !tabs.contains(held.tab) { self.held = nil } // It closed while it was dragged
      if picked.allSatisfy(\.selected) { unpick() }
      needsLayout = true
    }
  }
  var onMove: (_ from: Int, _ to: Int) -> Void = { _, _ in }
  var position = TabPosition.top {
    didSet {
      drop()
      plus.isRow = isSide
      island.isHidden = !isSide
      showMain()
      tabs.forEach { $0.needsDisplay = true }
      clearSearch()
    }
  }
  var start = Style.gap // Of the first tab. At the top, that is past the window buttons
  private var held: (tab: TabView, grip: CGFloat, start: NSPoint, mouse: NSPoint?)? // The tab under the mouse, how far along it that is, and where the mouse went down and is now, in the window, once it drags
  private var scroller: Timer? // While a tab is dragged to an end of the row
  private let row = BarView() // Only the part of the tabs that fits. Its bounds move when they scroll
  private let fade = CAGradientLayer() // At an end with more tabs
  private var seen: (tab: TabView?, count: Int, room: CGFloat) = (nil, 0, 0) // When the selected tab was last brought into view
  let plus: RowButton
  private(set) var closed: RowButton! // At the bottom of a side, once a tab was closed
  private weak var browser: Browser?
  var main: NSColor? { didSet { showMain() } } // Of the site
  func showMain() {
    let deep = isSide && !Style.isDark(effectiveAppearance) ? BarColor.deep(main, Ambient.chosen) : nil
    stain.isHidden = !isSide || main == nil
    stain.color = deep ?? BarColor.fit(main, Ambient.chosen)
    for part in [base, row, plus, closed, field, none] { part?.appearance = deep.flatMap { _ in NSAppearance(named: .darkAqua) } } // Light names in the light theme too. Not what is around the island
  }
  override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); showMain() }
  private let base = BarView() // The glass and its colour. It cuts off the shadow of the glass, which would end in a hard line at the page
  private let island = glassPlate(Style.island, movesWindow: true) // Behind them all at a side
  private let stain = BarView() // Behind that, in the site's colour. A tint of the glass itself turns grey in a window that is not in front
  // At a side, above the tabs
  let search = NSTextField()
  private let field = BarView(Style.hover), glass = FieldIcon(), none = label("No tabs found", 12, color: Style.onGlass, wraps: false)
  private var clear: CloseButton!
  var onLeave: () -> Void = {} // Escape in an empty search

  init(_ browser: Browser) {
    plus = RowButton("plus", "New Tab", "⌘T", browser, #selector(Browser.newTab(_:)))
    self.browser = browser
    super.init(Style.ground)
    row.clipsToBounds = true
    island.isHidden = true
    stain.isHidden = true
    base.layer?.cornerRadius = Style.island
    base.clipsToBounds = true
    for plate in [stain, island] {
      plate.autoresizingMask = [.width, .height]
      base.addSubview(plate)
    }
    base.autoresizingMask = [.width, .height]
    addSubview(base)
    addSubview(row)
    addSubview(plus)
    closed = RowButton("clock.arrow.circlepath", ClosedTabs.name, "⇧⌘T", self, #selector(openClosed))
    closed.isRow = true
    addSubview(closed)
    NotificationCenter.default.addObserver(self, selector: #selector(closedChanged), name: ClosedTabs.changed, object: nil)
    field.layer?.cornerRadius = Style.radius
    field.border = Style.chosen
    field.layer?.borderWidth = 1
    glass.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
    glass.contentTintColor = Style.onGlass
    glass.setAccessibilityElement(false)
    glass.target = self
    glass.action = #selector(focusSearch)
    search.placeholderAttributedString = NSAttributedString(string: "Search tabs", attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: Style.onGlass])
    search.setAccessibilityLabel("Search tabs")
    search.font = .systemFont(ofSize: 12)
    search.textColor = Style.text
    search.isBordered = false
    search.drawsBackground = false
    search.focusRingType = .none
    search.cell?.isScrollable = true
    search.delegate = self
    clear = CloseButton("xmark", "Clear Search", self, #selector(clearSearch), size: 9)
    clear.contentTintColor = Style.onGlass
    [glass, search, clear].forEach(field.addSubview)
    [field, none].forEach(addSubview)
  }
  required init?(coder: NSCoder) { fatalError() }

  // MARK: Closed tabs

  private var hasClosed: Bool { isSide && !ClosedTabs.all.isEmpty }
  @objc private func closedChanged() { needsLayout = true }

  /// Above the button, as that is at the bottom.
  @objc private func openClosed() {
    let menu = NSMenu()
    ClosedTabs.fill(menu, for: browser)
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -menu.size.height - Style.gap / 2), in: closed)
  }

  // MARK: Search

  private var words: [Substring] { isSide ? search.stringValue.split(separator: " ") : [] }
  /// The tabs that have every word in their name or address. All of them while nothing is typed.
  private var found: [TabView] { words.isEmpty ? tabs : tabs.filter(isFound) }
  private func isFound(_ tab: TabView) -> Bool { words.allSatisfy { tab.title.stringValue.localizedStandardContains($0) || tab.address.localizedStandardContains($0) } }
  private var listed: [TabView] { words.isEmpty ? tabs : found + others }
  private(set) var others: [TabView] = [] { didSet { oldValue.forEach { $0.removeFromSuperview() }; others.forEach(row.addSubview) } } // Found in other windows, below a line that says so
  private let away = label("Other windows", 11, color: Style.onGlass, wraps: false)
  private static let awayHeight: CGFloat = 26
  private(set) weak var marked: TabView? { didSet { oldValue?.isMarked = false; marked?.isMarked = true } }

  private func findOthers() {
    let all = words.isEmpty ? [] : (NSApp.delegate as? AppDelegate)?.browsers.filter { $0 !== browser }.flatMap(\.tabs) ?? []
    others = all.filter { isFound($0.view) }.map { tab in
      let view = TabView()
      view.show(tab.view.title.stringValue, icon: tab.view.icon.image, selected: false, hasSound: tab.hasSound, isMuted: tab.isMuted)
      view.onSelect = { [weak self, weak tab] in
        self?.clearSearch()
        if let tab { TabSearch.show(tab) }
      }
      view.onClose = { [weak self, weak tab] in
        tab?.view.onClose()
        self?.search(again: true)
      }
      view.onMute = { [weak self, weak tab] in
        tab?.view.onMute()
        self?.search(again: true)
      }
      return view
    }
  }

  /// Option+T. Return alone goes to the last tab, and the same key leaves.
  func toggleSearch(last: TabView?) {
    let isOpen = search.currentEditor() != nil
    clearSearch()
    if isOpen { return onLeave() }
    focusSearch()
    marked = last
    layoutSubtreeIfNeeded()
    if let last { reveal(last) }
  }

  private func mark(_ step: Int) {
    let listed = listed
    guard !listed.isEmpty else { return }
    let now = listed.firstIndex { $0 === marked } ?? (step > 0 ? -1 : 0)
    marked = listed[(now + step + listed.count) % listed.count]
    marked.map(reveal)
  }

  func controlTextDidEndEditing(_ notification: Notification) { marked = nil }

  @objc private func focusSearch() { window?.makeFirstResponder(search) }
  @objc private func clearSearch() {
    search.stringValue = ""
    (marked, others) = (nil, [])
    seen.tab = nil // So the selected one comes into view
    needsLayout = true
  }

  func controlTextDidChange(_ notification: Notification) { search(again: false) }
  private func search(again: Bool) {
    unpick() // Or one that is no longer listed could be closed with the others
    findOthers()
    marked = words.isEmpty ? nil : listed.first
    needsLayout = true
    layoutSubtreeIfNeeded()
    if !again { scroll(to: 0) }
  }

  func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
    switch command {
    case #selector(NSResponder.insertNewline(_:)):
      guard let to = marked else { return true }
      clearSearch()
      onLeave()
      to.onSelect()
    case #selector(NSResponder.moveDown(_:)): mark(1)
    case #selector(NSResponder.moveUp(_:)): mark(-1)
    case #selector(NSResponder.cancelOperation(_:)):
      if search.stringValue.isEmpty { onLeave() } else { clearSearch() }
    default: return false
    }
    return true
  }

  // MARK: Several tabs at once

  private var picked: [TabView] { tabs.filter(\.picked) }

  /// Shift+click picks all from the selected tab to this one, and Cmd+click adds or leaves out this one. The selected tab stays in front, so a page that is about to be closed doesn't load first.
  fileprivate func pick(_ tab: TabView, range: Bool) {
    drop()
    let listed = found, selected = listed.firstIndex(where: \.selected)
    guard let to = listed.firstIndex(of: tab) else { return }
    if range {
      let from = selected ?? to
      unpick()
      listed[min(from, to)...max(from, to)].forEach { $0.picked = true }
    } else if !tab.selected {
      tab.picked.toggle()
      if let selected { listed[selected].picked = true }
    }
    if picked.allSatisfy(\.selected) { unpick() }
  }
  func unpick() { tabs.forEach { $0.picked = false } }

  /// What closes when this one is closed.
  func together(with tab: TabView) -> [TabView] { tab.picked ? picked : [tab] }

  // Lengths and places are along the row, so from the top down when the tabs are at a side.
  private var isSide: Bool { position.isSide }
  private func along(_ point: NSPoint) -> CGFloat { isSide ? point.y : point.x }
  private func along(_ size: NSSize) -> CGFloat { isSide ? size.height : size.width }
  private var room: CGFloat { max(0, along(bounds.size) - start - Style.control - 2 * Style.gap - (hasClosed ? TabStrip.sideTab : 0)) }
  /// The selected one keeps room for its close button.
  private var lengths: (selected: CGFloat, other: CGFloat) {
    if isSide { return (TabStrip.sideTab, TabStrip.sideTab) }
    let even = min(220, floor(room / CGFloat(max(1, tabs.count))))
    if even >= TabView.leastSelected { return (even, even) }
    return (TabView.leastSelected, max(TabView.least, floor((room - TabView.leastSelected) / CGFloat(max(1, tabs.count - 1)))))
  }
  private static let sideTab: CGFloat = 34
  private func length(of tab: TabView) -> CGFloat { tab.selected ? lengths.selected : lengths.other }
  private var hasAway: Bool { !words.isEmpty && !others.isEmpty }
  private var total: CGFloat { listed.map(length).reduce(0, +) + (hasAway ? TabStrip.awayHeight : 0) }

  func press(_ tab: TabView, _ event: NSEvent) {
    drop() // In case macOS kept the end of the last one to itself
    held = (tab, 0, event.locationInWindow, nil)
  }

  /// The tab follows the mouse, and the others make room for it. False while it is still a click.
  func drag(_ event: NSEvent) -> Bool {
    guard let held, words.isEmpty else { return false } // What is found has no order of its own
    if held.mouse == nil {
      guard abs(along(event.locationInWindow) - along(held.start)) > 4 else { return false }
      layoutSubtreeIfNeeded() // The click may have selected it, which makes it wider
      self.held?.grip = min(max((along(row.convert(held.start, from: nil)) - along(held.tab.frame.origin)) / max(1, along(held.tab.frame.size)), 0), 1)
      row.addSubview(held.tab) // Above the others
    }
    self.held?.mouse = event.locationInWindow
    follow()
    return true
  }

  /// At an end, the row scrolls on, also while the mouse stands still.
  private func follow() {
    guard let held, let mouse = held.mouse, let from = tabs.firstIndex(of: held.tab) else { return }
    let to = Int(((place(of: held.tab, at: from) - start) / max(1, lengths.other)).rounded())
    if to != from { onMove(from, to) }
    arrange(slides: to != from)
    let x = along(convert(mouse, from: nil)) - start, edge = TabView.least
    let step: CGFloat = x < edge && scrolled > 0 ? -10 : x > room - edge && scrolled < total - room ? 10 : 0
    scroller?.invalidate()
    guard step != 0 else { return }
    let next = Timer(timeInterval: 1 / 60, repeats: false) { [weak self] _ in
      guard let self, self.held?.mouse != nil else { return }
      scroll(to: scrolled + step)
      follow()
    }
    scroller = next
    RunLoop.main.add(next, forMode: .common)
  }

  func drop() {
    scroller?.invalidate()
    guard let held else { return }
    self.held = nil
    guard held.mouse != nil else { return }
    CATransaction.begin()
    CATransaction.setCompletionBlock { [weak self] in // Once it has settled, back in order for VoiceOver
      if let self, self.held == nil { tabs.forEach(row.addSubview) }
    }
    arrange(slides: true)
    reveal(held.tab) // Its own place can be a bit further than what shows
    CATransaction.commit()
  }

  private func place(of tab: TabView, at index: Int) -> CGFloat {
    guard let held, held.tab === tab, let mouse = held.mouse else { return start + listed[..<index].map(length).reduce(0, +) + (hasAway && others.contains(tab) ? TabStrip.awayHeight : 0) }
    let size = length(of: tab), first = start + scrolled // Never further than what shows
    return min(max((along(row.convert(mouse, from: nil)) - held.grip * size).rounded(), first), first + min(total, room) - size)
  }

  private func arrange(slides: Bool = false) {
    let listed = listed
    for tab in tabs + others { tab.isHidden = !listed.contains(tab) }
    if away.superview == nil { row.addSubview(away) }
    away.isHidden = !hasAway
    if hasAway { away.frame = NSRect(x: 2 * Style.gap - 2, y: start + found.map(length).reduce(0, +) + 8, width: max(0, bounds.width - 3 * Style.gap), height: 16) }
    for (index, tab) in listed.enumerated() {
      let old = along(tab.frame.origin), place = place(of: tab, at: index), length = length(of: tab), top = position == .top ? Style.gap / 2 : 0
      tab.frame = isSide ? NSRect(x: 0, y: place, width: bounds.width, height: length) : NSRect(x: place, y: top, width: length, height: Style.stripHeight - top)
      tab.needsLayout = true
      if held == nil { tab.findMouse() }
      if slides, held?.tab !== tab { tab.slide(from: old, down: isSide) }
    }
  }

  // MARK: More tabs than fit

  private var scrolled: CGFloat { along(row.bounds.origin) - along(row.frame.origin) }
  private func scroll(to x: CGFloat) {
    let most = max(0, total - room), x = min(max(0, x), most)
    row.setBoundsOrigin(isSide ? NSPoint(x: 0, y: row.frame.minY + x) : NSPoint(x: row.frame.minX + x, y: 0))
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    fade.frame = row.layer?.bounds ?? .zero
    fade.startPoint = isSide ? CGPoint(x: 0.5, y: 0) : CGPoint(x: 0, y: 0.5)
    fade.endPoint = isSide ? CGPoint(x: 0.5, y: 1) : CGPoint(x: 1, y: 0.5)
    let edge = NSNumber(value: 2 * Style.radius / max(1, along(row.frame.size))), end = NSNumber(value: 1 - edge.doubleValue)
    fade.locations = [0, edge, end, 1]
    fade.colors = [x > 0 ? CGColor.clear : .black, CGColor.black, CGColor.black, x < most ? CGColor.clear : .black]
    row.layer?.mask = most > 0 ? fade : nil
    CATransaction.commit()
  }

  /// With a part of the next one, if there is one.
  private func reveal(_ tab: TabView) {
    let place = along(tab.frame.origin) - start, more = TabView.least
    scroll(to: min(max(scrolled, place + along(tab.frame.size) + more - room), place - more))
  }

  override func scrollWheel(with event: NSEvent) {
    guard total > room else { return super.scrollWheel(with: event) }
    let way = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
    scroll(to: scrolled - way * (event.hasPreciseScrollingDeltas ? 1 : TabView.least))
    listed.forEach { $0.findMouse() }
  }

  override func layout() {
    super.layout()
    let selected = tabs.first(where: \.selected)
    if let selected, selected !== seen.tab, tabs.count >= seen.count, !listed.contains(selected) { search.stringValue = "" } // A new tab, or one chosen with the keys
    let old = scrolled, shown = min(total, room)
    field.isHidden = !isSide
    none.isHidden = !listed.isEmpty
    if isSide {
      field.frame = NSRect(x: Style.gap, y: Style.gap, width: max(0, bounds.width - 2 * Style.gap), height: Style.control)
      glass.frame = NSRect(x: Style.gap, y: (Style.control - 16) / 2, width: 16, height: 16) // In line with the icons of the tabs
      let reach = CloseButton.side + 2 * CloseButton.around, height = search.intrinsicContentSize.height
      clear.isHidden = search.stringValue.isEmpty
      clear.frame = NSRect(x: field.frame.width - 6 - CloseButton.side - CloseButton.around, y: (Style.control - reach) / 2, width: reach, height: reach)
      let left = glass.frame.maxX + Style.gap - 2 // A text field starts 2 points in
      search.frame = NSRect(x: left, y: (Style.control - height) / 2, width: max(0, (clear.isHidden ? field.frame.width - Style.gap : clear.frame.minX) - left), height: height)
      none.frame = NSRect(x: 2 * Style.gap - 2, y: start + 8, width: max(0, bounds.width - 3 * Style.gap), height: 16)
    }
    let first = start - Style.radius, long = shown + 2 * Style.radius // With room for the curves of the selected tab
    row.frame = isSide ? NSRect(x: 0, y: first, width: bounds.width, height: long) : NSRect(x: first, y: 0, width: long, height: Style.stripHeight)
    if isSide { plus.frame = NSRect(x: 0, y: start + (listed.isEmpty ? TabStrip.sideTab : shown), width: bounds.width, height: TabStrip.sideTab).insetBy(dx: Style.gap, dy: 1) } // As if it were the next tab
    else { plus.frame.origin = NSPoint(x: start + shown + Style.gap, y: (Style.stripHeight - Style.control) / 2) }
    closed.isHidden = !hasClosed
    closed.frame = NSRect(x: 0, y: bounds.height - TabStrip.sideTab - Style.gap, width: bounds.width, height: TabStrip.sideTab).insetBy(dx: Style.gap, dy: 1)
    scroll(to: old)
    arrange()
    if let selected, held == nil, seen != (selected, tabs.count, room) { reveal(selected) }
    seen = (selected, tabs.count, room)
  }
}

/// A click on it goes to the address field, instead of moving the window.
private final class FieldIcon: NSImageView {
  override var mouseDownCanMoveWindow: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDown(with event: NSEvent) { sendAction(action, to: target) }
}

/// While nobody types in it, the address is short, as youtube.com, and the site's name stands out from the rest. The text itself stays whole, also for copying.
private final class AddressCell: NSTextFieldCell {
  override func drawInterior(withFrame frame: NSRect, in view: NSView) {
    guard (view as? NSTextField)?.currentEditor() == nil, let text = AddressCell.shown(stringValue) else { return super.drawInterior(withFrame: frame, in: view) }
    text.draw(with: titleRect(forBounds: frame).insetBy(dx: 2, dy: 0), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]) // macOS leaves 2 points beside the text too
  }

  /// Nothing if it is not the address of a website.
  static func shown(_ address: String) -> NSAttributedString? {
    guard let parts = URLComponents(string: address), ["http", "https"].contains(parts.scheme), parts.string == address, var host = parts.rangeOfHost, !host.isEmpty else { return nil }
    let whole = host
    if address[host].hasPrefix("www."), address[host].dropFirst(4).contains(".") { host = address.index(host.lowerBound, offsetBy: 4)..<host.upperBound } // www.com is a site too
    let line = NSMutableParagraphStyle()
    line.lineBreakMode = .byTruncatingTail
    let text = NSMutableAttributedString(string: address, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: Style.onGlass, .paragraphStyle: line])
    text.addAttribute(.foregroundColor, value: Style.text, range: NSRange(host, in: address))
    if parts.path == "/", address.hasSuffix("/"), parts.query == nil, parts.fragment == nil { text.deleteCharacters(in: NSRange(location: text.length - 1, length: 1)) }
    text.deleteCharacters(in: NSRange(whole.lowerBound..<host.lowerBound, in: address))
    if parts.scheme == "https" { text.deleteCharacters(in: NSRange(location: 0, length: 8)) } // One without encryption keeps its http://
    return text
  }
}

private final class AddressField: NSTextField {
  override class var cellClass: AnyClass? { get { AddressCell.self } set {} }
}

/// Back, forward, reload, home, the address, what can be done with the page, and the menu.
final class AddressRow: BarView {
  let home: IconButton
  private let backArrow, forwardArrow: ArrowButton
  var back: IconButton { backArrow }
  var forward: IconButton { forwardArrow }
  let reload: ReloadButton
  let address: NSTextField = AddressField()
  let menuButton, pluginsButton: OpenerButton
  let update: UpdateButton
  private let history = glassPlate(Style.piece / 2), again = glassPlate(Style.piece / 2), house = glassPlate(Style.piece / 2), mark = glassPlate(Style.piece / 2) // Behind Back and Forward, Reload, Home, and the bookmark
  private let tools = glassPlate(Style.piece / 2), player = glassPlate(Style.piece / 2), library = glassPlate(Style.piece / 2) // After the address: behind the extensions, the video tools, and what keeps a page
  private let last = glassPlate(Style.piece / 2) // Behind the menu's button, and Update while there is one
  private let split = BarView(Style.split)
  private let plate = ColorView(Style.accentPlate) // The colour of that piece while there is an update
  let site: SiteButton, video: OpenerButton, download: DownloadButton, save, collection, bookmark: IconButton
  private static let widest: CGFloat = 560 // The address
  private var hasVideo = false
  var start = Style.gap { didSet { needsLayout = true } } // Further in when the window buttons are beside it
  private var plugins: [PluginButton] = []
  let field = BarView()
  let icon: NSImageView = FieldIcon() // The site's or the search engine's, at the start of the field
  /// On a website, the button for its permissions is there instead, as the tab has the site's icon already.
  var showsSite = false { didSet { (site.isHidden, icon.isHidden) = (!showsSite, showsSite) } }

  init(_ browser: Browser) {
    backArrow = ArrowButton("chevron.left", "Back", browser, #selector(Browser.goBack(_:)), isBack: true)
    forwardArrow = ArrowButton("chevron.right", "Forward", browser, #selector(Browser.goForward(_:)), isBack: false)
    reload = ReloadButton(browser, #selector(Browser.reloadOrStop(_:)))
    home = IconButton("house", "Home (⇧⌘H)", browser, #selector(Browser.goHome(_:)))
    menuButton = OpenerButton("ellipsis", "Menu", browser, #selector(Browser.openMenu(_:)))
    menuButton.image = OpenerButton.dots(3)
    menuButton.setAccessibilityLabel("Menu")
    pluginsButton = OpenerButton("puzzlepiece.extension", "Extensions", browser, #selector(Browser.openPlugins(_:)))
    update = UpdateButton(browser, #selector(Browser.updateApp(_:)))
    site = SiteButton(browser, #selector(Browser.openSitePanel(_:)))
    video = OpenerButton("play.rectangle", "Video Tools", browser, #selector(Browser.openVideoPanel(_:)))
    download = DownloadButton(browser, #selector(Browser.openDownload(_:)))
    save = IconButton("plus.circle", "Save to Collection (⌘D)", browser, #selector(Browser.savePage(_:)))
    collection = IconButton("rectangle.stack", "Go to Collection", browser, #selector(Browser.openSiteCollection(_:)))
    bookmark = IconButton("bookmark", "Bookmark This Page (⇧⌘D)", browser, #selector(Browser.toggleBookmark(_:)))
    super.init(Style.ground)
    [history, again, house, mark, tools, player, library, plate, last].forEach(addSubview)
    plate.layer?.cornerRadius = Style.piece / 2
    let glass = glassPlate(Style.piece / 2)
    glass.autoresizingMask = [.width, .height]
    field.addSubview(glass)
    showEngine()
    address.setAccessibilityLabel("Search or web address")
    address.font = .systemFont(ofSize: 13)
    address.textColor = Style.text
    address.isBordered = false
    address.drawsBackground = false
    address.focusRingType = .none
    address.cell?.isScrollable = true
    address.cell?.sendsActionOnEndEditing = false
    address.delegate = browser
    address.target = browser
    address.action = #selector(Browser.openAddress(_:))
    icon.contentTintColor = Style.onGlass
    icon.setAccessibilityElement(false)
    icon.target = browser
    icon.action = #selector(Browser.focusAddress(_:))
    [icon, address].forEach(field.addSubview)
    site.isHidden = true
    [back, forward, split, reload, home, bookmark, field, site, pluginsButton, video, download, save, collection, update, menuButton].forEach(addSubview)
    for case let button as IconButton in subviews { button.layer?.cornerRadius = Style.control / 2 }
    for arrow in [backArrow, forwardArrow] {
      arrow.onLight = { [weak self] in
        guard let self else { return }
        split.isHidden = backArrow.isLit || forwardArrow.isLit
      }
    }
  }
  required init?(coder: NSCoder) { fatalError() }

  func showEngine() { address.placeholderAttributedString = NSAttributedString(string: "Search with \(SearchEngine.chosen.title) or enter an address", attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: Style.onGlass]) }

  func showUpdate(_ version: String?) {
    let label = version.map { "Update to \($0)" }
    guard label != update.toolTip else { return }
    update.toolTip = label
    update.setAccessibilityLabel(update.toolTip)
    needsLayout = true
  }

  func show(video: Bool, download: Bool, save: Bool, isSaved: Bool, collection: String?, isMarked: Bool) {
    if video != hasVideo { hasVideo = video; needsLayout = true }
    self.video.isEnabled = video
    bookmark.isEnabled = save
    site.isEnabled = save
    self.save.isEnabled = save // They stay in their places, so the address doesn't change its width from page to page
    self.download.isEnabled = download
    let label = isSaved ? "Saved to Collection (⌘D)" : "Save to Collection (⌘D)"
    if self.save.toolTip != label {
      self.save.toolTip = label
      self.save.image = NSImage(systemSymbolName: isSaved ? "checkmark.circle.fill" : "plus.circle", accessibilityDescription: label)?.withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
      self.save.contentTintColor = isSaved ? .systemGreen : Style.text
      self.save.setAccessibilityLabel(label)
    }
    let mark = isMarked ? "Remove Bookmark (⇧⌘D)" : "Bookmark This Page (⇧⌘D)"
    if bookmark.toolTip != mark {
      bookmark.toolTip = mark
      bookmark.image = NSImage(systemSymbolName: isMarked ? "bookmark.fill" : "bookmark", accessibilityDescription: mark)?.withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
      bookmark.setAccessibilityLabel(mark)
    }
    self.collection.toolTip = collection.map { "Go to \($0) in Collections" } ?? "Collections (⌘J)"
    self.collection.setAccessibilityLabel(self.collection.toolTip)
  }

  func showPlugins(_ faces: [PluginFace]) {
    if faces.map(\.id) != plugins.map(\.id) {
      plugins.forEach { $0.removeFromSuperview() }
      plugins = faces.map { PluginButton($0.id, address.target!, #selector(Browser.pressPlugin(_:))) }
      for button in plugins { button.layer?.cornerRadius = Style.control / 2; addSubview(button) }
      needsLayout = true
    }
    for (button, face) in zip(plugins, faces) { button.show(face) }
  }

  /// Its own, or the one for the menu that has it.
  func pluginButton(_ id: String) -> NSButton { plugins.first { $0.id == id && !$0.isHidden } ?? (pluginsButton.isHidden ? menuButton : pluginsButton) }

  /// Cmd+Return opens what is typed in a new tab.
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if [36, 76].contains(event.keyCode), event.modifierFlags.contains(.command), address.currentEditor() != nil, let browser = address.target as? Browser {
      browser.openAddressInNewTab()
      return true
    }
    return super.performKeyEquivalent(with: event)
  }

  override func layout() {
    super.layout()
    let top = (bounds.height - Style.control) / 2 // In the title bar there is a little less room
    let edge = (Style.piece - Style.control) / 2, pieceTop = top - edge, half = NSSize(width: Style.piece, height: Style.piece)
    bookmark.isHidden = bounds.width - start < 520
    for button in [reload, home, bookmark, video, pluginsButton, menuButton] { button.frame.size = NSSize(width: Style.control, height: Style.control) }
    // These two are as in Finder: each is as wide as it is high, with a line of 1 by 20 between them.
    back.frame = NSRect(origin: NSPoint(x: start, y: pieceTop), size: half)
    split.frame = NSRect(x: back.frame.maxX, y: pieceTop + 8, width: 1, height: 20)
    forward.frame = NSRect(origin: NSPoint(x: split.frame.maxX, y: pieceTop), size: half)
    history.frame = back.frame.union(forward.frame)
    reload.frame.origin = NSPoint(x: history.frame.maxX + Style.gap + edge, y: top)
    again.frame = reload.frame.insetBy(dx: -edge, dy: -edge)
    home.frame.origin = NSPoint(x: again.frame.maxX + Style.gap + edge, y: top)
    house.frame = home.frame.insetBy(dx: -edge, dy: -edge)
    let step = Style.control + Style.tight, island = Style.piece + Style.gap // What one more button takes, and one on a piece of its own
    let x = house.frame.maxX + Style.gap + (bookmark.isHidden ? 0 : island) // Where the address can start
    menuButton.frame.origin = NSPoint(x: bounds.width - Style.control - Style.gap - edge, y: top)
    let height = address.intrinsicContentSize.height
    // In a narrow window the address comes first. All that is left out is in the menu too, except the video tools.
    update.isHidden = update.toolTip == nil || bounds.width - start < 520
    update.frame.origin = NSPoint(x: menuButton.frame.minX - update.frame.width, y: top)
    last.frame = (update.isHidden ? menuButton.frame : update.frame.union(menuButton.frame)).insetBy(dx: -edge, dy: -edge)
    plate.isHidden = update.isHidden
    plate.frame = last.frame
    menuButton.contentTintColor = update.isHidden ? Style.text : Style.accentText
    collection.frame.origin = NSPoint(x: last.frame.minX - Style.gap - edge - Style.control, y: top)
    save.frame.origin = NSPoint(x: collection.frame.minX - Style.tight - Style.control, y: top)
    let room = save.frame.minX - edge - Style.gap - x - 160 // If only one of the two fits, it is the video's tools, as the menu has the download
    download.isHidden = room < step + (hasVideo ? island : 0)
    video.isHidden = room < island + (hasVideo ? 0 : step)
    download.frame.origin = NSPoint(x: save.frame.minX - step, y: top)
    let first = (download.isHidden ? save : download).frame.minX - edge
    library.frame = NSRect(x: first, y: pieceTop, width: collection.frame.maxX + edge - first, height: Style.piece)
    player.isHidden = video.isHidden
    player.frame = NSRect(x: first - island, y: pieceTop, width: Style.piece, height: Style.piece)
    video.frame.origin = NSPoint(x: player.frame.minX + edge, y: top)
    let after = video.isHidden ? library : player, last = after.frame.minX - Style.gap - edge // Where the extensions end
    var next = last + Style.tight
    pluginsButton.isHidden = !Plugins.isSupported || next - step - edge - Style.gap - x < 160
    if !pluginsButton.isHidden {
      next -= step
      pluginsButton.frame.origin = NSPoint(x: next, y: top)
    }
    let fits = max(0, Int((next - edge - Style.gap - x - 240) / step))
    for (index, button) in plugins.enumerated().reversed() { // The first ones keep their places
      button.isHidden = index >= fits
      if button.isHidden { continue }
      next -= step
      button.frame.origin = NSPoint(x: next, y: top)
    }
    tools.isHidden = next > last
    tools.frame = NSRect(x: next - edge, y: pieceTop, width: max(0, last + edge - (next - edge)), height: Style.piece)
    let end = (tools.isHidden ? after : tools).frame.minX - Style.gap
    let width = min(AddressRow.widest, max(0, end - x))
    field.frame = NSRect(x: max(x, min(end - width, ((bounds.width - width) / 2).rounded())), y: pieceTop, width: width, height: Style.piece) // In the middle of the window, if nothing is there
    mark.isHidden = bookmark.isHidden
    mark.frame = NSRect(x: field.frame.minX - island, y: pieceTop, width: Style.piece, height: Style.piece) // It stays beside the address
    bookmark.frame.origin = NSPoint(x: mark.frame.minX + edge, y: top)
    site.frame.origin = NSPoint(x: field.frame.minX + edge, y: top)
    // One that is alone on its piece fills it, as a smaller circle in that one looks wrong under the mouse.
    for button in [reload, home, bookmark, video, pluginsButton, menuButton] {
      let isAlone = button === menuButton ? update.isHidden : button === pluginsButton ? plugins.allSatisfy(\.isHidden) : true
      if isAlone { button.frame = button.frame.insetBy(dx: -edge, dy: -edge) }
      button.layer?.cornerRadius = button.frame.height / 2
    }
    icon.frame = NSRect(x: Style.gap + edge, y: (Style.piece - 16) / 2, width: 16, height: 16)
    let text = icon.frame.maxX + Style.gap
    address.frame = NSRect(x: text, y: (Style.piece - height) / 2, width: max(0, width - text - Style.gap - edge), height: height)
  }
}
