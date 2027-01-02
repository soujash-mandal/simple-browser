import AppKit
import WebKit

/// What a site has to ask for before it can use it.
enum SitePermission: String, CaseIterable {
  case location, camera, microphone

  var title: String { rawValue.capitalized }
  var symbol: String { self == .location ? "location" : self == .camera ? "video" : "mic" }

  /// WebKit lets the app decide on the location only from macOS 27 on. Before that, no site gets it.
  static var supported: [SitePermission] {
    if #available(macOS 27.0, *) { return allCases }
    return [.camera, .microphone]
  }
}

/// What someone answered, for each site. Without an answer, the site asks.
@MainActor enum SitePermissions {
  static let changed = Notification.Name("SitePermissionsChanged")
  private static let key = "sitePermissions"
  private static let settings = UserDefaults.standard
  fileprivate static var waiting: [String: [(Bool) -> Void]] = [:] // Those that came while the same question is up

  private static var answers: [String: [String: Bool]] {
    get { settings.dictionary(forKey: key) as? [String: [String: Bool]] ?? [:] }
    set {
      settings.set(newValue, forKey: key)
      NotificationCenter.default.post(name: changed, object: nil)
    }
  }

  static var all: [(site: String, what: SitePermission, isAllowed: Bool)] {
    answers.sorted { name(of: $0.key) < name(of: $1.key) }.flatMap { site, given in SitePermission.allCases.compactMap { what in given[what.rawValue].map { (site, what, $0) } } }
  }

  static func answer(_ what: SitePermission, for site: String) -> Bool? { answers[site]?[what.rawValue] }

  /// Nothing makes the site ask again.
  static func set(_ isAllowed: Bool?, _ what: SitePermission, for site: String) {
    var given = answers[site] ?? [:]
    given[what.rawValue] = isAllowed
    answers[site] = given.isEmpty ? nil : given
    guard isAllowed != true, let app = NSApp.delegate as? AppDelegate else { return }
    for page in app.browsers.flatMap(\.tabs).map(\.page) where self.site(of: page.url) == site { // Also if it is in use right now
      if what == .camera { page.setCameraCaptureState(.none) }
      if what == .microphone { page.setMicrophoneCaptureState(.none) }
    }
  }

  /// With the history, as it says where someone has been.
  static func forget() { answers = [:] }

  /// The address up to the path. Another port is another site, and so is http. Only the web has any.
  nonisolated static func site(_ scheme: String?, _ host: String?, _ port: Int?) -> String? {
    guard let scheme = scheme?.lowercased(), ["http", "https"].contains(scheme), let host = host?.lowercased(), !host.isEmpty else { return nil }
    let port = port ?? 0
    return "\(scheme)://\(host)" + ([0, scheme == "https" ? 443 : 80].contains(port) ? "" : ":\(port)")
  }
  nonisolated static func site(of url: URL?) -> String? { site(url?.scheme, url?.host, url?.port) }

  static func name(of site: String) -> String { site.replacingOccurrences(of: "https://", with: "") }

  static func menu(_ what: SitePermission, for site: String) -> NSMenu {
    let menu = NSMenu(title: what.title), now = answer(what, for: site)
    menu.items = [("Ask", nil), ("Allow", true), ("Block", false)].map { title, value in
      let item = ActionItem(title) { set(value, what, for: site) }
      item.state = now == value ? .on : .off
      return item
    }
    return menu
  }
}

/// The cookies and everything else that a site keeps on this Mac.
@MainActor enum SiteData {
  /// WebKit keeps them by the part of an address that one owner has, such as example.co.in for www.example.co.in.
  static func records(of host: String) async -> [WKWebsiteDataRecord] {
    let host = host.lowercased()
    return await Browser.dataStore.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()).filter { host == $0.displayName || host.hasSuffix("." + $0.displayName) }
  }
  static func clear(_ records: [WKWebsiteDataRecord]) async { await Browser.dataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: records) }
}

extension Browser {
  /// For the menu with three dots. Grey without a site.
  func makePermissionsItem() -> NSMenuItem {
    let holder = NSMenuItem(title: "Site Permissions", action: nil, keyEquivalent: "")
    guard let site = SitePermissions.site(of: active.page.url) else { return holder }
    let menu = NSMenu(title: holder.title)
    menu.items = permissionItems(for: site)
    holder.submenu = menu
    return holder
  }

  private func permissionItems(for site: String) -> [NSMenuItem] {
    SitePermission.supported.map { what in
      let now = SitePermissions.answer(what, for: site)
      let item = NSMenuItem(title: what.title + (now.map { $0 ? ": Allowed" : ": Blocked" } ?? ""), action: nil, keyEquivalent: "")
      item.image = NSImage(systemSymbolName: what.symbol, accessibilityDescription: nil)
      item.submenu = SitePermissions.menu(what, for: site)
      return item
    }
  }

  /// For the button at the start of the address field: what there is to know and to change about the site.
  func makeSiteMenu() -> NSMenu? {
    guard let url = webPage, let host = url.host, let site = SitePermissions.site(of: url) else { return nil }
    let isSafe = url.scheme?.lowercased() == "https" && active.page.hasOnlySecureContent
    let connection = NSMenuItem(title: isSafe ? "Connection Is Secure" : "Connection Is Not Secure", action: nil, keyEquivalent: "") // Without an action it is grey
    connection.image = NSImage(systemSymbolName: isSafe ? "lock" : "lock.open", accessibilityDescription: nil)
    let clear = ActionItem("Clear Cookies and Site Data…") { [weak self] in self?.askToClearData(of: host, in: self?.active.page) }
    clear.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)
    let settings = ActionItem("Site Settings…") { [weak self] in self?.openSettings(of: site) }
    settings.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
    let menu = NSMenu(title: "Site Permissions")
    menu.items = [.sectionHeader(title: SitePermissions.name(of: site)), connection, .separator()] + permissionItems(for: site) + [.separator(), clear, settings]
    return menu
  }

  /// Without a page, those that are open stay as they are.
  func askToClearData(of host: String, in page: WKWebView? = nil) {
    Task {
      let found = await SiteData.records(of: host)
      guard let name = found.first?.displayName else { return showNote("\(host) keeps no cookies or data on this Mac") }
      let alert = NSAlert()
      alert.messageText = "Clear the cookies and data of \(name)?"
      alert.informativeText = "This signs you out of \(name) and everything under it\(page == nil ? ". Pages that are open change when you reload them." : ", and reloads the page.") It can't be undone."
      alert.addButton(withTitle: "Clear").hasDestructiveAction = true
      alert.addButton(withTitle: "Cancel")
      guard alert.runModal() == .alertFirstButtonReturn else { return }
      await SiteData.clear(found)
      page?.reload()
      if page == nil { showNote("Cleared the cookies and data of \(name)") }
    }
  }

  // WebKit names the site of the whole page, also for a frame of another site in it. Such a frame can only ask if the page lets it.

  @available(macOS 27.0, *)
  func webView(_ page: WKWebView, requestGeolocationPermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
    decide([.location], origin, page) { [weak self] isAllowed in
      guard isAllowed else { return decisionHandler(.deny) }
      Location.shared.prepare(for: page) { isReady in
        decisionHandler(isReady ? .grant : .deny)
        guard Location.shared.isRefused else { return }
        self?.showNote("macOS doesn't let Simple Browser know the location", button: "Open Settings") {
          NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!)
        }
      }
    }
  }

  func webView(_ page: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
    let wanted: [SitePermission] = switch type {
    case .camera: [.camera]
    case .microphone: [.microphone]
    default: [.camera, .microphone]
    }
    decide(wanted, origin, page) { decisionHandler($0 ? .grant : .deny) }
  }

  /// Asks only for what has no answer yet, and keeps the answer. Closing the tab instead says no this once.
  private func decide(_ wanted: [SitePermission], _ origin: WKSecurityOrigin, _ page: WKWebView, done: @escaping (Bool) -> Void) {
    guard let site = SitePermissions.site(origin.protocol, origin.host, origin.port) else { return done(false) }
    let answers = wanted.map { SitePermissions.answer($0, for: site) }
    if answers.contains(false) { return done(false) }
    let open = zip(wanted, answers).filter { $1 == nil }.map(\.0)
    if open.isEmpty { return done(true) }
    let question = "Allow \(SitePermissions.name(of: site)) to \(open == [.location] ? "know where you are" : "use your " + open.map(\.rawValue).joined(separator: " and "))?"
    if SitePermissions.waiting[question] != nil { SitePermissions.waiting[question]?.append(done); return }
    SitePermissions.waiting[question] = [done]
    ask(question, "You can change this later in Settings.", for: page) { answer in
      if let answer { open.forEach { SitePermissions.set(answer, $0, for: site) } }
      SitePermissions.waiting.removeValue(forKey: question)?.forEach { $0(answer == true) }
    }
  }
}
