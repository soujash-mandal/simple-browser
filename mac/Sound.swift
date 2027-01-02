import WebKit

/// Tells when a page starts or stops making sound, in any of its frames. Muted videos don't count.
/// WebKit knows this on the Mac but doesn't list it. If it ever goes away, tabs just show no sound icon for pages.
final class PageSound: NSObject {
  private static let key = "_isPlayingAudio"
  private let page: WKWebView
  private let onChange: @MainActor () -> Void
  private let isKnown: Bool

  init(_ page: WKWebView, onChange: @escaping @MainActor () -> Void) {
    self.page = page
    self.onChange = onChange
    isKnown = page.responds(to: Selector((PageSound.key)))
    super.init()
    if isKnown { page.addObserver(self, forKeyPath: PageSound.key, context: nil) }
  }
  deinit { if isKnown { page.removeObserver(self, forKeyPath: PageSound.key) } }

  var isPlaying: Bool { isKnown && page.value(forKey: PageSound.key) as? Bool == true }

  private static let mute = Selector(("_setPageMuted:")), muted = Selector(("_mediaMutedState"))
  var canMute: Bool { page.responds(to: PageSound.mute) && page.responds(to: PageSound.muted) }

  /// The whole page, also after it goes to another one. The camera and microphone have bits of their own in there.
  var isMuted: Bool {
    get { canMute && state & 1 != 0 }
    set {
      guard canMute, newValue != isMuted else { return }
      let set = unsafeBitCast(page.method(for: PageSound.mute), to: (@convention(c) (WKWebView, Selector, UInt) -> Void).self)
      set(page, PageSound.mute, newValue ? state | 1 : state & ~1)
    }
  }
  private var state: UInt { unsafeBitCast(page.method(for: PageSound.muted), to: (@convention(c) (WKWebView, Selector) -> UInt).self)(page, PageSound.muted) }

  override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
    DispatchQueue.main.async { [onChange] in onChange() }
  }
}
