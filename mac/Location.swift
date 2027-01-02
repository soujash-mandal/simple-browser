import CoreLocation
import WebKit

/// Gives pages where this Mac is. On a Mac, WebKit asks if a page may know, but leaves finding the place to the app.
/// It takes that through functions that are not public. Without them, pages are told no.
@MainActor final class Location: NSObject, @preconcurrency CLLocationManagerDelegate {
  static let shared = Location()

  private typealias Manager = UnsafeRawPointer
  private typealias Call = @convention(c) (Manager, UnsafeRawPointer?) -> Void
  /// The same layout as WKGeolocationProviderV0.
  private struct Provider { var version: Int32 = 0; var info: UnsafeRawPointer?; var start, stop: Call }

  private struct WebKitCalls {
    let manager: @convention(c) (UnsafeRawPointer) -> Manager?
    let provide: @convention(c) (Manager, UnsafeRawPointer?) -> Void
    let position: @convention(c) (Double, Double, Double, Double) -> UnsafeRawPointer?
    let found: @convention(c) (Manager, UnsafeRawPointer?) -> Void
    let failed: @convention(c) (Manager) -> Void
    let release: @convention(c) (UnsafeRawPointer) -> Void

    init?() {
      let all = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
      func find<T>(_ name: String, _ type: T.Type) -> T? { dlsym(all, name).map { unsafeBitCast($0, to: type) } }
      guard let manager = find("WKContextGetGeolocationManager", type(of: manager)), let provide = find("WKGeolocationManagerSetProvider", type(of: provide)),
        let position = find("WKGeolocationPositionCreate", type(of: position)), let found = find("WKGeolocationManagerProviderDidChangePosition", type(of: found)),
        let failed = find("WKGeolocationManagerProviderDidFailToDeterminePosition", type(of: failed)), let release = find("WKRelease", type(of: release)) else { return nil }
      (self.manager, self.provide, self.position, self.found, self.failed, self.release) = (manager, provide, position, found, failed, release)
    }
  }

  private let calls = WebKitCalls()
  private let mac = CLLocationManager()
  private var ready: Set<Manager> = [], active: Set<Manager> = [] // One for each pool of pages, and tabs don't all share one
  private var pools: [NSObject] = [] // Kept, so that no address of an old one is used again
  private var waiting: [(Bool) -> Void] = [] // Until someone answers macOS

  override private init() {
    super.init()
    mac.delegate = self
  }

  /// Turned off for the app in System Settings, or for the whole Mac.
  var isRefused: Bool { [.denied, .restricted].contains(mac.authorizationStatus) }

  /// Asks macOS too, the first time. Then says if the page can get a place.
  func prepare(for page: WKWebView, done: @escaping (Bool) -> Void) {
    guard let calls, let pool = page.configuration.value(forKey: "processPool") as? NSObject, let manager = calls.manager(Unmanaged.passUnretained(pool).toOpaque()) else { return done(false) }
    if ready.insert(manager).inserted {
      pools.append(pool)
      var provider = Provider(start: { manager, _ in MainActor.assumeIsolated { Location.shared.start(manager) } }, stop: { manager, _ in MainActor.assumeIsolated { Location.shared.stop(manager) } })
      calls.provide(manager, &provider) // It makes a copy
    }
    guard mac.authorizationStatus == .notDetermined else { return done(!isRefused) }
    waiting.append(done)
    mac.requestWhenInUseAuthorization()
  }

  private func start(_ manager: Manager) { active.insert(manager); mac.startUpdatingLocation() }
  private func stop(_ manager: Manager) {
    active.remove(manager)
    if active.isEmpty { mac.stopUpdatingLocation() }
  }

  func locationManagerDidChangeAuthorization(_ mac: CLLocationManager) {
    guard mac.authorizationStatus != .notDetermined else { return } // It also says so at first
    let all = waiting
    waiting = []
    all.forEach { $0(!isRefused) }
  }

  func locationManager(_ mac: CLLocationManager, didUpdateLocations places: [CLLocation]) {
    guard let calls, let place = places.last, let position = calls.position(place.timestamp.timeIntervalSince1970, place.coordinate.latitude, place.coordinate.longitude, place.horizontalAccuracy) else { return }
    active.forEach { calls.found($0, position) }
    calls.release(position)
  }

  func locationManager(_ mac: CLLocationManager, didFailWithError error: any Error) {
    if (error as? CLError)?.code == .locationUnknown { return } // It keeps trying
    if let calls { active.forEach(calls.failed) }
  }
}
