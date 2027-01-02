import WebKit

/// Restarts the app into a newer build that is waiting where this one was opened from.
@MainActor enum Update {
  struct Version {
    let name: String
    let build: Int

    init?(_ info: [String: Any]?) {
      guard let name = info?["CFBundleShortVersionString"] as? String, let build = Int(info?["CFBundleVersion"] as? String ?? "") else { return nil }
      self.name = name
      self.build = build
    }
  }

  static let running = Version(Bundle.main.infoDictionary) // Read when the app opened, so a new build doesn't change it

  /// The newer build, if there is one.
  static var waiting: Version? {
    guard let running, let data = try? Data(contentsOf: Bundle.main.bundleURL.appendingPathComponent("Contents/Info.plist")),
      let found = Version(try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]), found.build > running.build else { return nil }
    return found
  }

  /// A restart would lose what is being saved.
  static var hasToWait: Bool { Download.isAnyRunning || VideoDownload.isAnyRunning }

  /// Quits, then opens the new build with the same windows and tabs. Returns only if that can't be done.
  static func restart(_ browsers: [Browser]) {
    guard waiting != nil, !hasToWait, SavedWindow.save(browsers) else { return }
    let helper = Process() // It outlives the app
    helper.executableURL = URL(fileURLWithPath: "/bin/sh")
    helper.arguments = ["-c", #"n=0; while kill -0 "$1" 2>/dev/null && [ $n -lt 150 ]; do sleep 0.1; n=$((n+1)); done; open "$2" || { sleep 1; open "$2"; }"#,
      "sh", String(getpid()), Bundle.main.bundlePath]
    do { try helper.run() } catch {
      _ = SavedWindow.take()
      return
    }
    browsers.flatMap(\.tabs).forEach { $0.dismissSheet() }
    NSApp.terminate(nil)
  }
}

struct SavedTab: Codable {
  var address: URL?
  var title = ""
  var zoom = 1.0
  var state: Data? // WebKit's own: the pages to go back and forward to, and how far down the page was

  @MainActor init(_ tab: Tab) {
    title = tab.page.title ?? ""
    zoom = tab.page.pageZoom
    let url = tab.typed.isEmpty ? tab.page.url : Browser.url(from: tab.typed)
    guard VideoDownload.isWeb(url) || OwnPage(url) != nil else { return }
    address = url
    // Without it for a form that was sent, as that could send it twice, and for a page that didn't arrive yet.
    if tab.typed.isEmpty, tab.request?.httpMethod ?? "GET" == "GET", tab.page.backForwardList.currentItem?.url == url {
      state = tab.page.interactionState as? Data
    }
  }
}

extension SavedTab {
  /// Also of one that hasn't loaded since the app opened.
  @MainActor static func of(_ tab: Tab) -> SavedTab {
    var saved = tab.saved ?? SavedTab(tab)
    if tab.isCleared { saved.state = nil }
    return saved
  }
}

/// The windows, kept in a file from the moment the app quits until it opens again: for an update, and always if someone wants their last tabs back.
struct SavedWindow: Codable {
  var frame: CGRect? // None in full screen
  var isFullScreen = false
  var active = 0
  var tabs: [SavedTab]

  @MainActor init(_ browser: Browser) {
    isFullScreen = browser.window.styleMask.contains(.fullScreen)
    if !isFullScreen { frame = browser.window.frame }
    active = browser.tabs.firstIndex { $0 === browser.active } ?? 0
    tabs = browser.tabs.map(SavedTab.of)
  }

  @MainActor private static var file: URL? { History.shared.folder?.appendingPathComponent("windows.json") }

  /// Without this, the app opens with an empty tab, except after an update.
  @MainActor static var opensLastTabs: Bool {
    get { UserDefaults.standard.bool(forKey: "opensLastTabs") }
    set {
      UserDefaults.standard.set(newValue, forKey: "opensLastTabs")
      if !newValue { forget() }
    }
  }

  @MainActor static func forget() { if let file { try? FileManager.default.removeItem(at: file) } }

  /// The front window comes first.
  @MainActor static func save(_ browsers: [Browser]) -> Bool {
    let order = NSApp.orderedWindows
    let sorted = browsers.map { browser in (browser, order.firstIndex { $0 === browser.window } ?? .max) }.sorted { $0.1 < $1.1 }
    guard let file, let data = try? JSONEncoder().encode(sorted.map { SavedWindow($0.0) }) else { return false }
    PrivateFile.write(data, to: file)
    return (try? Data(contentsOf: file)) == data
  }

  /// Removes the file first, so nothing in it can keep the app from opening twice.
  @MainActor static func take() -> [SavedWindow] {
    guard let file, let data = try? Data(contentsOf: file) else { return [] }
    forget()
    return ((try? JSONDecoder().decode([SavedWindow].self, from: data)) ?? []).filter { !$0.tabs.isEmpty }
  }
}
