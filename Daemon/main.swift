import Darwin
import Foundation

// Browsers that may use their own encrypted DNS are closed during a session.
let otherBrowsers: Set<String> = [
    "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly", "org.torproject.torbrowser",
    "com.microsoft.edgemac", "company.thebrowser.Browser", "company.thebrowser.dia", "com.operasoftware.Opera",
    "com.operasoftware.OperaGX", "com.vivaldi.Vivaldi", "com.duckduckgo.macos.browser", "com.kagi.kagimacOS",
    "app.zen-browser.zen", "org.chromium.Chromium", "com.google.Chrome.canary", "com.google.Chrome.beta",
    "com.google.Chrome.dev", "com.brave.Browser.beta", "com.brave.Browser.nightly", "com.apple.SafariTechnologyPreview",
]

func log(_ s: String) { FileHandle.standardError.write(Data("\(Date()) \(s)\n".utf8)) }

@discardableResult
func run(_ path: String, _ args: [String]) -> (code: Int32, out: String) {
    let p = Process(), pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    p.standardOutput = pipe
    p.standardError = pipe
    do { try p.run() } catch { log("cannot run \(path): \(error)"); return (-1, "") }
    let d = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: d, as: UTF8.self))
}

// Keeps counting through sleep and ignores changes to the system clock.
func uptime() -> Double { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9 }

// MARK: state

var state = State()
if let d = FileManager.default.contents(atPath: Paths.state) {
    do { state = try JSONDecoder().decode(State.self, from: d) } catch { log("state unreadable: \(error)") }
}

func write(_ data: Data, to path: String) {
    do {
        try data.write(to: URL(fileURLWithPath: path), options: .atomic)
        chmod(path, 0o644)
    } catch { log("write \(path) failed: \(error)") }
}

func save() {
    if let d = try? JSONEncoder().encode(state) { write(d, to: Paths.state) }
}

// MARK: enforcement

func flushDNS() {
    run("/usr/bin/dscacheutil", ["-flushcache"])
    run("/usr/bin/killall", ["-HUP", "mDNSResponder"])
}

/// Restarts only the browsers' network process, so pages already open lose their live connections.
func dropBrowserConnections() {
    run("/usr/bin/pkill", ["-f", "(Google Chrome|Brave Browser) Helper.*network\\.mojom\\.NetworkService"])
    run("/usr/bin/pkill", ["-f", "com.apple.WebKit.Networking"])
}

func services() -> [String] {
    run("/usr/sbin/networksetup", ["-listallnetworkservices"]).out.split(separator: "\n").dropFirst()
        .map { $0.hasPrefix("*") ? String($0.dropFirst()) : String($0) }
}

func dns(of service: String) -> [String]? {
    let r = run("/usr/sbin/networksetup", ["-getdnsservers", service])
    guard r.code == 0 else { return nil }
    return r.out.split(whereSeparator: \.isWhitespace).map(String.init).filter { s in
        var a = in_addr(), b = in6_addr()
        return inet_pton(AF_INET, s, &a) == 1 || inet_pton(AF_INET6, s, &b) == 1
    }
}

// Sites added privately. Only the service can read this file.
let hiddenPath = Paths.support + "/private.txt"
var hidden = (FileManager.default.contents(atPath: hiddenPath).map { String(decoding: $0, as: UTF8.self) } ?? "")
    .split(separator: "\n").map(String.init)

func hide(_ sites: [String]) {
    let new = Set(sites.prefix(50)).filter { canHide($0, state.config) && !hidden.contains($0) }
    guard !new.isEmpty, hidden.count < 5000 else { return }
    let all = hidden + new
    let fd = open(hiddenPath + ".new", O_WRONLY | O_CREAT | O_TRUNC, 0o600)
    guard fd >= 0 else { log("cannot save private sites"); return }
    do {
        let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try h.write(contentsOf: Data(all.joined(separator: "\n").utf8))
        try h.synchronize()
    } catch { log("cannot save private sites"); return }
    guard rename(hiddenPath + ".new", hiddenPath) == 0 else { log("cannot save private sites"); return }
    hidden = all
    state.config.sites.removeAll(where: new.contains)     // still blocked, no longer listed
    save()
}

let portal = PortalWatch()

/// The current network's own DNS server, as handed out by its router.
func networkDNS() -> [String] {
    let route = run("/sbin/route", ["-n", "get", "default"]).out
    guard let line = route.split(separator: "\n").first(where: { $0.contains("interface:") }),
          let name = line.split(separator: ":").last?.trimmingCharacters(in: .whitespaces) else { return [] }
    return run("/usr/sbin/ipconfig", ["getoption", name, "domain_name_server"]).out.split(whereSeparator: \.isWhitespace)
        .map(String.init).filter { s in var a = in_addr(); return inet_pton(AF_INET, s, &a) == 1 }
}
var portalDNS: [String] = []

func checkPortal() {
    portal.wanted = state.locked
    state.portal = portal.missing
    portalDNS = state.portal ? networkDNS() : []
}

var proxy: DNSProxy?
let extraList = Set((FileManager.default.contents(atPath: Paths.support + "/extra.txt").map { String(decoding: $0, as: UTF8.self) } ?? "")
    .split(separator: "\n").filter { !$0.hasPrefix("#") }.map(String.init))

func enforceDNS() {
    if proxy == nil { proxy = DNSProxy(port: 53, upstreams: familyDNS) }
    state.warning = proxy == nil ? "The DNS filter could not start, so this session is weaker than it should be." : nil
    if proxy == nil { log("cannot listen on port 53") }
    if extraList.isEmpty { state.warning = "A filter list is missing. Install LockIn again."; log("extra.txt missing") }
    proxy?.rules = DNSRules(blocked: Set(expandedSites(state.blockedSites + hidden) + ["mask.icloud.com", "mask-h2.icloud.com", "use-application-dns.net",
                                                                               "duckduckgo.com"]),     // its strict mode cannot be enforced
                            extra: extraList,
                            allowed: state.active && state.mode == .allowOnly && !state.portal ? Set(state.config.allowed + essentials) : nil,
                            fallback: portalDNS)
    let target = proxy == nil ? familyDNS : ["127.0.0.1"]
    for s in services() {
        guard let now = dns(of: s), now != target else { continue }
        if state.savedDNS[s] == nil { state.savedDNS[s] = now; save() }
        run("/usr/sbin/networksetup", ["-setdnsservers", s] + target)
        flushDNS()
    }
}

func enforceHosts() {
    guard let d = FileManager.default.contents(atPath: "/etc/hosts") else { log("no /etc/hosts"); return }
    let old = String(decoding: d, as: UTF8.self), new = renderHosts(old, sites: state.blockedSites)
    if old != new { write(Data(new.utf8), to: "/private/etc/hosts"); flushDNS() }
}

let anchor = "com.apple/lockin"   // the stock pf.conf already evaluates com.apple/*

func enforcePF() {
    let f = Paths.support + "/pf.rules"
    let rules = Data(renderPF(portalDNS: portalDNS).utf8)
    if FileManager.default.contents(atPath: f) != rules { write(rules, to: f) }
    let r = run("/sbin/pfctl", ["-a", anchor, "-f", f])
    if r.code != 0 { log("pf load failed: \(r.out)") }
    if !run("/sbin/pfctl", ["-s", "info"]).out.contains("Status: Enabled") || state.pfToken == nil {
        let out = run("/sbin/pfctl", ["-E"]).out
        if let l = out.split(separator: "\n").first(where: { $0.contains("Token") }) {
            state.pfToken = l.split(separator: ":").last.map { $0.trimmingCharacters(in: .whitespaces) }
        }
    }
}

func enforceApps() {
    let blocked = Set(state.blockedApps).union(otherBrowsers)
    var pids = [pid_t](repeating: 0, count: 8192)
    let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
    var ids: [String: String] = [:]
    for pid in pids.prefix(max(n, 0)) where pid > 1 {
        var buf = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { continue }
        let path = String(cString: buf)
        if isTorClient(path) { kill(pid, SIGKILL); continue }
        guard let r = path.range(of: ".app/Contents/") else { continue }
        let contents = String(path[..<r.upperBound])
        if ids[contents] == nil {
            ids[contents] = NSDictionary(contentsOfFile: contents + "Info.plist")?["CFBundleIdentifier"] as? String ?? ""
        }
        if blocked.contains(ids[contents]!) { kill(pid, SIGTERM) }
    }
}

func enforce() {
    let first = !state.applied
    checkPortal()
    if first { state.applied = true; save() }
    enforceHosts()
    enforceDNS()
    enforcePF()
    if first { dropBrowserConnections() }
}

func release() {
    let live = services()
    for (s, servers) in state.savedDNS {
        guard live.contains(s) else { state.savedDNS[s] = nil; continue }
        let r = run("/usr/sbin/networksetup", ["-setdnsservers", s] + (servers.isEmpty ? ["Empty"] : servers))
        if r.code == 0 { state.savedDNS[s] = nil } else { log("DNS restore failed for \(s): \(r.out)") }
    }
    if let d = FileManager.default.contents(atPath: "/etc/hosts") {
        let old = String(decoding: d, as: UTF8.self), new = stripHosts(old)
        if old != new { write(Data(new.utf8), to: "/private/etc/hosts") }
    }
    run("/sbin/pfctl", ["-a", anchor, "-F", "all"])
    if let t = state.pfToken { run("/sbin/pfctl", ["-X", t]) }
    flushDNS()
    state.warning = nil
    state.portal = false
    portal.wanted = false
    state.pfToken = nil
    state.applied = !state.savedDNS.isEmpty   // retried on the next pass if DNS is not back yet
    save()
    log("session ended")
}

// MARK: requests

func begin(seconds: Double, mode: Mode) {
    state.remaining = min(seconds, maxSessionSeconds)
    state.mode = mode
    log("session started: \(Int(state.remaining))s \(mode.rawValue)")
    save()
    enforce()
}

func handle(_ r: Request) {
    switch r.action {
    case .start:
        guard !state.active, state.inChallenge || !state.applied, let m = r.minutes, (1...1440).contains(m) else { return }
        begin(seconds: Double(m) * 60, mode: r.mode ?? .block)
    case .extend:
        guard state.active, let m = r.minutes, (1...1440).contains(m) else { return }
        state.remaining = max(state.remaining, min(state.remaining + Double(m) * 60, maxSessionSeconds))
        save()
    case .challenge:
        guard let m = r.minutes, (1...maxChallengeDays * 1440).contains(m) else { return }
        let cap = Double(maxChallengeDays) * 86400
        if state.inChallenge {
            let added = min(state.challenge + Double(m) * 60, cap) - state.challenge
            guard added > 0 else { return }
            state.challenge += added
            state.challengeLength += added
            save()
        } else {
            guard state.active || !state.applied else { return }
            state.challenge = min(Double(m) * 60, cap)
            state.challengeLength = state.challenge
            log("challenge started: \(Int(state.challenge))s")
            save()
            enforce()
        }
    case .block:
        var c = state.config
        c.sites += r.sites ?? []
        handle(Request(action: .config, config: c))
    case .plan:
        guard let p = r.plan, !state.config.plans.contains(where: { $0.id == p.id }) else { return }
        // One-off plans from past days are done with.
        state.config.plans.removeAll { $0.date.map { $0 < dayKey(Date()) } ?? false }
        var c = state.config
        c.plans.append(p)
        state.config = sanitize(c)
        save()
    case .hide:
        hide(r.sites ?? [])
        if state.locked { enforce(); dropBrowserConnections() }
    case .config:
        guard var c = r.config else { return }
        if let b = r.base { c = rebase(current: state.config, base: b, proposed: c) }
        state.config = merge(current: state.config, proposed: c, active: state.active, challenge: state.inChallenge)
        save()
        if state.locked { enforce(); dropBrowserConnections() }
    }
}

func readInbox() {
    let names = ((try? FileManager.default.contentsOfDirectory(atPath: Paths.inbox)) ?? []).filter { $0.hasSuffix(".json") }.sorted()
    for name in names {
        let path = Paths.inbox + "/" + name
        defer { unlink(path) }
        // The folder is user-writable and we are root: regular, small files only, never through a link.
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { continue }
        let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var st = stat()
        guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_size < 1_000_000,
              let d = try? h.readToEnd(), let r = try? JSONDecoder().decode(Request.self, from: d) else { log("bad request ignored"); continue }
        handle(r)
    }
}

// MARK: loop

guard getuid() == 0 else { log("must run as root"); exit(1) }
if !FileManager.default.fileExists(atPath: Paths.state) { save() }
var last = uptime(), tick = 0
while true {
    autoreleasepool {
        let now = uptime(), wasLocked = state.locked
        state.remaining = max(0, state.remaining - (now - last))
        state.challenge = max(0, state.challenge - (now - last))
        last = now
        if state.locked {
            if tick % 2 == 0 { enforceApps() }
            if tick % 5 == 0 { enforce(); save() }
        } else if wasLocked || (state.applied && tick % 5 == 0) {
            release()
        }
        readInbox()
        let today = Date()
        for p in state.config.plans {
            guard let s = dueSeconds(p, now: today, last: state.lastRun[p.id]) else { continue }
            state.lastRun[p.id] = dayKey(today)
            if state.active { state.remaining = max(state.remaining, s); save() }
            else { begin(seconds: s, mode: p.mode) }
        }
        tick += 1
    }
    sleep(1)
}
