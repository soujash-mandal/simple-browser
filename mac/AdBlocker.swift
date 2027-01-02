import WebKit

/// Keeps ads from loading, with WebKit's own blocker and EasyList. A second list only stops jumps to ad sites. youtube.js takes care of the ads inside YouTube's videos.
@MainActor enum AdBlocker {
  private static let source = URL(string: "https://easylist.to/easylist/easylist.txt")!
  private static let jumpSource = URL(string: "https://raw.githubusercontent.com/hagezi/dns-blocklists/main/adblock/popupads.txt")!
  private static let names = ["ads-block-1", "ads-hide-1"] // Raise the number when FilterList changes, so the rules are made again
  private static let store = WKContentRuleListStore.default()!
  private static let settings = UserDefaults.standard

  private static var lists: [WKContentRuleList] = []
  private static var adSites: Set<String> = []
  private static var jumpSites: Set<String> = [] // More of them, from the second list
  private static let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent(Bundle.main.bundleIdentifier!)
  private static let adSitesFile = folder.appendingPathComponent("ad-sites.txt"), jumpSitesFile = folder.appendingPathComponent("jump-sites.txt")
  private static var updating = false
  private static let controllers = NSMapTable<WKUserContentController, NSNumber>.weakToStrongObjects() // And if each is blocking now

  private static let youtube = WKUserScript(
    source: try! String(contentsOf: Bundle.main.url(forResource: "youtube", withExtension: "js")!, encoding: .utf8),
    injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page)

  /// Sites can slide or fade from one page to the next, as YouTube does with a video. Here a page just appears. Not about ads, but every page needs it.
  private static let still = WKUserScript(source: """
    (() => {
      const skip = (change) => { change?.ready.catch(() => {}); change?.skipTransition(); return change; };
      const start = Document.prototype.startViewTransition;
      if (start) Document.prototype.startViewTransition = new Proxy(start, { apply: (run, self, args) => skip(Reflect.apply(run, self, args)) });
      addEventListener('pagereveal', (event) => skip(event.viewTransition));
    })();
    """, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page)

  // MARK: Pages

  /// Call before a page opens, as sites can be left out.
  static func prepare(_ controller: WKUserContentController, for url: URL?) {
    let on = isOn(for: url), now = controllers.object(forKey: controller)?.boolValue
    if now == nil || (url != nil && now != on) { set(controller, on) } // A tab opened by a page shares that page's controller
    Task { await update() }
  }

  private static func set(_ controller: WKUserContentController, _ on: Bool) {
    controllers.setObject(on as NSNumber, forKey: controller)
    controller.removeAllContentRuleLists()
    controller.removeAllUserScripts()
    controller.addUserScript(Describer.script)
    controller.addUserScript(Media.script)
    controller.addUserScript(NewTabs.script)
    controller.addUserScript(Plugins.script)
    controller.addUserScript(still)
    controller.addUserScript(Media.next)
    guard on else { return }
    lists.forEach(controller.add)
    controller.addUserScript(youtube)
  }

  /// If a page is sending someone to a site that is only there for ads. Opening such a site yourself, and moving around in it, is fine.
  static func isAd(_ url: URL?, from page: URL?) -> Bool {
    guard isOn(for: page), let host = url?.host?.lowercased() else { return false }
    let parts = host.split(separator: ".")
    let names = parts.indices.lazy.map { parts[$0...].joined(separator: ".") }
    guard let site = names.first(where: { adSites.contains($0) || jumpSites.contains($0) || adSites.contains("@" + $0) }),
      adSites.contains(site) || !adSites.contains("@" + site) else { return false }
    return !covers(site, page?.host?.lowercased() ?? "")
  }

  // MARK: Sites that may show ads

  static let changed = Notification.Name("SitesWithAdsChanged")
  static var sitesWithAds: [String] { Set(allowed).sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
  static func block(_ site: String) { allowed.removeAll { $0 == site } }

  private static var allowed: [String] {
    get { settings.stringArray(forKey: "sitesWithAds") ?? [] }
    set {
      settings.set(newValue, forKey: "sitesWithAds")
      NotificationCenter.default.post(name: changed, object: nil)
    }
  }

  private static func covers(_ site: String, _ host: String) -> Bool { host == site || host.hasSuffix("." + site) }

  static func isOn(for url: URL?) -> Bool {
    guard let host = url?.host?.lowercased() else { return true }
    return !allowed.contains { covers($0, host) }
  }

  static func toggle(for url: URL) {
    guard let host = url.host?.lowercased() else { return }
    if isOn(for: url) {
      allowed.append(host.hasPrefix("www.") ? String(host.dropFirst(4)) : host)
    } else {
      allowed.removeAll { covers($0, host) }
    }
  }

  // MARK: The lists

  /// When the ad list in use was downloaded.
  static var listDate: Date? { settings.object(forKey: "adListDate") as? Date }

  /// Gets what was stored earlier, then a new copy of each list when the last one is over three days old.
  static func update() async {
    if updating { return }
    updating = true
    defer { updating = false }
    if jumpSites.isEmpty { jumpSites = await read(jumpSitesFile) }
    async let ads: Void = updateEasyList(), jumps: Void = updateJumpSites() // Side by side, so one that fails doesn't hold up the other
    _ = await (ads, jumps)
  }

  private static func updateEasyList() async {
    if lists.isEmpty {
      var saved: [WKContentRuleList] = []
      for name in names { if let list = try? await store.contentRuleList(forIdentifier: name) { saved.append(list) } }
      if saved.count == names.count { use(saved) }
      adSites = await read(adSitesFile)
    }
    guard isDue("adList", isMissing: lists.isEmpty || adSites.isEmpty) else { return }
    do {
      guard let text = try await download(source) else { return }
      let (rules, sites) = try await Task.detached(priority: .utility) { (try FilterList.convert(text), FilterList.adSites(text)) }.value
      var made: [WKContentRuleList] = []
      for (name, json) in zip(names, [rules.block, rules.hide]) {
        if let list = try await store.compileContentRuleList(forIdentifier: name, encodedContentRuleList: json) { made.append(list) }
      }
      guard made.count == names.count else { return }
      adSites = sites
      write(sites, to: adSitesFile)
      settings.set(Date(), forKey: "adListDate")
      use(made)
    } catch {
      NSLog("The ad list could not be updated: %@", "\(error)") // The one from before stays in use
    }
  }

  private static func updateJumpSites() async {
    guard isDue("jumpList", isMissing: jumpSites.isEmpty) else { return }
    do {
      guard let text = try await download(jumpSource) else { return }
      let sites = await Task.detached(priority: .utility) { FilterList.adSites(text) }.value
      guard sites.count > 10_000 else { return }
      jumpSites = sites
      write(sites, to: jumpSitesFile)
      settings.set(Date(), forKey: "jumpListDate")
    } catch {
      NSLog("The list of ad sites could not be updated: %@", "\(error)") // The one from before stays in use
    }
  }

  /// If it is time to download a list. One that is missing is tried again sooner.
  private static func isDue(_ list: String, isMissing: Bool) -> Bool {
    let age = { (key: String) in abs((settings.object(forKey: list + key) as? Date ?? .distantPast).timeIntervalSinceNow) }
    if !isMissing, age("Date") < 3 * 86_400 || age("Tried") < 3_600 { return false }
    if age("Tried") < 30 { return false }
    settings.set(Date(), forKey: list + "Tried")
    return true
  }

  /// Nothing if the answer isn't a whole list.
  private static func download(_ source: URL) async throws -> String? {
    let (data, answer) = try await URLSession(configuration: .ephemeral).data(from: source)
    let text = String(decoding: data, as: UTF8.self)
    guard (answer as? HTTPURLResponse)?.statusCode == 200, text.hasPrefix("[Adblock"), data.count > 500_000 else { return nil }
    return text
  }

  private static func read(_ file: URL) async -> Set<String> {
    await Task.detached { Set((try? String(contentsOf: file, encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []) }.value
  }

  private static func write(_ sites: Set<String>, to file: URL) {
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try? sites.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
  }

  private static func use(_ new: [WKContentRuleList]) {
    lists = new
    for controller in controllers.keyEnumerator().allObjects as! [WKUserContentController] {
      set(controller, controllers.object(forKey: controller)?.boolValue ?? true)
    }
  }
}
