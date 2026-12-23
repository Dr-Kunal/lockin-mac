import Foundation

enum Paths {
    static let support = "/Library/Application Support/LockIn"
    static let state = support + "/state.json"
    static let inbox = support + "/inbox"
}

enum Mode: String, Codable { case block, allowOnly }

/// A session that starts by itself: every week on `days`, or once on `date` (yyyy-MM-dd).
struct Plan: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var title = ""
    var enabled = true
    var days: [Int] = [2, 3, 4, 5, 6]      // Calendar weekday: 1 = Sunday
    var date: String?
    var startMinute = 9 * 60
    var durationMinutes = 2 * 60
    var mode = Mode.block
}

struct Config: Codable, Equatable {
    var sites = ["youtube.com"]     // blocked during a focus session
    /// Blocked for the whole challenge: the long timer, counted in days.
    var challengeSites = [
        "instagram.com", "facebook.com", "twitter.com", "x.com", "reddit.com",
        "tiktok.com", "netflix.com", "primevideo.com", "hotstar.com", "twitch.tv", "hulu.com",
        "dailymotion.com", "pinterest.com", "tumblr.com", "9gag.com", "buzzfeed.com",
    ]
    var allowed = [
        "github.com", "githubusercontent.com", "githubassets.com", "stackoverflow.com", "claude.ai",
        "claude.com", "anthropic.com", "atlassian.net", "atlassian.com", "todoist.com", "google.com",
        "microsoft.com", "microsoftonline.com", "office.com", "sharepoint.com", "live.com", "intuit.com",
    ]
    var apps: [String] = []         // bundle identifiers
    var challengeApps: [String] = []
    var plans: [Plan] = []

    init() {}
    // Missing keys fall back to defaults, so an older settings file is never thrown away.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sites = try c.decodeIfPresent([String].self, forKey: .sites) ?? sites
        allowed = try c.decodeIfPresent([String].self, forKey: .allowed) ?? allowed
        apps = try c.decodeIfPresent([String].self, forKey: .apps) ?? apps
        challengeSites = try c.decodeIfPresent([String].self, forKey: .challengeSites) ?? challengeSites
        challengeApps = try c.decodeIfPresent([String].self, forKey: .challengeApps) ?? challengeApps
        plans = try c.decodeIfPresent([Plan].self, forKey: .plans) ?? plans
    }
}

struct State: Codable {
    var config = Config()
    var remaining: Double = 0
    var mode = Mode.block
    var applied = false
    var savedDNS: [String: [String]] = [:]
    var pfToken: String?
    var lastRun: [String: String] = [:]     // plan id: day it last started
    var warning: String?
    var portal = false                      // waiting for a Wi-Fi login page
    var challenge: Double = 0               // seconds left in the challenge
    var challengeLength: Double = 0         // its full length, start plus everything added
    var active: Bool { remaining > 0 }      // a focus session
    var inChallenge: Bool { challenge > 0 }
    var locked: Bool { active || inChallenge }
    var blockedSites: [String] { unique((active ? config.sites : []) + (inChallenge ? config.challengeSites : [])) }
    var blockedApps: [String] { unique((active ? config.apps : []) + (inChallenge ? config.challengeApps : [])) }

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        config = try c.decodeIfPresent(Config.self, forKey: .config) ?? config
        remaining = try c.decodeIfPresent(Double.self, forKey: .remaining) ?? remaining
        mode = try c.decodeIfPresent(Mode.self, forKey: .mode) ?? mode
        applied = try c.decodeIfPresent(Bool.self, forKey: .applied) ?? applied
        savedDNS = try c.decodeIfPresent([String: [String]].self, forKey: .savedDNS) ?? savedDNS
        pfToken = try c.decodeIfPresent(String.self, forKey: .pfToken)
        lastRun = try c.decodeIfPresent([String: String].self, forKey: .lastRun) ?? lastRun
        warning = try c.decodeIfPresent(String.self, forKey: .warning)
        portal = try c.decodeIfPresent(Bool.self, forKey: .portal) ?? portal
        challenge = try c.decodeIfPresent(Double.self, forKey: .challenge) ?? challenge
        challengeLength = try c.decodeIfPresent(Double.self, forKey: .challengeLength) ?? challengeLength
    }
}

struct Request: Codable {
    enum Action: String, Codable { case start, extend, config, hide, block, plan, challenge }   // challenge: starts one, or adds to it
    var action: Action
    var minutes: Int?
    var mode: Mode?
    var config: Config?
    var base: Config?               // what the sender was looking at when it made its change
    var sites: [String]?            // block: add to the list. hide: blocked for good and never listed
    var plan: Plan?
}

let maxSessionSeconds = 30.0 * 24 * 3600   // a start is at most one day; extensions can add up to this
let maxChallengeDays = 30

/// Slider stops: fine steps for short sessions, coarser ones up to a day.
let lengthStops: [Int] = Array(1...5) + Array(stride(from: 10, through: 60, by: 5))
    + Array(stride(from: 75, through: 240, by: 15)) + Array(stride(from: 270, through: 1440, by: 30))

func lengthText(_ m: Int) -> String {
    if m == 1440 { return "1 day" }
    if m < 60 { return "\(m) min" }
    return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
}

func clock(_ s: Double) -> String {
    let t = Int(s.rounded(.up)), hms = String(format: "%d:%02d:%02d", t / 3600 % 24, t / 60 % 60, t % 60)
    return t >= 86400 ? "\(t / 86400)d " + hms : hms
}

// MARK: validation

/// Accepts "https://www.YouTube.com/watch?v=1" and returns "youtube.com"; nil when it is not a domain.
func normalizeDomain(_ raw: String) -> String? {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if let r = s.range(of: "://") { s = String(s[r.upperBound...]) }
    s = String(s.prefix { !"/?#:".contains($0) })
    if s.hasPrefix("www.") { s.removeFirst(4) }
    let ok = s.range(of: #"\A([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{0,61}[a-z0-9]\z"#, options: .regularExpression)
    return ok != nil && s.count <= 253 ? s : nil
}

func validAppID(_ id: String) -> Bool {
    id.range(of: #"\A[A-Za-z0-9-]+(\.[A-Za-z0-9_-]+)+\z"#, options: .regularExpression) != nil
        && !id.lowercased().hasPrefix("com.apple.") && id != "app.lockin.mac"
}

func unique(_ a: [String]) -> [String] {
    var seen = Set<String>()
    return a.filter { seen.insert($0).inserted }
}

func sanitize(_ c: Config) -> Config {
    var c = c
    c.sites = Array(unique(c.sites.compactMap(normalizeDomain)).prefix(900))
    c.allowed = Array(unique(c.allowed.compactMap(normalizeDomain)).prefix(900))
    c.apps = Array(unique(c.apps.filter(validAppID)).prefix(200))
    c.challengeSites = Array(unique(c.challengeSites.compactMap(normalizeDomain)).prefix(900))
    c.challengeApps = Array(unique(c.challengeApps.filter(validAppID)).prefix(200))
    var ids = Set<String>()
    c.plans = Array(c.plans.filter { !$0.id.isEmpty && $0.id.count <= 64 && ids.insert($0.id).inserted }.prefix(100)).map { p in
        var p = p
        p.title = String(p.title.prefix(80))
        p.days = Array(Set(p.days.filter { (1...7).contains($0) })).sorted()
        if let d = p.date, !validDay(d) { p.date = nil; p.enabled = false }
        p.startMinute = min(max(p.startMinute, 0), 1439)
        p.durationMinutes = min(max(p.durationMinutes, 1), 1440 - p.startMinute)
        return p
    }
    return c
}

/// Applies only what the sender changed, so two edits made at the same moment both survive.
func rebase(current: Config, base: Config, proposed: Config) -> Config {
    func lists(_ now: [String], _ old: [String], _ new: [String]) -> [String] {
        now.filter { !old.contains($0) || new.contains($0) } + new.filter { !old.contains($0) && !now.contains($0) }
    }
    var out = current
    out.sites = lists(current.sites, base.sites, proposed.sites)
    out.allowed = lists(current.allowed, base.allowed, proposed.allowed)
    out.apps = lists(current.apps, base.apps, proposed.apps)
    out.challengeSites = lists(current.challengeSites, base.challengeSites, proposed.challengeSites)
    out.challengeApps = lists(current.challengeApps, base.challengeApps, proposed.challengeApps)
    let old = Dictionary(base.plans.map { ($0.id, $0) }) { a, _ in a }, new = Dictionary(proposed.plans.map { ($0.id, $0) }) { a, _ in a }
    out.plans = current.plans.compactMap { p in
        guard let was = old[p.id] else { return p }
        guard let want = new[p.id] else { return nil }
        return want == was ? p : want
    } + proposed.plans.filter { n in old[n.id] == nil && !current.plans.contains { $0.id == n.id } }
    return out
}

/// While a timer runs, changes to its lists may only make it stricter.
func merge(current: Config, proposed: Config, active: Bool, challenge: Bool = false) -> Config {
    var out = sanitize(proposed)
    if active {
        out.sites = unique(current.sites + out.sites)
        out.apps = unique(current.apps + out.apps)
        out.allowed = current.allowed.filter(out.allowed.contains)
        out.plans = current.plans + out.plans.filter { n in !current.plans.contains { $0.id == n.id } }
    }
    if challenge {
        out.challengeSites = unique(current.challengeSites + out.challengeSites)
        out.challengeApps = unique(current.challengeApps + out.challengeApps)
    }
    return sanitize(out)
}

// MARK: schedule

func dayKey(_ date: Date, _ cal: Calendar = .current) -> String {
    let c = cal.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
}

func validDay(_ s: String) -> Bool {
    guard s.range(of: #"\A\d{4}-\d{2}-\d{2}\z"#, options: .regularExpression) != nil else { return false }
    let n = s.split(separator: "-").compactMap { Int($0) }
    return DateComponents(calendar: Calendar(identifier: .gregorian), year: n[0], month: n[1], day: n[2]).isValidDate
}

/// Seconds left in the plan's window today, if it should start now.
func dueSeconds(_ p: Plan, now: Date, last: String?, cal: Calendar = .current) -> Double? {
    let today = dayKey(now, cal)
    guard p.enabled, last != today else { return nil }
    guard p.date.map({ $0 == today }) ?? p.days.contains(cal.component(.weekday, from: now)) else { return nil }
    let c = cal.dateComponents([.hour, .minute, .second], from: now)
    let sec = c.hour! * 3600 + c.minute! * 60 + c.second!
    let start = p.startMinute * 60, end = start + p.durationMinutes * 60
    return sec >= start && sec < end ? Double(end - sec) : nil
}

// MARK: rendered rules

private let related: [String: [String]] = [
    "youtube.com": ["youtu.be", "youtube-nocookie.com", "m.youtube.com", "music.youtube.com", "youtubei.googleapis.com",
                    "youtube.googleapis.com", "ytimg.com", "i.ytimg.com", "s.ytimg.com", "googlevideo.com"],
    "instagram.com": ["i.instagram.com", "graph.instagram.com", "cdninstagram.com"],
    "facebook.com": ["m.facebook.com", "web.facebook.com", "fb.com", "fb.watch"],
    "twitter.com": ["x.com", "mobile.twitter.com", "api.twitter.com", "t.co"],
    "x.com": ["twitter.com", "api.x.com", "mobile.x.com", "t.co"],
    "reddit.com": ["old.reddit.com", "new.reddit.com", "m.reddit.com", "redd.it", "v.redd.it", "i.redd.it"],
    "tiktok.com": ["m.tiktok.com", "vm.tiktok.com"],
    "twitch.tv": ["m.twitch.tv", "gql.twitch.tv"],
]

func expandedSites(_ sites: [String]) -> [String] { unique(sites.flatMap { [$0] + (related[$0] ?? []) }) }

let hostsBegin = "# BEGIN LOCKIN", hostsEnd = "# END LOCKIN"

func stripHosts(_ text: String) -> String {
    var out: [String] = [], inside = false
    for l in text.components(separatedBy: "\n") {
        if l == hostsBegin { inside = true; continue }
        if l == hostsEnd { inside = false; continue }
        if !inside { out.append(l) }
    }
    return out.joined(separator: "\n")
}

func renderHosts(_ original: String, sites: [String]) -> String {
    var base = stripHosts(original)
    if !base.hasSuffix("\n") { base += "\n" }
    let names = unique(expandedSites(sites).flatMap { [$0, "www." + $0] } + ["mask.icloud.com", "mask-h2.icloud.com"])
    return base + ([hostsBegin] + names.flatMap { ["0.0.0.0 " + $0, ":: " + $0] } + [hostsEnd]).joined(separator: "\n") + "\n"
}

/// A private block is permanent, so it must not cut off a work site or something macOS needs.
func canHide(_ site: String, _ c: Config) -> Bool {
    guard normalizeDomain(site) == site else { return false }
    return !(c.allowed + essentials).contains { $0 == site || $0.hasSuffix("." + site) || site.hasSuffix("." + $0) }
}

let familyDNS = ["1.1.1.3", "1.0.0.3"]

/// `portalDNS` is only passed while a Wi-Fi login page is in the way.
func renderPF(portalDNS: [String] = []) -> String {
    portalDNS.map { "pass out quick proto { tcp udp } from any to \($0) port 53\n" }.joined() + """
    pass quick on lo0 all
    pass out quick proto { tcp udp } from any to { 1.1.1.3 1.0.0.3 2606:4700:4700::1113 2606:4700:4700::1003 } port 53
    block return out quick proto { tcp udp } from any to any port { 53 853 }
    block return out quick proto { tcp udp } from any to { 1.1.1.1 1.0.0.1 1.1.1.2 1.0.0.2 8.8.8.8 8.8.4.4 9.9.9.9 149.112.112.112 208.67.222.222 208.67.220.220 94.140.14.14 94.140.15.15 2606:4700:4700::1111 2606:4700:4700::1001 2001:4860:4860::8888 2001:4860:4860::8844 2620:fe::fe } port 443

    """
}

/// Needed by macOS itself and by the usual work sites' pages, so Deep work mode keeps them reachable.
let essentials = [
    "apple.com", "icloud.com", "icloud-content.com", "mzstatic.com", "cdn-apple.com", "gstatic.com", "googleapis.com",
    "googleusercontent.com", "msauth.net", "msftauth.net", "office.net", "office365.com", "sharepointonline.com",
    "live.net", "azureedge.net", "vscode-cdn.net", "visualstudio.com", "github.io", "sstatic.net", "atl-paas.net",
    "doist.com", "intuitcdn.net", "cloudflare.com", "jsdelivr.net", "claudeusercontent.com", "docker.com", "docker.io", "npmjs.org",
]

/// Tor clients carry their own way out to the internet, so they don't run during a session.
func isTorClient(_ path: String) -> Bool {
    let name = (path as NSString).lastPathComponent
    return name == "tor" || (name.hasPrefix("tor-") && name.contains("-brave"))
}
