import WebKit

/// How much of a site's colour the bars and the tabs at a side take on, in percent. At 0 they keep the theme's own.
@MainActor enum Ambient {
  static let changed = Notification.Name("AmbientChanged")

  static var chosen: Int {
    get { (UserDefaults.standard.object(forKey: "ambient") as? Int).map { min(100, max(0, $0)) } ?? 100 }
    set {
      guard newValue != chosen else { return }
      UserDefaults.standard.set(min(100, max(0, newValue)), forKey: "ambient")
      NotificationCenter.default.post(name: changed, object: nil)
    }
  }
}

/// The bars take their colour from the top of the page, as in Apple Music, so they blend into it. The tabs at a side are on glass in the site's main colour.
enum BarColor {
  /// The colour itself if the names can be read on it, or else a darker one in the dark theme and a lighter one in the light theme. The theme never changes with the page.
  /// Nothing for the app's own pages. With less than 100 percent, the rest is the theme's own colour.
  static func fit(_ color: NSColor?, _ percent: Int = 100) -> NSColor {
    guard let color = color?.usingColorSpace(.sRGB) else { return Style.ground }
    return Style.color(mix(shade(color, dark: true), percent, .darkAqua), mix(shade(color, dark: false), percent, .aqua))
  }

  /// For the light theme, a deep colour if light names suit it better than dark ones, as on red: with dark names it would have to turn pink. With a low percentage it is pale anyway.
  static func deep(_ color: NSColor?, _ percent: Int) -> NSColor? {
    guard let color = color?.usingColorSpace(.sRGB) else { return nil }
    let mixed = mix(color, percent, .aqua)
    return step(mixed, dark: true) <= step(mixed, dark: false) ? shade(mixed, dark: true) : nil
  }

  private static func mix(_ color: NSColor, _ percent: Int, _ look: NSAppearance.Name) -> NSColor {
    var ground = Style.ground
    NSAppearance(named: look)?.performAsCurrentDrawingAppearance { ground = NSColor(cgColor: Style.ground.cgColor)?.usingColorSpace(.sRGB) ?? ground }
    return color == Style.ground ? ground : ground.blended(withFraction: CGFloat(percent) / 100, of: color) ?? ground
  }

  /// How many twentieths darker or lighter it has to be for the names.
  private static func step(_ color: NSColor, dark: Bool) -> Int {
    (0...20).first { color.blended(withFraction: CGFloat($0) / 20, of: dark ? .black : .white).map { isReadable(dark ? 0.9 : 0.28, dark ? 7.5 : 5.5, on: $0) } ?? false } ?? 20
  }
  /// Without a colour of its own, such as white in the dark theme, it is the theme's. A grey in between would fit neither.
  private static func shade(_ color: NSColor, dark: Bool) -> NSColor {
    let step = step(color, dark: dark)
    return step == 0 || color.saturationComponent > 0.2 ? color.blended(withFraction: CGFloat(step) / 20, of: dark ? .black : .white) ?? Style.ground : Style.ground
  }

  /// For names in this grey, as in `Style.onGlass`. Glass takes some of the contrast away, most of all from a dark colour.
  private static func isReadable(_ grey: CGFloat, _ contrast: CGFloat, on back: NSColor) -> Bool {
    func linear(_ part: CGFloat) -> CGFloat { part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4) }
    guard let back = back.usingColorSpace(.sRGB) else { return false }
    let light = 0.2126 * linear(back.redComponent) + 0.7152 * linear(back.greenComponent) + 0.0722 * linear(back.blueComponent), name = linear(grey)
    return (max(light, name) + 0.05) / (min(light, name) + 0.05) >= contrast
  }

  /// The colour at the top of the page, and the site's main colour if it has one: that of the page, or else of its icon, or else its `theme-color`.
  @MainActor static func read(_ page: WKWebView, icon: NSImage?, _ answer: @escaping @MainActor (_ top: NSColor, _ main: NSColor?) -> Void) {
    page.evaluateJavaScript(script, in: nil, in: Describer.world) { result in
      guard let found = (try? result.get()) as? [[Double]], found.count == 3, let top = color(found[0]) else { return }
      answer(top, color(found[1]) ?? icon.flatMap(main) ?? color(found[2]))
    }
  }
  /// The strong colour that most of an icon has.
  private static func main(of icon: NSImage) -> NSColor? {
    let side = 16
    guard let image = icon.cgImage(forProposedRect: nil, context: nil, hints: nil), let space = CGColorSpace(name: CGColorSpace.sRGB),
      let canvas = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 4 * side, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    canvas.interpolationQuality = .high
    canvas.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    guard let data = canvas.data?.bindMemory(to: UInt8.self, capacity: 4 * side * side) else { return nil }
    let strong = (0..<side * side).compactMap { at -> NSColor? in
      guard data[4 * at + 3] > 200 else { return nil }
      let color = NSColor(srgbRed: CGFloat(data[4 * at]) / 255, green: CGFloat(data[4 * at + 1]) / 255, blue: CGFloat(data[4 * at + 2]) / 255, alpha: 1)
      return color.saturationComponent > 0.45 && color.brightnessComponent > 0.28 ? color : nil
    }
    let groups = Dictionary(grouping: strong) { Int($0.hueComponent * 12 + 0.5) % 12 }
    guard let most = groups.values.max(by: { $0.count < $1.count }), most.count >= side * side / 12 else { return nil }
    return most.sorted { $0.saturationComponent * $0.brightnessComponent < $1.saturationComponent * $1.brightnessComponent }[most.count / 2] // Not one from an edge, which is mixed with what is beside it
  }
  private static func color(_ parts: [Double]?) -> NSColor? {
    guard let parts, parts.count >= 3 else { return nil }
    return NSColor(srgbRed: parts[0] / 255, green: parts[1] / 255, blue: parts[2] / 255, alpha: 1)
  }

  /// A canvas turns every way to write a colour into numbers.
  /// The main colour is the strong one that most of the buttons, borders and areas in view have. Not one from a picture, or from behind one: some sites fill that place with the picture's colour.
  private static let script = """
    (() => {
      const canvas = document.createElement('canvas').getContext('2d', { willReadFrequently: true })
      canvas.canvas.width = canvas.canvas.height = 1
      const known = new Map()
      const read = text => {
        if (!known.has(text)) {
          canvas.clearRect(0, 0, 1, 1)
          canvas.fillStyle = '#0000'
          canvas.fillStyle = text
          canvas.fillRect(0, 0, 1, 1)
          known.set(text, [...canvas.getImageData(0, 0, 1, 1).data])
        }
        return known.get(text)
      }
      const top = () => {
        const places = [document.body] // Last, as its colour also fills what it doesn't cover itself
        for (let at = document.elementFromPoint(innerWidth / 2, 4); at; at = at.parentElement) places.splice(-1, 0, at)
        for (const at of places.filter(Boolean)) {
          const color = read(getComputedStyle(at).backgroundColor)
          if (color[3] > 200) return color
        }
        if (document.readyState === 'loading') return null
        const isDark = getComputedStyle(document.documentElement).colorScheme.includes('dark') && matchMedia('(prefers-color-scheme: dark)').matches
        return isDark ? [0, 0, 0, 255] : [255, 255, 255, 255]
      }
      const strong = color => {
        const most = Math.max(...color.slice(0, 3)), least = Math.min(...color.slice(0, 3))
        return color[3] > 200 && most > 70 && (most - least) / most > 0.45
      }
      const hue = ([r, g, b]) => Math.atan2(Math.sqrt(3) * (g - b), 2 * r - g - b) * 180 / Math.PI
      const pictures = 'img, video, canvas, iframe, picture, svg image'
      const holdsPicture = at => {
        const size = at.getBoundingClientRect()
        return [...at.querySelectorAll(pictures)].some(picture => { const own = picture.getBoundingClientRect(); return own.width * own.height > size.width * size.height / 2 })
      }
      const main = () => {
        const seen = new Map(), step = 24
        for (let y = step / 2; y < innerHeight; y += step) for (let x = step / 2; x < innerWidth; x += step) {
          for (const at of document.elementsFromPoint(x, y)) { // From the front to the back
            if (at.matches(pictures)) break
            let has = seen.get(at)
            if (!has) {
              const style = getComputedStyle(at), back = read(style.backgroundColor)
              const fills = [back, ...(style.backgroundImage.match(/(rgba?|color|oklch|oklab|lab|lch)\\([^()]*\\)/g) || []).map(read)]
              const edge = parseFloat(style.borderTopWidth) >= 1 ? read(style.borderTopColor) : back
              const isSeen = style.opacity > 0.8 && at.checkVisibility?.({ opacityProperty: true }) !== false
              const colors = isSeen ? [[edge, 0.25], ...fills.map(color => [color, 1])].filter(([color]) => strong(color)) : []
              seen.set(at, has = { hits: 0, colors: new Map(colors.length && holdsPicture(at) ? [] : colors), fills: isSeen && (back[3] > 200 || style.backgroundImage !== 'none') })
            }
            has.hits++
            if (has.fills) break
          }
        }
        const found = new Map()
        for (const { hits, colors } of seen.values()) for (const [color, share] of colors) found.set(color, (found.get(color) || 0) + share * Math.min(hits, 20)) // One large area is not everything
        const near = color => {
          let sum = 0
          for (const [other, count] of found) { const turn = Math.abs(hue(color) - hue(other)); if (Math.min(turn, 360 - turn) < 25) sum += count }
          return sum + found.get(color) / 1000
        }
        const best = [...found.keys()].map(color => [near(color), color]).sort((a, b) => b[0] - a[0])[0]
        return best && best[0] >= 8 ? best[1] : [] // Less is a badge or a small icon
      }
      const first = top(), named = read(document.querySelector('meta[name="theme-color"]')?.content || '#0000')
      return first && [first, main(), strong(named) ? named : []]
    })()
    """
}
