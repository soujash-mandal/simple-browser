import WebKit

/// What a page can ask the person: messages, questions, files and a sign-in.
extension Browser {
  /// Shows one sheet at a time, and always calls `done` once: closing the tab or window counts as Cancel.
  private func show(_ alert: NSAlert, for page: WKWebView, done: @escaping @MainActor (Bool) -> Void) {
    showSheet(alert, for: page) { done($0 == .alertFirstButtonReturn) }
  }

  private func showSheet(_ alert: NSAlert, for page: WKWebView, done: @escaping @MainActor (NSApplication.ModalResponse) -> Void) {
    guard let tab = present(page) else { return done(.cancel) }
    tab.sheet = alert.window
    alert.beginSheetModal(for: window) { [weak tab] answer in
      tab?.sheet = nil
      done(answer)
    }
  }

  /// If a site may do something. Nothing if the tab was closed instead.
  func ask(_ question: String, _ text: String, for page: WKWebView, done: @escaping @MainActor (Bool?) -> Void) {
    let alert = NSAlert()
    (alert.messageText, alert.informativeText) = (question, text)
    alert.addButton(withTitle: "Allow").keyEquivalent = "" // Not with Return, as someone may be typing when it comes up
    alert.addButton(withTitle: "Block").keyEquivalent = "\u{1b}"
    showSheet(alert, for: page) { done($0 == .alertFirstButtonReturn ? true : $0 == .alertSecondButtonReturn ? false : nil) }
  }

  /// Brings the page's tab forward, unless the window is closed or already showing a sheet.
  private func present(_ page: WKWebView) -> Tab? {
    guard window.isVisible || window.isMiniaturized, window.attachedSheet == nil, let tab = tabs.first(where: { $0.page === page }) else { return nil }
    if tab !== active { select(tab) }
    return tab
  }

  private func alert(from frame: WKFrameInfo, _ message: String, buttons: [String]) -> NSAlert {
    let origin = frame.securityOrigin
    let alert = NSAlert()
    alert.messageText = origin.host.isEmpty ? "This page says" : "\(origin.host)\(origin.port == 0 ? "" : ":\(origin.port)") says"
    alert.informativeText = String(message.prefix(2000))
    buttons.forEach { alert.addButton(withTitle: $0) }
    return alert
  }

  /// A link that WebKit can't open, such as one for email or a meeting.
  func isForApp(_ url: URL) -> Bool {
    guard let scheme = url.scheme?.lowercased() else { return false }
    return !WKWebView.handlesURLScheme(scheme) && scheme != "webkit-extension"
  }

  /// Opens it in its app. An email link that was clicked opens at once. Anything else asks, as a page can also do it by itself.
  func openApp(for url: URL, from frame: WKFrameInfo, in page: WKWebView) {
    guard let tab = tabs.first(where: { $0.page === page }) else { return }
    tab.chosen = nil
    let finish = { [weak self, weak tab] in // A tab that was opened only for this has nothing to show
      if let self, let tab, tabs.count > 1, page.backForwardList.currentItem == nil { close(tab) }
    }
    guard let app = NSWorkspace.shared.urlForApplication(toOpen: url) else {
      showNote("No app on this Mac opens this link")
      return DispatchQueue.main.async { finish() }
    }
    if url.scheme?.lowercased() == "mailto", tab.press?.link == url {
      tab.press = nil // Once for each click
      NSWorkspace.shared.open(url)
      return DispatchQueue.main.async { finish() }
    }
    let name = FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
    show(alert(from: frame, "Open this link in \(name)?", buttons: ["Open", "Cancel"]), for: page) { opens in
      if opens { NSWorkspace.shared.open(url) }
      DispatchQueue.main.async { finish() }
    }
  }

  func webView(_ page: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void) {
    show(alert(from: frame, message, buttons: ["OK"]), for: page) { _ in completionHandler() }
  }

  func webView(_ page: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void) {
    show(alert(from: frame, message, buttons: ["OK", "Cancel"]), for: page, done: completionHandler)
  }

  func webView(_ page: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (String?) -> Void) {
    let alert = alert(from: frame, prompt, buttons: ["OK", "Cancel"])
    let field = NSTextField(string: defaultText ?? "")
    field.frame.size.width = 260
    alert.accessoryView = field
    alert.window.initialFirstResponder = field
    show(alert, for: page) { completionHandler($0 ? field.stringValue : nil) }
  }

  func webView(_ page: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor ([URL]?) -> Void) {
    guard let tab = present(page) else { return completionHandler(nil) }
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = parameters.allowsMultipleSelection
    panel.canChooseDirectories = parameters.allowsDirectories
    tab.sheet = panel
    panel.beginSheetModal(for: window) { [weak tab] answer in
      tab?.sheet = nil
      completionHandler(answer == .OK ? panel.urls : nil)
    }
  }

  /// A site's own name and password box. Anything else, such as a bad certificate, is left to macOS, which refuses it.
  func webView(_ page: WKWebView, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping @MainActor (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
    let space = challenge.protectionSpace
    guard [NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest].contains(space.authenticationMethod) else {
      return completionHandler(.performDefaultHandling, nil)
    }
    let alert = NSAlert()
    alert.messageText = "Sign in to \(space.host):\(space.port)"
    alert.informativeText = (challenge.previousFailureCount > 0 ? "That name or password was not accepted. " : "")
      + (space.receivesCredentialSecurely ? "" : "Your password will be sent without encryption.")
    ["Sign In", "Cancel"].forEach { alert.addButton(withTitle: $0) }
    let name = NSTextField(), password = NSSecureTextField()
    name.placeholderString = "Name"
    password.placeholderString = "Password"
    name.frame = NSRect(x: 0, y: 32, width: 260, height: 24)
    password.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
    name.nextKeyView = password
    let fields = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 56))
    fields.subviews = [name, password]
    alert.accessoryView = fields
    alert.window.initialFirstResponder = name
    show(alert, for: page) { signIn in
      if signIn { completionHandler(.useCredential, URLCredential(user: name.stringValue, password: password.stringValue, persistence: .forSession)) }
      else { completionHandler(.performDefaultHandling, nil) }
    }
  }
}
