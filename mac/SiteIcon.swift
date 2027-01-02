import WebKit

/// Finds a site's icon, asking only the site itself, and keeps those of the sites in the history.
@MainActor enum SiteIcon {
  private static let session = URLSession(configuration: .ephemeral) // Keeps no cookies
  private static let globe = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
  private static let writer = DispatchQueue(label: "icons")
  private static var known: [String: NSImage?] = [:] // By site, also when there is none

  static func load(for page: WKWebView) async -> NSImage? {
    let find = """
      [...document.querySelectorAll('link[rel~="icon" i]')].map((link) => link.href)
        .concat(/^http/.test(location.protocol) ? [new URL('/favicon.ico', location.href).href] : [])
      """
    guard let links = try? await page.evaluateJavaScript(find, contentWorld: Describer.world) as? [String] else { return nil }
    for link in links {
      guard let image = await get(link, most: 300_000) else { continue }
      image.size = NSSize(width: 16, height: 16)
      return image
    }
    return nil
  }

  private static func get(_ link: String, most: Int) async -> NSImage? {
    guard let url = URL(string: link), ["http", "https", "data"].contains(url.scheme) else { return nil }
    let request = URLRequest(url: url, timeoutInterval: 10)
    guard let (data, response) = try? await session.data(for: request), data.count < most,
          (response as? HTTPURLResponse)?.statusCode ?? 200 == 200, let image = NSImage(data: data), image.isValid else { return nil }
    return image
  }

  // MARK: Large icons, for shortcuts

  private static var large: [String: NSImage?] = [:] // By site, also when there is none
  private static var asked: Set<String> = [] // Once for each time the app runs
  private static let largeSide = 180

  /// The one that the page has for the home screen of a phone. Only for a site with a shortcut. True if there is one.
  static func loadLarge(for page: WKWebView, host: String) async -> Bool {
    let site = site(of: host)
    guard !asked.contains(site), Bookmarks.shortcuts.all.contains(where: { self.site(of: $0.url.host) == site }) else { return false }
    asked.insert(site)
    let find = """
      (() => {
        const size = (link) => Math.max(0, ...(link.getAttribute('sizes') || '').split(/\\s+/).map((one) => parseInt(one) || 0))
        const all = (rel) => [...document.querySelectorAll(rel)].sort((a, b) => size(b) - size(a))
        return [...all('link[rel~="apple-touch-icon" i], link[rel~="apple-touch-icon-precomposed" i]'), ...all('link[rel~="icon" i]').filter((link) => size(link) >= 96)].map((link) => link.href).slice(0, 4)
          .concat(/^http/.test(location.protocol) ? [new URL('/apple-touch-icon.png', location.href).href] : [])
      })()
      """
    guard let links = try? await page.evaluateJavaScript(find, contentWorld: Describer.world) as? [String] else { return false }
    for link in links {
      guard let image = await get(link, most: 1_000_000), image.representations.map(\.pixelsWide).max() ?? 0 >= 57 else { continue }
      guard History.shared.has(site) else { return false }
      large[site] = image
      write(image, side: largeSide, to: file(site + largeMark))
      return true
    }
    return false
  }
  private static let largeMark = "@large" // No host has this sign

  private static func knownLarge(_ site: String) -> NSImage? {
    if large[site] == nil { large[site] = .some(History.shared.has(site) ? read(site + largeMark, side: largeSide) : nil) }
    return large[site]!
  }

  // MARK: Kept icons

  /// The site a host belongs to, the same with and without www.
  nonisolated static func site(of host: String?) -> String {
    let host = host?.lowercased() ?? ""
    return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
  }

  /// The icon if it is known, or a globe. It never asks a site for one.
  static func known(for url: URL?) -> NSImage? {
    let site = site(of: url?.host)
    if known[site] == nil { known[site] = .some(History.shared.has(site) ? read(site) : nil) }
    return known[site]! ?? globe
  }

  private static var faces: [String: (source: NSImage?, face: NSImage)] = [:]
  private static let paints: [NSColor] = [.systemBlue, .systemPink, .systemOrange, .systemGreen, .systemPurple, .systemTeal, .systemIndigo, .systemRed]

  /// For a shortcut: a square with round corners, like an app on a phone. It has the site's large icon, its small one on white, or the first letter of its name on a colour until the site was visited.
  static func face(of bookmark: Bookmark) -> NSImage {
    let site = site(of: bookmark.url.host), small = known(for: bookmark.url), big = knownLarge(site)
    let source = big ?? (small === globe ? nil : small)
    let letter = (bookmark.title.first { $0.isLetter || $0.isNumber } ?? "•").uppercased(), key = letter + site
    if let old = faces[key], old.source === source { return old.face }
    let paint = paints[site.utf8.reduce(0) { ($0 * 31 + Int($1)) % 9973 } % paints.count] // The same one each time
    let face = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { all in
      NSBezierPath(roundedRect: all, xRadius: 15, yRadius: 15).addClip()
      NSGraphicsContext.current?.imageInterpolation = .high
      (source == nil ? paint : .white).setFill()
      all.fill()
      if let source { source.draw(in: big == nil ? all.insetBy(dx: 16, dy: 16) : all); return true }
      let text = NSAttributedString(string: letter, attributes: [.font: NSFont.systemFont(ofSize: 34, weight: .semibold), .foregroundColor: NSColor.white]), size = text.size()
      text.draw(at: NSPoint(x: (all.width - size.width) / 2, y: (all.height - size.height) / 2))
      return true
    }
    faces[key] = (source, face)
    return face
  }

  static func remember(_ icon: NSImage, for host: String) {
    let site = site(of: host)
    guard History.shared.has(site) else { return }
    known[site] = icon
    write(icon, side: 32, to: file(site))
  }

  /// Drawn anew at that many pixels, so nothing of the site's own file is kept.
  private static func write(_ icon: NSImage, side: Int, to file: URL?) {
    guard let file, let copy = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
    copy.size = NSSize(width: side / 2, height: side / 2)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: copy)
    NSGraphicsContext.current?.imageInterpolation = .high
    icon.draw(in: NSRect(origin: .zero, size: copy.size))
    NSGraphicsContext.restoreGraphicsState()
    guard let data = copy.representation(using: .png, properties: [:]) else { return }
    writer.async {
      PrivateFile.write(data, to: file)
      trim(file.deletingLastPathComponent())
    }
  }

  static func forget(_ site: String) {
    known[site] = nil
    large[site] = nil
    asked.remove(site)
    for file in [file(site), file(site + largeMark)].compactMap({ $0 }) { writer.async { try? FileManager.default.removeItem(at: file) } }
  }

  static func forgetAll() {
    (known, large, asked, faces) = ([:], [:], [], [:])
    if let folder { writer.async { try? FileManager.default.removeItem(at: folder) } }
  }

  /// Returns when everything is written, for when the app quits.
  static func finish() { writer.sync {} }

  nonisolated static let limit = 1000
  private static var folder: URL? { History.shared.folder?.appendingPathComponent("icons") }

  /// Past the limit, the icons of the sites that were not visited for longest go.
  nonisolated private static func trim(_ folder: URL) {
    let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
    guard files.count > limit else { return }
    let dated = files.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) }
    for (file, _) in dated.sorted(by: { $0.1 < $1.1 }).prefix(files.count - limit) { try? FileManager.default.removeItem(at: file) }
  }

  /// Only letters, digits, dots and dashes stay as they are, so a name can't lead to another folder.
  private static func file(_ site: String) -> URL? {
    let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
    guard !site.isEmpty, let name = site.addingPercentEncoding(withAllowedCharacters: plain), name.utf8.count < 250 else { return nil }
    return folder?.appendingPathComponent(name + ".png")
  }

  /// Takes only what `remember` could have written: a PNG of the right size.
  private static func read(_ site: String, side: Int = 32) -> NSImage? {
    guard let file = file(site), let about = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
          about.isRegularFile == true, about.fileSize ?? .max < side * side * 5,
          let data = try? Data(contentsOf: file), data.starts(with: [0x89, 0x50, 0x4E, 0x47]),
          let image = NSBitmapImageRep(data: data), image.pixelsWide == side, image.pixelsHigh == side else { return nil }
    let icon = NSImage(size: NSSize(width: side / 2, height: side / 2))
    image.size = icon.size
    icon.addRepresentation(image)
    return icon
  }
}
