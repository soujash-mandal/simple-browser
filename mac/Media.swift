import AppKit
import WebKit

/// Finds the video of a page, and changes its speed or lets it float. The work in the page is done by media.js.
@MainActor enum Media {
  private static let world = WKContentWorld.world(name: "media") // Pages can't see or change what runs in here
  static let speeds = 0.25...3.0

  static let script = WKUserScript(
    source: try! String(contentsOf: Bundle.main.url(forResource: "media", withExtension: "js")!, encoding: .utf8),
    injectionTime: .atDocumentStart, forMainFrameOnly: false, in: world)

  /// Runs in the page itself, where it remembers what the page does for the next key of a keyboard. media.js asks for the same. AdBlocker adds both scripts.
  static let next = WKUserScript(source: #"""
    (() => {
      const { prototype } = globalThis.MediaSession ?? {};
      if (!prototype) return;
      let next = null;
      prototype.setActionHandler = new Proxy(prototype.setActionHandler, {
        apply: (run, self, args) => {
          const result = Reflect.apply(run, self, args);
          if (args[0] === 'nexttrack') {
            next = args[1];
            document.dispatchEvent(new Event('simple-browser-next-changed'));
          }
          return result;
        },
      });
      document.addEventListener('simple-browser-next-ask', (event) => { if (next) event.preventDefault(); });
      document.addEventListener('simple-browser-next', () => next?.({ action: 'nexttrack' }));
    })();
    """#, injectionTime: .atDocumentStart, forMainFrameOnly: false)

  static func prepare(_ configuration: WKWebViewConfiguration) {
    configuration.userContentController.add(MediaHandler(), contentWorld: world, name: "media")
    // On the Mac, WebKit has this setting but doesn't list it. Without it, videos can't float.
    if configuration.preferences.responds(to: Selector(("_setAllowsPictureInPictureMediaPlayback:"))) {
      configuration.preferences.setValue(true, forKey: "allowsPictureInPictureMediaPlayback")
    }
  }

  static func setSpeed(_ speed: Double, in tab: Tab) async -> Bool { await run("setSpeed(\(speed))", in: tab) }
  static func toggleFloat(in tab: Tab) async -> Bool { await run("toggleFloat()", in: tab) }

  /// For the buttons on a tab. Also music, and a video that is small or hidden, as on YouTube Music.
  enum Order: String { case replay, togglePlay, playNext }
  static func run(_ order: Order, in tab: Tab) { if let track = tab.track { tab.page.evaluateJavaScript("\(order.rawValue)()", in: track.frame, in: world) } }

  private static func run(_ script: String, in tab: Tab) async -> Bool { await ask(script, in: tab) { $0 as? Bool } ?? false }

  private static func ask<T: Sendable>(_ script: String, in tab: Tab, _ read: @escaping @MainActor (Any) -> T?) async -> T? {
    guard let video = tab.video else { return nil }
    return await withCheckedContinuation { continuation in
      tab.page.evaluateJavaScript(script, in: video.frame, in: world) { continuation.resume(returning: (try? $0.get()).flatMap(read)) }
    }
  }

  /// The addresses that the page itself loaded its video from, to be asked for in the same way as the page did.
  static func sources(in tab: Tab) async -> [VideoDownload.Candidate] {
    let title = tab.page.title ?? "", top = tab.page.url
    return await ask("getSources()", in: tab) { answer in
      guard let answer = answer as? [String: Any], let urls = answer["urls"] as? [String], let agent = answer["agent"] as? String else { return nil }
      let own = (answer["page"] as? String).flatMap(URL.init), page = VideoDownload.isWeb(own) ? own : top // Some frames have no address
      return urls.compactMap(URL.init).map { VideoDownload.Candidate(address: $0, headers: headers(for: $0, from: page).merging(["User-Agent": agent]) { $1 }, title: title) }
    } ?? []
  }

  /// Another site gets only the site of the page and not its full address, as with everything a page loads.
  private static func headers(for url: URL, from page: URL?) -> [String: String] {
    guard let page, var parts = URLComponents(url: page, resolvingAgainstBaseURL: true), !(page.scheme == "https" && url.scheme == "http") else { return [:] }
    parts.user = nil
    parts.password = nil
    parts.fragment = nil
    if (page.scheme, page.host, page.port) == (url.scheme, url.host, url.port) { return ["Referer": parts.string ?? ""] }
    parts.query = nil
    parts.path = ""
    let origin = parts.string ?? ""
    return ["Referer": origin + "/", "Origin": origin]
  }
}

/// The video of one frame, as media.js last described it.
struct Video {
  let frame: WKFrameInfo
  let area: Double
  let playing, floating: Bool
  var speed: Double
  let heard = Date()
}

/// What a tab can play or pause, in one of its frames.
struct Track {
  let frame: WKFrameInfo
  let playing, hasNext: Bool
  let heard = Date()
}

private final class MediaHandler: NSObject, WKScriptMessageHandler {
  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
    guard let info = message.body as? [String: Any], let id = info["id"] as? String,
          let browser = message.webView?.navigationDelegate as? Browser,
          let tab = browser.tabs.first(where: { $0.page === message.webView }) else { return }
    if let key = info["key"] as? String { return browser.useVideoKey(key, in: tab) }
    if let area = info["area"] as? Double, let playing = info["playing"] as? Bool, let speed = info["speed"] as? Double, let floating = info["floating"] as? Bool {
      let video = Video(frame: message.frameInfo, area: area, playing: playing, floating: floating, speed: speed)
      tab.videos[id] = video
      // A frame that is taken out of its page can't say so. The others tell every 3 seconds.
      DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak tab, weak browser] in
        guard let tab, tab.videos[id]?.heard == video.heard else { return }
        tab.videos[id] = nil
        browser?.showVideoTools()
      }
    } else {
      tab.videos[id] = nil
    }
    if let track = info["track"] as? String {
      tab.tracks[id] = Track(frame: message.frameInfo, playing: track == "playing", hasNext: info["hasNext"] as? Bool == true)
      expire(id, of: tab)
    } else {
      tab.tracks[id] = nil
    }
    browser.showVideoTools()
  }

  /// As above. But a tab behind is silent until something changes, so there it stays.
  private func expire(_ id: String, of tab: Tab) {
    let heard = tab.tracks[id]?.heard
    DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak tab] in
      guard let tab, let heard, tab.tracks[id]?.heard == heard else { return }
      if tab.browser?.active === tab { tab.tracks[id] = nil } else { self.expire(id, of: tab) }
    }
  }
}
