import WebKit

/// The app's own pages, such as simple-browser://collections. WebKit loads an empty page for each, so its tab, address, Back and Forward
/// work as for any other. The app shows a view of its own over it, or for home the same as in an empty tab.
enum OwnPage: Equatable {
  case home, collections, history, extensions, settings
  case site(String) // The settings of one, as SitePermissions names it: simple-browser://site?of=https://example.com
  static let scheme = "simple-browser"

  init?(_ url: URL?) {
    guard let url, OwnPage.has(url), let parts = URLComponents(url: url, resolvingAgainstBaseURL: false), ["", "/"].contains(parts.path),
          parts.fragment == nil, parts.user == nil, parts.port == nil, let name = parts.host?.lowercased() else { return nil }
    if name == "site" {
      guard let items = parts.queryItems, items.count == 1, items[0].name == "of", let site = SitePermissions.site(of: items[0].value.flatMap { URL(string: $0) }) else { return nil }
      self = .site(site)
      return
    }
    guard parts.query == nil, let page = name == "videos" ? .collections : [OwnPage.home, .collections, .history, .extensions, .settings].first(where: { $0.name == name }) else { return nil } // The old name of that page
    self = page
  }

  static func has(_ url: URL?) -> Bool { url?.scheme?.lowercased() == scheme }

  private var name: String { if case .site = self { "site" } else { "\(self)" } }
  var url: URL {
    var parts = URLComponents()
    (parts.scheme, parts.host) = (OwnPage.scheme, name)
    if case .site(let site) = self { parts.queryItems = [URLQueryItem(name: "of", value: site)] }
    return parts.url!
  }
  var title: String {
    if case .site(let site) = self { return "Settings for \(SiteIcon.site(of: URL(string: site)?.host))" }
    return self == .home ? "New Tab" : name.capitalized
  }
  var icon: NSImage? { NSImage(systemSymbolName: self == .home ? "house" : self == .collections ? "rectangle.stack" : self == .history ? "clock" : self == .extensions ? "puzzlepiece.extension" : "gearshape", accessibilityDescription: nil) }
}

/// What is shown over one of these pages.
@MainActor protocol OwnView: BarView {
  func focus()
  func refresh()
  func stop() // Before it is taken away
}

final class OwnPageLoader: NSObject, WKURLSchemeHandler {
  static let shared = OwnPageLoader()

  func webView(_ page: WKWebView, start task: WKURLSchemeTask) {
    guard let url = task.request.url, let own = OwnPage(url) else { return task.didFailWithError(URLError(.badURL)) }
    let text = Data("<!doctype html><title>\(own.title)</title><style>body { background: #fff } @media (prefers-color-scheme: dark) { body { background: #171717 } }</style><body>".utf8)
    task.didReceive(URLResponse(url: url, mimeType: "text/html", expectedContentLength: text.count, textEncodingName: "utf-8"))
    task.didReceive(text)
    task.didFinish()
  }
  func webView(_ page: WKWebView, stop task: WKURLSchemeTask) {}
}
