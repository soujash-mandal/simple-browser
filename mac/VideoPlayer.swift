import AVKit
import AppKit

/// Where each video was stopped, to go on from there.
@MainActor enum VideoPlaces {
  private static let key = "videoPlaces"
  private static var all: [String: [Double]] { // The seconds, and which part of the video that is
    get { UserDefaults.standard.dictionary(forKey: key) as? [String: [Double]] ?? [:] }
    set { UserDefaults.standard.set(newValue, forKey: key) }
  }
  private static func name(_ video: SavedVideo) -> String { video.site + "/" + video.file.lastPathComponent }

  static func seconds(of video: SavedVideo) -> Double? { all[name(video)]?.first }
  static func part(of video: SavedVideo) -> Double { all[name(video)]?.last ?? 0 }

  /// Not for the first 10 seconds or the last 5%. Those start again.
  static func save(_ seconds: Double, of length: Double, for video: SavedVideo) {
    guard length > 0 else { return }
    var new = all.filter { FileManager.default.fileExists(atPath: VideoLibrary.folder.appendingPathComponent($0.key).path) }
    new[name(video)] = seconds < 10 || seconds > length * 0.95 ? nil : [seconds, seconds / length]
    if new != all { all = new }
  }

  /// For the same video in another quality.
  static func move(from old: SavedVideo, to new: SavedVideo) { if let place = all[name(old)] { all[name(new)] = place } }

  static func clear() {
    all = [:]
    VideoLibrary.tellChanged()
  }
}

/// The page of one saved video. The video is in a view of its own, which can move to a window that fills the screen.
final class VideoPlayerPage: BarView {
  let video: SavedVideo
  private let screen: VideoScreen
  private(set) var full: FullScreen? // While the video fills the screen
  var onBack: () -> Void = {}
  var onFront: () -> Void = {} // When the floating video goes back to its tab
  var onSound: () -> Void = {} { didSet { screen.onSound = onSound } } // When it may have started or stopped
  var target: NSView { full == nil ? screen : self } // What gets the keys
  var hasSound: Bool { screen.hasSound }
  var isMuted: Bool { screen.isMuted }
  func mute() { screen.mute() }

  init(_ video: SavedVideo) {
    self.video = video
    screen = VideoScreen(video)
    super.init(.black)
    appearance = Style.night // In both themes
    screen.onBack = { [weak self] in self?.goBack() }
    screen.onFull = { [weak self] in self?.toggleFull() }
    screen.onFront = { [weak self] in self?.onFront() }
    addSubview(screen)
  }
  required init?(coder: NSCoder) { fatalError() }

  func start() { screen.start() }
  func stop() {
    leaveFull()
    screen.stop()
  }

  override var mouseDownCanMoveWindow: Bool { false }
  override func keyDown(with event: NSEvent) { if !screen.pressed(event) { super.keyDown(with: event) } }
  override func cancelOperation(_ sender: Any?) { goBack() }
  private func goBack() { if full == nil { onBack() } else { leaveFull() } }

  private func toggleFull() { if full == nil { enterFull() } else { leaveFull() } }

  /// In a window of our own, as the browser's may be in full screen already.
  private func enterFull() {
    guard let window, let place = window.screen ?? .main, screen.player != nil, !video.isSound else { return }
    let full = FullScreen(place, hidesMenuBar: !window.styleMask.contains(.fullScreen))
    full.onLeave = { [weak self] in self?.leaveFull() }
    self.full = full
    screen.isFull = true
    screen.frame = NSRect(origin: .zero, size: place.frame.size)
    screen.autoresizingMask = [.width, .height]
    full.contentView?.addSubview(screen) // The same player, so the video just goes on
    full.makeKeyAndOrderFront(nil)
    full.makeFirstResponder(screen)
  }

  private func leaveFull() {
    guard let full else { return }
    self.full = nil
    let hadKeys = full.isKeyWindow
    screen.isFull = false
    screen.autoresizingMask = []
    addSubview(screen)
    needsLayout = true
    full.end()
    if hadKeys { window?.makeKey() }
    if !isHiddenOrHasHiddenAncestor { window?.makeFirstResponder(screen) }
  }

  override func viewDidHide() { super.viewDidHide(); leaveFull() } // Another tab came to the front

  override func layout() {
    super.layout()
    if full == nil { screen.frame = bounds }
  }
}

/// A video with its controls over it. They go away while it plays and the mouse rests.
final class VideoScreen: BarView, AVPictureInPictureControllerDelegate {
  private static let side: CGFloat = 20 // From the edges to the line, and to the outer icons
  private static let speeds = Array(stride(from: 0.5, through: Media.speeds.upperBound, by: 0.25))
  private static var speed = 1.0 // Stays for the next videos

  private let video: SavedVideo
  private let picture = PictureView()
  private let over = BarView() // Everything that fades
  private let top = Shade(fromTop: true), bottom = Shade(fromTop: false)
  private let name: NSTextField, about: NSTextField
  let time = NSTextField(labelWithString: "")
  private let message = NSTextField(wrappingLabelWithString: "")
  private let note = NSImageView()
  let preview = SeekPreview()
  private(set) var pictures: SeekPictures?
  private var pointed: Double? // The part of the line that the preview is for
  let line = PlayerLine("Position"), volume = PlayerLine("Volume")
  private var back, play, less, more, sound, speed, float, whole: PanelButton!

  private var watching: [NSKeyValueObservation] = []
  private var repairing: Task<Void, Never>?
  private var clock: Any?
  private var floating: AVPictureInPictureController?
  private var goal: Double? // Where a jump goes, until the video is there
  private var isJumping = false
  private var savedAt = 0.0
  private var click: DispatchWorkItem?
  private var rest: Timer?
  private var mouse: NSPoint?
  private var isMenuOpen = false
  private var volumeIsOpen = false
  private(set) var isShowing = true // The controls

  var onBack: () -> Void = {}
  var onFull: () -> Void = {}
  var onFront: () -> Void = {}
  var onSound: () -> Void = {}
  private(set) var player: AVPlayer?
  var isFull = false { didSet { showState(); show() } }

  init(_ video: SavedVideo) {
    self.video = video
    name = NSTextField(labelWithString: video.title)
    about = NSTextField(labelWithString: [video.site, video.quality].filter { !$0.isEmpty }.joined(separator: " · "))
    super.init(.black)
    appearance = Style.night // Also on its way to the other window
    func button(_ symbol: String, _ label: String, _ size: CGFloat, _ run: @escaping (VideoScreen) -> Void) -> PanelButton {
      let button = PanelButton(symbol, label, size: size) { [weak self] in
        guard let self else { return }
        // After a click, the keys go to the video again and not to the button
        if NSApp.currentEvent?.type == .leftMouseUp { window?.makeFirstResponder(self) }
        run(self)
        show()
      }
      button.contentTintColor = .white
      return button
    }
    back = button("chevron.left", "Back (Esc)", 16) { $0.onBack() }
    play = button("pause.fill", "Pause (Space)", 17) { $0.toggle() }
    less = button("gobackward.10", "Back 10 Seconds (J)", 16) { $0.jump(-10) }
    more = button("goforward.10", "Forward 10 Seconds (L)", 16) { $0.jump(10) }
    sound = button("speaker.wave.2.fill", "Mute (M)", 14) { $0.mute() }
    speed = button("", "Speed", 13) { $0.chooseSpeed() }
    speed.imagePosition = .noImage
    float = button("pip.enter", "Float on Top (Option+P)", 13) { $0.toggleFloat() }
    whole = button("arrow.up.left.and.arrow.down.right", "Full Screen (F)", 14) { $0.onFull() }
    name.font = .systemFont(ofSize: 15, weight: .semibold)
    name.textColor = .white
    about.font = .systemFont(ofSize: 12)
    about.textColor = NSColor(white: 0.82, alpha: 1)
    for label in [name, about] { label.lineBreakMode = .byTruncatingTail }
    time.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
    time.textColor = .white
    message.alignment = .center
    message.textColor = NSColor(white: 0.82, alpha: 1)
    message.isHidden = true
    note.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 88, weight: .regular))
    note.contentTintColor = Style.dim
    note.isHidden = !video.isSound
    [float, whole].forEach { $0.isHidden = video.isSound }
    volume.isHidden = true
    for view in [top, bottom, back, name, about, line, play, less, more, sound, volume, time, speed, float, whole, preview] as [NSView] { over.addSubview(view) }
    [picture, note, message, over].forEach(addSubview)

    line.onMove = { [weak self] part in
      guard let self else { return }
      seek(part * length)
      showPreview(part)
      show()
    }
    line.onStep = { [weak self] in self?.jump($0 * 5) }
    volume.onMove = { [weak self] in self?.setVolume($0) }
    volume.onStep = { [weak self] in self?.changeVolume($0 * 0.1) }
    for slider in [line, volume] { slider.onEnd = { [weak self] in self?.showPreview(nil); self?.show() } }
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInActiveApp, .inVisibleRect], owner: self))
    showState()
  }
  required init?(coder: NSCoder) { fatalError() }

  // MARK: Playing

  private var length: Double { player?.currentItem.map(\.duration.seconds).flatMap { $0.isFinite ? $0 : nil } ?? 0 }
  private var now: Double { goal ?? player.map { max(0, $0.currentTime().seconds) } ?? 0 }
  private var isPaused: Bool { player == nil || player?.timeControlStatus == .paused }
  private var isAtEnd: Bool { length > 0 && now >= length - 0.05 }

  var hasSound: Bool {
    guard let player, player.timeControlStatus == .playing, !player.isMuted, player.volume > 0 else { return false }
    return player.currentItem?.tracks.contains { $0.assetTrack?.mediaType == .audio } == true
  }

  func start() {
    guard VideoRepair.isNeeded(for: video.file) else { return begin() }
    message.stringValue = "Correcting the length of this video…"
    message.isHidden = false
    repairing = Task { [weak self] in
      guard let video = self?.video else { return }
      await VideoRepair.repair(video)
      guard let self, !Task.isCancelled else { return }
      message.isHidden = true
      begin()
    }
  }

  private func begin() {
    VideoLibrary.prepareFormats
    let asset = AVURLAsset(url: video.file), item = AVPlayerItem(asset: asset)
    if let place = VideoPlaces.seconds(of: video) { item.seek(to: CMTime(seconds: place, preferredTimescale: 600), completionHandler: nil) }
    let player = AVPlayer(playerItem: item)
    player.volume = UserDefaults.standard.object(forKey: "videoVolume") as? Float ?? 1
    player.defaultRate = Float(VideoScreen.speed)
    self.player = player
    picture.video.player = player
    let changed: @Sendable () -> Void = { [weak self] in DispatchQueue.main.async { self?.changed() } }
    watching = [
      player.observe(\.timeControlStatus) { _, _ in changed() },
      player.observe(\.isMuted) { _, _ in changed() },
      player.observe(\.volume) { _, _ in changed() },
      item.observe(\.status) { _, _ in changed() },
    ]
    clock = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 5), queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.showTime() }
    }
    if !video.isSound, AVPictureInPictureController.isPictureInPictureSupported() {
      floating = AVPictureInPictureController(playerLayer: picture.video)
      floating?.delegate = self
    }
    player.play()
    show()
    Task { [weak self] in
      let plays = await VideoScreen.canPlay(asset)
      guard let self, self.player === player else { return }
      if plays { return await makePictures(asset) }
      if video.isSound, (try? await asset.load(.isPlayable)) == true { return }
      stop()
      for view in [picture, note, bottom, line, play, less, more, sound, volume, time, speed, float, whole] as [NSView] { view.isHidden = true }
      message.stringValue = "This Mac can't play this format here. Download the video again in the quality marked “Best for Mac”, or open the file in another app."
      message.isHidden = false
    }
  }

  private static func canPlay(_ asset: AVURLAsset) async -> Bool {
    guard (try? await asset.load(.isPlayable)) == true, let tracks = try? await asset.loadTracks(withMediaType: .video) else { return false }
    for track in tracks where (try? await track.load(.isDecodable)) != true { return false } // Else only the sound would play
    return true
  }

  private func makePictures(_ asset: AVURLAsset) async {
    guard !video.isSound, let length = try? await asset.load(.duration).seconds, length.isFinite, length > 0, player?.currentItem?.asset === asset else { return }
    pictures = SeekPictures(asset, length: length)
    pictures?.onNew = { [weak self] in if let self, let pointed { showPreview(pointed) } }
  }

  func stop() {
    repairing?.cancel()
    save()
    pictures?.stop()
    pictures = nil
    click?.cancel()
    rest?.invalidate()
    if let clock { player?.removeTimeObserver(clock) }
    clock = nil
    watching = []
    floating?.delegate = nil
    floating?.stopPictureInPicture()
    floating = nil
    player?.pause()
    picture.video.player = nil
    player = nil
    goal = nil
    show()
  }

  private func save() {
    savedAt = now
    VideoPlaces.save(now, of: length, for: video)
  }

  private func changed() {
    guard player != nil else { return } // Told after it stopped
    showState()
    if isPaused { save(); show() }
    onSound()
  }

  func toggle() {
    guard let player else { return }
    if !isPaused { return player.pause() }
    if isAtEnd { seek(0) }
    player.play()
    show()
  }

  private func jump(_ seconds: Double) { seek(now + seconds) }

  /// The video follows as fast as it can, and always ends at the last place that was asked for.
  private func seek(_ seconds: Double) {
    guard length > 0 else { return }
    goal = min(length, max(0, seconds))
    showTime()
    follow()
  }

  private func follow() {
    guard !isJumping, let goal, let player else { return }
    isJumping = true
    player.seek(to: CMTime(seconds: goal, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
      DispatchQueue.main.async {
        guard let self else { return }
        self.isJumping = false
        if self.goal == goal { self.goal = nil; self.showTime() } else { self.follow() }
      }
    }
  }

  var isMuted: Bool { player?.isMuted == true }
  func mute() { player?.isMuted.toggle() }
  private func setVolume(_ new: Double) {
    guard let player else { return }
    player.volume = Float(min(1, max(0, new)))
    player.isMuted = false
    UserDefaults.standard.set(player.volume, forKey: "videoVolume")
    showState()
  }
  private func changeVolume(_ step: Double) {
    guard let player else { return }
    openVolume(true) // To see it
    setVolume((((player.isMuted ? 0 : Double(player.volume)) + step) * 10).rounded() / 10)
  }

  private func setSpeed(_ new: Double) {
    VideoScreen.speed = min(VideoScreen.speeds.last!, max(VideoScreen.speeds[0], new))
    player?.defaultRate = Float(VideoScreen.speed)
    if !isPaused { player?.rate = Float(VideoScreen.speed) }
    showState()
  }

  private static func text(_ speed: Double) -> String { speed.formatted(.number.precision(.fractionLength(0...2))) + "×" }

  func speedMenu() -> NSMenu {
    let menu = NSMenu()
    menu.appearance = Style.night
    for speed in VideoScreen.speeds.reversed() {
      let item = NSMenuItem(title: VideoScreen.text(speed), action: #selector(pickSpeed), keyEquivalent: "")
      item.target = self
      item.representedObject = speed
      item.state = speed == VideoScreen.speed ? .on : .off
      menu.addItem(item)
    }
    return menu
  }
  @objc private func pickSpeed(_ item: NSMenuItem) { if let speed = item.representedObject as? Double { setSpeed(speed) } }
  private func chooseSpeed() {
    let menu = speedMenu()
    isMenuOpen = true
    menu.popUp(positioning: nil, at: NSPoint(x: speed.bounds.midX - menu.size.width / 2, y: -menu.size.height - Style.gap), in: speed) // Returns when it closes
    isMenuOpen = false
  }

  // MARK: Floating

  private func toggleFloat() {
    guard let floating else { return }
    if floating.isPictureInPictureActive { return floating.stopPictureInPicture() }
    if isFull { onFull() }
    if floating.isPictureInPicturePossible { floating.startPictureInPicture() }
  }

  func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
    message.stringValue = "This video floats on top."
    message.isHidden = false
    show()
  }
  func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) { message.isHidden = true; show() }
  func pictureInPictureController(_ controller: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) {
    onFront()
    done(true)
  }

  // MARK: What the controls show

  private func showState() {
    func set(_ button: PanelButton, _ symbol: String, _ label: String, _ size: CGFloat) {
      button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?.withSymbolConfiguration(.init(pointSize: size, weight: .medium))
      button.toolTip = label
      button.setAccessibilityLabel(label)
    }
    let isMuted = player?.isMuted == true || player?.volume == 0
    set(play, isPaused ? "play.fill" : "pause.fill", isPaused ? "Play (Space)" : "Pause (Space)", 17)
    set(sound, isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", player?.isMuted == true ? "Unmute (M)" : "Mute (M)", 14)
    set(whole, isFull ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", isFull ? "Leave Full Screen (F)" : "Full Screen (F)", 15)
    volume.value = isMuted ? 0 : Double(player?.volume ?? 1)
    volume.text = "\(Int((volume.value * 100).rounded()))%"
    let text = VideoScreen.text(VideoScreen.speed)
    speed.attributedTitle = NSAttributedString(string: text, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white])
    speed.setAccessibilityLabel("Speed \(text)")
    needsLayout = true
    showTime()
  }

  private func showTime() {
    let length = length, now = now
    line.value = length > 0 ? now / length : 0
    let text = VideoLibrary.clock(now), whole = VideoLibrary.clock(length.rounded())
    line.text = "\(text) of \(whole)"
    time.stringValue = bounds.width < 420 || length == 0 ? text : "\(text) / \(whole)"
    if time.frame.width < time.intrinsicContentSize.width { needsLayout = true }
    if abs(now - savedAt) > 5, goal == nil, player?.currentItem?.status == .readyToPlay { save() } // The app may end at any time
  }

  private func showPreview(_ part: Double?) {
    pointed = length > 0 ? part : nil
    guard let pointed else { preview.isHidden = true; pictures?.forget(); return }
    let image = pictures?.picture(at: pointed * length), bottom = line.frame.minY - 2, side = VideoScreen.side
    var size = pictures?.ratio.map { SeekPreview.size($0, in: bounds.width) }
    if let high = size?.height, bottom - high - 30 < about.frame.maxY || image == nil && pictures?.all.isEmpty == false { size = nil } // No room, or no picture
    preview.show(VideoLibrary.clock(pointed * length), image, size: size, at: line.frame.minX + PlayerLine.inset + pointed * (line.frame.width - 2 * PlayerLine.inset),
                 bottom: bottom, sides: side...max(side, bounds.width - side))
  }

  private func openVolume(_ open: Bool) {
    guard open != volumeIsOpen else { return }
    volumeIsOpen = open
    needsLayout = true // Not animated: another layout on the way could leave the line without a width
    volume.isHidden = !open
    volume.alphaValue = 0
    if open { animate { self.volume.animator().alphaValue = 1 } }
  }

  private func animate(_ change: () -> Void) {
    NSAnimationContext.runAnimationGroup { context in
      context.duration = ReloadButton.reduceMotion ? 0 : 0.2
      context.allowsImplicitAnimation = !ReloadButton.reduceMotion
      change()
    }
  }

  /// Shows the controls, and hides them after a while.
  private func show() {
    setShowing(true)
    rest?.invalidate()
    rest = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.hide() } }
  }

  private func hide() {
    let isUsed = isMenuOpen || line.isDragging || volume.isDragging || mouse.map(isOverControls) == true || (window?.firstResponder as? NSView)?.isDescendant(of: over) == true
    guard !isPaused, !isUsed, !video.isSound, message.isHidden else { return }
    setShowing(false)
    openVolume(false)
    if isFull { NSCursor.setHiddenUntilMouseMoves(true) }
  }

  private func setShowing(_ new: Bool) {
    guard new != isShowing else { return }
    isShowing = new
    animate { over.animator().alphaValue = new ? 1 : 0 }
  }

  private func isOverControls(_ point: NSPoint) -> Bool { bounds.contains(point) && (point.y > line.frame.minY || back.frame.contains(point)) }

  // MARK: Mouse and keys

  override var mouseDownCanMoveWindow: Bool { false }
  override var acceptsFirstResponder: Bool { true }

  /// Only the buttons and lines get clicks of their own.
  override func hitTest(_ point: NSPoint) -> NSView? {
    var hit = super.hitTest(point)
    guard hit != nil else { return nil }
    while isShowing, let view = hit, view !== self { if view is PanelButton || view is PlayerLine { return view }; hit = view.superview }
    return self
  }

  override func mouseMoved(with event: NSEvent) { moved(to: convert(event.locationInWindow, from: nil)) }
  override func mouseEntered(with event: NSEvent) { moved(to: convert(event.locationInWindow, from: nil)) }
  override func mouseExited(with event: NSEvent) { moved(to: nil) }

  func moved(to point: NSPoint?) {
    mouse = point
    show()
    guard !line.isDragging, !volume.isDragging else { return }
    showPreview(point.flatMap { line.frame.contains($0) ? line.part(at: $0.x - line.frame.minX) : nil })
    openVolume(point.map { sound.frame.union(volumeIsOpen ? volume.frame : sound.frame).insetBy(dx: -4, dy: -4).contains($0) } ?? false)
  }

  /// The first click waits a moment, so a double-click doesn't pause the video on its way.
  override func mouseDown(with event: NSEvent) {
    window?.makeFirstResponder(self)
    guard player != nil else { return }
    if event.clickCount == 2 {
      if click == nil { toggle() } // It was a slow one. Undo it.
      click?.cancel()
      click = nil
      onFull()
    } else if event.clickCount == 1 {
      let work = DispatchWorkItem { [weak self] in self?.click = nil; self?.toggle() }
      click = work
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }
  }

  override func menu(for event: NSEvent) -> NSMenu? {
    let menu = NSMenu()
    menu.appearance = Style.night
    menu.items = [NSMenuItem(title: "Show in Finder", action: #selector(showFile), keyEquivalent: ""), NSMenuItem(title: "Move to Trash", action: #selector(trashFile), keyEquivalent: "")]
    for item in menu.items { item.target = self }
    return menu
  }
  @objc private func showFile() { VideoLibrary.showInFinder(video) }
  @objc private func trashFile() { VideoLibrary.moveToTrash(video) }

  override func keyDown(with event: NSEvent) { if !pressed(event) { super.keyDown(with: event) } }
  override func cancelOperation(_ sender: Any?) { onBack() }

  func pressed(_ event: NSEvent) -> Bool {
    guard event.modifierFlags.isDisjoint(with: [.command, .control]) else { return false }
    if event.keyCode == 53 { onBack(); return true }
    guard player != nil else { return false }
    let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
    if event.modifierFlags.contains(.option) { // The same as for the videos of pages
      switch event.keyCode {
      case 47: setSpeed(VideoScreen.speed + 0.25)
      case 43: setSpeed(VideoScreen.speed - 0.25)
      case 29: setSpeed(1)
      case 35: if !event.isARepeat { toggleFloat() }
      default: return false
      }
    } else {
      switch event.keyCode {
      case 123: jump(-5)
      case 124: jump(5)
      case 125: changeVolume(-0.1)
      case 126: changeVolume(0.1)
      default:
        if let tenth = Int(key), key.count == 1 { seek(Double(tenth) / 10 * length); break }
        guard [" ", "k", "j", "l", "m", "f"].contains(key) else { return false }
        if key == "j" || key == "l" { jump(key == "j" ? -10 : 10); break }
        if event.isARepeat { break }
        if key == "m" { mute() } else if key == "f" { onFull() } else { toggle() }
      }
    }
    show()
    return true
  }

  // MARK: Layout

  override func layout() {
    super.layout()
    let width = bounds.width, height = bounds.height, side = VideoScreen.side, size = Style.control
    picture.frame = bounds
    over.frame = bounds
    note.frame = NSRect(x: 0, y: (height - 120) / 2, width: width, height: 120)
    message.frame = NSRect(x: (width - min(420, width - 32)) / 2, y: height / 2 - 30, width: min(420, max(0, width - 32)), height: 60)
    top.frame = NSRect(x: 0, y: 0, width: width, height: 132)
    bottom.frame = NSRect(x: 0, y: height - 176, width: width, height: 176)

    // The icons are smaller than their buttons, so those start further out to line up with the line.
    back.frame.origin = NSPoint(x: side - 9, y: 19)
    let left = back.frame.maxX + 6, titles = max(0, width - side - left)
    name.frame = NSRect(x: left, y: 14, width: titles, height: name.intrinsicContentSize.height)
    about.frame = NSRect(x: left, y: name.frame.maxY + 1, width: titles, height: about.intrinsicContentSize.height)

    let row = height - 14 - size
    line.frame = NSRect(x: side - PlayerLine.inset, y: row - 24, width: max(0, width - 2 * (side - PlayerLine.inset)), height: 20)
    if message.isHidden { for button in [less!, more!] { button.isHidden = width < 520 } }
    var x = side - 7
    for button in [play!, less!, more!, sound!] where !button.isHidden { button.frame.origin = NSPoint(x: x, y: row); x += size + Style.gap }
    volume.frame = NSRect(x: x - 6, y: row + (size - 20) / 2, width: 84, height: 20)
    if volumeIsOpen { x += 84 }
    let text = time.intrinsicContentSize
    time.frame = NSRect(x: x, y: row + (size - text.height) / 2, width: ceil(text.width) + 8, height: text.height)
    x = width - side + 7
    for button in [whole!, float!] where !button.isHidden { x -= size; button.frame.origin = NSPoint(x: x, y: row); x -= Style.gap }
    let wide = ceil(speed.attributedTitle.size().width) + 14
    speed.frame = NSRect(x: x - wide, y: row, width: wide, height: size)
    showTime()
  }
}

/// Only the picture, without controls.
private final class PictureView: NSView {
  let video = AVPlayerLayer()
  init() {
    super.init(frame: .zero)
    wantsLayer = true
  }
  required init?(coder: NSCoder) { fatalError() }
  override func makeBackingLayer() -> CALayer { video }
}

/// Darkens the video behind the controls, so they can be read on any picture.
private final class Shade: NSView {
  private let shade = CAGradientLayer()
  init(fromTop: Bool) {
    super.init(frame: .zero)
    shade.colors = [0.82, 0.74, 0.6, 0.42, 0.24, 0.1, 0.03, 0].map { NSColor(white: 0, alpha: $0).cgColor } // Ends softly, without an edge
    shade.startPoint = CGPoint(x: 0.5, y: fromTop ? 1 : 0)
    shade.endPoint = CGPoint(x: 0.5, y: fromTop ? 0 : 1)
    wantsLayer = true
  }
  required init?(coder: NSCoder) { fatalError() }
  override func makeBackingLayer() -> CALayer { shade }
}

/// A line to drag along, for the place in the video and for the volume.
final class PlayerLine: NSView {
  static let inset: CGFloat = 7 // Room for the knob at both ends
  var value = 0.0 { didSet { if value != oldValue { needsDisplay = true } } }
  var text = "" // The value, for VoiceOver
  private(set) var isDragging = false
  var onMove: (Double) -> Void = { _ in }
  var onEnd: () -> Void = {}
  var onStep: (Double) -> Void = { _ in }

  init(_ label: String) {
    super.init(frame: .zero)
    setAccessibilityElement(true)
    setAccessibilityRole(.slider)
    setAccessibilityLabel(label)
  }
  required init?(coder: NSCoder) { fatalError() }

  func part(at x: CGFloat) -> Double { min(1, max(0, (x - PlayerLine.inset) / max(1, bounds.width - 2 * PlayerLine.inset))) }

  override func draw(_ dirtyRect: NSRect) {
    let room = bounds.width - 2 * PlayerLine.inset
    guard room > 0 else { return }
    let all = NSRect(x: PlayerLine.inset, y: bounds.midY - 2.5, width: room, height: 5), x = all.minX + room * min(1, max(0, value))
    NSColor(white: 1, alpha: 0.25).setFill()
    NSBezierPath(roundedRect: all, xRadius: 2.5, yRadius: 2.5).fill()
    Style.accent.setFill()
    if x > all.minX { NSBezierPath(roundedRect: NSRect(x: all.minX, y: all.minY, width: max(5, x - all.minX), height: 5), xRadius: 2.5, yRadius: 2.5).fill() }
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: x - 6.5, y: bounds.midY - 6.5, width: 13, height: 13)).fill()
  }

  override var mouseDownCanMoveWindow: Bool { false }
  override func mouseDown(with event: NSEvent) { isDragging = true; move(event) }
  override func mouseDragged(with event: NSEvent) { move(event) }
  override func mouseUp(with event: NSEvent) { isDragging = false; onEnd() }
  private func move(_ event: NSEvent) { onMove(part(at: convert(event.locationInWindow, from: nil).x)) }

  override func accessibilityValue() -> Any? { text }
  override func accessibilityPerformIncrement() -> Bool { onStep(1); return true }
  override func accessibilityPerformDecrement() -> Bool { onStep(-1); return true }
}

/// A black window over everything on one screen, also over a browser window that is in full screen itself.
final class FullScreen: NSWindow {
  private let before = NSApp.presentationOptions
  private let hidesMenuBar: Bool
  var onLeave: () -> Void = {}

  init(_ place: NSScreen, hidesMenuBar: Bool) {
    self.hidesMenuBar = hidesMenuBar
    super.init(contentRect: place.frame, styleMask: .borderless, backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    backgroundColor = .black
    appearance = Style.night
    collectionBehavior = .fullScreenAuxiliary
    level = .mainMenu + 1
    animationBehavior = .none
    contentView = BarView(.black)
    if hidesMenuBar { NSApp.presentationOptions = [.hideDock, .hideMenuBar] }
    NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(leave), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(leave), name: NSApplication.didChangeScreenParametersNotification, object: nil)
  }

  @objc private func leave() { onLeave() }

  override var canBecomeKey: Bool { true }

  /// Another window or app is in use now, unless it is a list that the player opened.
  override func resignKey() {
    super.resignKey()
    DispatchQueue.main.async { [weak self] in
      if let self, !isKeyWindow, NSApp.keyWindow?.parent !== self { onLeave() }
    }
  }

  func end() {
    if hidesMenuBar { NSApp.presentationOptions = before }
    orderOut(nil)
  }
}
