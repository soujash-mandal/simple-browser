import Foundation

struct Visit: Codable {
  let url: URL
  var title: String { didSet { words = Visit.words(url, title) } }
  var count: Int
  var last: Date
  let short: String // The address as people type it: without https:// or www.
  let start: String // The same in lower case
  let site: String // The first part of that, up to the slash
  private(set) var words: String // What a search looks through

  private enum CodingKeys: CodingKey { case url, title, count, last }

  init(url: URL, title: String, count: Int, last: Date) {
    self.url = url
    self.title = title
    self.count = count
    self.last = last
    short = Visit.shorten(url.absoluteString)
    start = short.lowercased()
    site = String(start.prefix { !"/?#".contains($0) })
    words = Visit.words(url, title)
  }

  init(from decoder: Decoder) throws {
    let saved = try decoder.container(keyedBy: CodingKeys.self)
    self.init(url: try saved.decode(URL.self, forKey: .url), title: try saved.decode(String.self, forKey: .title),
              count: try saved.decode(Int.self, forKey: .count), last: try saved.decode(Date.self, forKey: .last))
  }

  private static func words(_ url: URL, _ title: String) -> String { "\(url.absoluteString) \(title)".lowercased() }

  static func shorten(_ address: String) -> String {
    var text = Substring(address)
    for start in ["https://", "http://", "www."] where text.lowercased().hasPrefix(start) { text = text.dropFirst(start.count) }
    return text.hasSuffix("/") ? String(text.dropLast()) : String(text)
  }
}

/// Files that only this user can read.
enum PrivateFile {
  /// Made for this user only from the start, then put in place in one step.
  static func write(_ data: Data, to file: URL) {
    let files = FileManager.default
    try? files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let new = file.appendingPathExtension("new")
    guard files.createFile(atPath: new.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return }
    if rename(new.path, file.path) != 0 { try? files.removeItem(at: new) }
  }
}

/// The pages that were visited. It is kept in one file on this Mac and never sent anywhere.
@MainActor final class History {
  static var shared = History(file: History.place(in: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]))
  static let changed = Notification.Name("HistoryChanged")
  private static let limit = 10_000

  /// What can be cleared.
  enum Part: CaseIterable {
    case hour, today, all
    var title: String { self == .hour ? "Last Hour" : self == .today ? "Today" : "All" }
    var name: String { self == .hour ? "the last hour" : self == .today ? "today" : "all days" }
    func start(_ now: Date = Date()) -> Date? { self == .hour ? now.addingTimeInterval(-3600) : self == .today ? Calendar.current.startOfDay(for: now) : nil }
  }

  private let file: URL?
  var folder: URL? { file?.deletingLastPathComponent() }
  private var visits: [URL: Visit] = [:] { didSet { sorted = nil } }
  private var sorted: [Visit]?
  private let writer = DispatchQueue(label: "history") // Writes away from the screen's thread
  private var saving = false

  init(file: URL?) {
    self.file = file
    guard let file, let data = try? Data(contentsOf: file) else { return }
    if let saved = try? JSONDecoder().decode([Visit].self, from: data) {
      visits = Dictionary(saved.map { ($0.url, $0) }) { first, _ in first }
    } else {
      // Not readable: keep it aside rather than write over it.
      try? FileManager.default.moveItem(at: file, to: file.deletingLastPathComponent().appendingPathComponent("history-\(Int(Date().timeIntervalSince1970)).json"))
    }
  }

  /// Where the history is kept. The app was called Black Browser before, so what it kept then moves along.
  static func place(in support: URL) -> URL {
    let files = FileManager.default
    let old = support.appendingPathComponent("Black Browser")
    let new = support.appendingPathComponent("Simple Browser")
    let file = new.appendingPathComponent("history.json")
    if !files.fileExists(atPath: new.path) {
      try? files.moveItem(at: old, to: new)
    } else if !files.fileExists(atPath: file.path) {
      try? files.moveItem(at: old.appendingPathComponent("history.json"), to: file)
    }
    // If it could not be moved, carry on with it where it is.
    let left = old.appendingPathComponent("history.json")
    return !files.fileExists(atPath: file.path) && files.fileExists(atPath: left.path) ? left : file
  }

  // MARK: Changes

  func visit(_ url: URL, title: String) {
    guard let url = History.clean(url) else { return }
    let old = visits[url]
    visits[url] = Visit(url: url, title: title.isEmpty ? old?.title ?? "" : title, count: (old?.count ?? 0) + 1, last: Date())
    if visits.count > History.limit, let oldest = recent().last { drop(oldest.url) }
    save()
  }

  func setTitle(_ title: String, for url: URL) {
    guard let url = History.clean(url), let old = visits[url], old.title != title else { return }
    visits[url]?.title = title
    save()
  }

  func remove(_ url: URL) { drop(url); ClosedTabs.forget(url); save() }

  func removeAll() {
    visits = [:]
    SiteIcon.forgetAll()
    save()
    saveNow()
  }

  /// The pages whose last visit was then or later.
  func remove(since start: Date) {
    let gone = visits.values.filter { $0.last >= start }
    visits = visits.filter { $0.value.last < start }
    let left = Set(visits.values.map { SiteIcon.site(of: $0.url.host) })
    Set(gone.map { SiteIcon.site(of: $0.url.host) }).subtracting(left).forEach(SiteIcon.forget)
    save()
    saveNow()
  }

  /// A site's icon goes with its last page.
  private func drop(_ url: URL) {
    visits[url] = nil
    let site = SiteIcon.site(of: url.host)
    if !has(site) { SiteIcon.forget(site) }
  }

  /// Whether a page of the site was visited.
  func has(_ site: String) -> Bool { !site.isEmpty && visits.values.contains { $0.start.hasPrefix(site) && SiteIcon.site(of: $0.url.host) == site } }

  /// Only web pages, and never a name or password that was part of the address.
  private static func clean(_ url: URL) -> URL? {
    guard ["http", "https"].contains(url.scheme), var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
    guard parts.user != nil || parts.password != nil else { return url }
    parts.user = nil
    parts.password = nil
    return parts.url
  }

  private func save() {
    NotificationCenter.default.post(name: History.changed, object: nil)
    guard !saving else { return }
    saving = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.saveNow() }
  }

  /// With `wait`, returns when the file is written, for when the app quits.
  func saveNow(wait: Bool = false) {
    if saving, let file {
      saving = false
      let all = Array(visits.values)
      writer.async { if let data = try? JSONEncoder().encode(all) { PrivateFile.write(data, to: file) } }
    }
    if wait { writer.sync {} }
  }

  // MARK: Questions

  /// How many pages there are.
  var count: Int { visits.count }

  func count(since start: Date) -> Int { visits.values.lazy.filter { $0.last >= start }.count }

  /// How many pages were last visited on each of the latest days, today at the end. Earlier visits to them are not kept.
  func lastVisits(days: Int, until now: Date = Date()) -> [(day: Date, pages: Int)] {
    let calendar = Calendar.current, today = calendar.startOfDay(for: now)
    var all = (0..<days).reversed().map { (day: calendar.date(byAdding: .day, value: -$0, to: today) ?? today, pages: 0) }
    for visit in recent() {
      guard let index = all.lastIndex(where: { $0.day <= visit.last }) else { break }
      all[index].pages += 1
    }
    return all
  }

  /// The latest first.
  func recent() -> [Visit] {
    if let sorted { return sorted }
    let all = ordered(Array(visits.values)) { $0.last.timeIntervalSinceReferenceDate }
    sorted = all
    return all
  }

  /// Pages whose address or title has every word, the latest first.
  func search(_ text: String) -> [Visit] {
    let wanted = text.lowercased().split(separator: " ").map(String.init)
    return recent().filter { visit in wanted.allSatisfy { strstr(visit.words, $0) != nil } } // Much faster than contains
  }

  /// The best pages for what is being typed: first where the site starts with it, then where the site has it, then the rest.
  func suggest(_ text: String, limit: Int = 6) -> [Visit] {
    let text = Visit.shorten(text.trimmingCharacters(in: .whitespaces)).lowercased()
    guard let first = text.split(separator: " ").first else { return [] }
    let now = Date()
    let ranked = ordered(search(text)) { visit in
      (visit.site.hasPrefix(first) || visit.start.hasPrefix(text) ? 200 : visit.site.contains(first) ? 100 : 0) + score(visit, now)
    }
    var seen: Set<String> = [] // One line for a page that was visited with and without www, for example
    return Array(ranked.filter { seen.insert($0.short).inserted }.prefix(limit))
  }

  /// The highest first. Sorting numbers instead of the visits themselves keeps typing quick.
  private func ordered(_ visits: [Visit], by value: (Visit) -> Double) -> [Visit] {
    visits.enumerated().map { ($0, value($1)) }.sorted { $0.1 > $1.1 }.map { visits[$0.0] }
  }

  /// Higher for pages that are visited often and lately.
  private func score(_ visit: Visit, _ now: Date) -> Double {
    log2(Double(visit.count) + 1) + 4 / (1 + now.timeIntervalSince(visit.last) / 86_400)
  }

  /// The rest of a site's address that is being typed.
  func complete(_ typed: String) -> (text: String, url: URL)? {
    let start = Visit.shorten(typed).lowercased()
    guard !start.isEmpty, !typed.hasSuffix("/") else { return nil }
    let now = Date()
    guard let visit = recent().filter({ $0.site.hasPrefix(start) }).max(by: { score($0, now) < score($1, now) }) else { return nil }
    let text = typed + visit.site.dropFirst(start.count)
    let url = typed.contains("://") ? URL(string: text) : URL(string: "/", relativeTo: visit.url)?.absoluteURL
    return url.map { (text, $0) }
  }
}
