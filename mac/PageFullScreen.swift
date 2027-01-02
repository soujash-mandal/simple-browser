import WebKit

/// Lets a page's video fill the screen in place, as our own player does. WebKit gives it a desktop (Space) of its own, and macOS slides over to that.
/// This is about WebKit's own window, so if a later macOS does it another way, the video just goes full screen with the slide again.
@MainActor enum PageFullScreen {
  private static var grounds: [NSWindow: NSWindow] = [:] // Black, behind each video: WebKit leaves out the strip beside the camera
  private static var leaving: (window: NSWindow, page: WKWebView, picture: Any)? // On its way back to its tab, with the page as it looked before
  private static var covers: [NSWindow: NSView] = [:] // That picture, until WebKit has drawn the page again
  private static var before: NSApplication.PresentationOptions?

  static let setUp: Void = {
    let enter = NSSelectorFromString("enterFullScreenMode:"), exit = NSSelectorFromString("exitFullScreenMode:"), out = #selector(NSWindow.orderOut(_:))
    let behave = #selector(setter: NSWindow.collectionBehavior)
    guard let kind = NSClassFromString("WebCoreFullScreenWindow") as? NSWindow.Type, kind.instancesRespond(to: enter), kind.instancesRespond(to: exit),
      let old = class_getMethodImplementation(kind, out), let oldBehave = class_getMethodImplementation(kind, behave) else { return }
    // From the start: if the browser's window is in full screen, macOS gives this one a desktop as soon as it shows, and that stays behind, empty and black
    let stay: @convention(block) (NSWindow, UInt) -> Void = { window, asked in
      let behavior = NSWindow.CollectionBehavior(rawValue: asked).subtracting(.fullScreenPrimary).union(.fullScreenAuxiliary)
      unsafeBitCast(oldBehave, to: (@convention(c) (NSWindow, Selector, UInt) -> Void).self)(window, behave, behavior.rawValue)
    }
    class_replaceMethod(kind, behave, imp_implementationWithBlock(stay), "v@:Q")
    typealias Act = @convention(block) (NSWindow, Any?) -> Void
    let set = { (name: Selector, act: @escaping Act) in _ = class_replaceMethod(kind, name, imp_implementationWithBlock(act), "v@:@") }
    set(enter) { window, _ in
      fill(window)
      DispatchQueue.main.async { window.delegate?.windowDidEnterFullScreen?(Notification(name: NSWindow.didEnterFullScreenNotification, object: window)) }
    }
    set(exit) { window, _ in
      if let page = page(in: window.contentView), let picture = picture(for: window) { leaving = (window, page, picture) }
      DispatchQueue.main.async { window.delegate?.windowDidExitFullScreen?(Notification(name: NSWindow.didExitFullScreenNotification, object: window)) }
    }
    set(out) { window, sender in // Also when the tab is closed or its page crashes
      leave(window)
      unsafeBitCast(old, to: (@convention(c) (NSWindow, Selector, Any?) -> Void).self)(window, out, sender)
    }
  }()

  private static func fill(_ window: NSWindow) {
    guard grounds[window] == nil, let place = window.screen ?? .main else { return }
    let ground = NSWindow(contentRect: place.frame, styleMask: .borderless, backing: .buffered, defer: false)
    ground.isReleasedWhenClosed = false
    ground.backgroundColor = .black
    for part in [ground, window] {
      part.collectionBehavior = .fullScreenAuxiliary // The browser's window may be in full screen itself
      part.animationBehavior = .none
    }
    grounds[window] = ground
    let frame = window.frame
    window.styleMask.formIntersection(.fullScreen) // Or it has a title bar and round corners. macOS can add that one itself, and taking it away crashes the app.
    window.setFrame(frame, display: true)
    ground.order(.below, relativeTo: window.windowNumber)
    if before == nil, !NSApp.currentSystemPresentationOptions.contains(.fullScreen) {
      before = NSApp.presentationOptions
      NSApp.presentationOptions = [.hideDock, .hideMenuBar] // Only while this app is in front
    }
  }

  /// WebKit would leave the black up until the page is drawn again, which takes a while on a busy page.
  static func moved(_ page: WKWebView) {
    guard let (window, leaver, picture) = leaving, leaver === page, let home = page.window, home !== window else { return }
    leaving = nil
    let cover = NSView(frame: page.bounds)
    cover.wantsLayer = true
    cover.layer?.contents = picture
    page.addSubview(cover) // So it goes with its tab
    window.orderOut(nil)
    covers[window] = cover // WebKit orders the window out itself when it is done
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak cover] in cover?.removeFromSuperview() } // If it never is
  }

  private static func page(in view: NSView?) -> WKWebView? {
    view as? WKWebView ?? view?.subviews.lazy.compactMap { page(in: $0) }.first
  }

  /// The one that WebKit shows in the tab while the video fills the screen.
  private static func picture(for window: NSWindow) -> Any? {
    let name = NSSelectorFromString("webViewPlaceholder")
    guard let controller = window.windowController, controller.responds(to: name) else { return nil }
    return (controller.perform(name)?.takeUnretainedValue() as? NSView)?.layer?.contents
  }

  /// Before its tab closes, or the window stays on the screen without the page.
  static func close(_ page: WKWebView) {
    if let window = page.window, grounds[window] != nil { window.orderOut(nil) }
  }

  private static func leave(_ window: NSWindow) {
    if leaving?.window === window { leaving = nil }
    covers.removeValue(forKey: window)?.removeFromSuperview()
    grounds.removeValue(forKey: window)?.orderOut(nil) // The window stays without a title bar, for the next time
    if grounds.isEmpty, let options = before {
      NSApp.presentationOptions = options
      before = nil
    }
  }
}
