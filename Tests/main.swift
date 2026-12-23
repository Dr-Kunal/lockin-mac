import Foundation
func check(_ ok: Bool, _ m: String) { if !ok { print("FAIL: \(m)"); exit(1) } }

check(normalizeDomain(" https://www.YouTube.com/watch?v=1 ") == "youtube.com", "normalize URL")
for bad in ["", "localhost", "a b.com", "evil.com\n1.2.3.4 bank.com", "*.com", "-a.com", "1.2.3.4"] { check(normalizeDomain(bad) == nil, "reject \(bad)") }

var cur = Config(), want = Config()
cur.sites = ["youtube.com"]; cur.allowed = ["github.com"]; cur.apps = ["a.b"]
want.sites = ["reddit.com"]; want.allowed = ["github.com", "news.com"]; want.apps = []; want.plans = [Plan(id: "new")]; cur.plans = [Plan(id: "old")]
let locked = merge(current: cur, proposed: want, active: true)
check(locked.sites == ["youtube.com", "reddit.com"], "sites only grow")
check(locked.allowed == ["github.com"] && locked.apps == ["a.b"] && locked.plans.map(\.id) == ["old", "new"], "no loosening, plans only grow")
check(merge(current: cur, proposed: want, active: false) == sanitize(want), "free edit when idle")

let original = "127.0.0.1\tlocalhost\n"
let h = renderHosts(original, sites: ["youtube.com"])
check(h.contains("0.0.0.0 m.youtube.com\n") && h.contains(":: youtu.be\n"), "youtube aliases")
check(renderHosts(h, sites: ["youtube.com"]) == h, "hosts idempotent")
check(stripHosts(h) == original, "hosts restored exactly")

var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
let mon = cal.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 10))!
var pl = Plan(startMinute: 540, durationMinutes: 240)
check(dueSeconds(pl, now: mon, last: nil, cal: cal) == 3 * 3600, "joins window late")
check(dueSeconds(pl, now: mon, last: dayKey(mon, cal), cal: cal) == nil, "once a day")
check(dueSeconds(pl, now: mon.addingTimeInterval(-86400), last: nil, cal: cal) == nil, "not on Sunday")
pl.date = "2026-12-21"; pl.days = []
check(dueSeconds(pl, now: mon, last: nil, cal: cal) != nil && dueSeconds(pl, now: mon.addingTimeInterval(86400), last: nil, cal: cal) == nil, "one-off date")
check(validDay("2026-12-31") && !validDay("2026-13-01") && !validDay("2026-02-30"), "dates")
let older = try! JSONDecoder().decode(State.self, from: Data(#"{"config":{"sites":["a.com"],"schedule":{"enabled":true}},"remaining":5}"#.utf8))
check(older.config.sites == ["a.com"] && older.remaining == 5 && !older.config.allowed.isEmpty, "older settings survive")

var base = Config(), mine = Config(), now = Config()
base.sites = ["a.com", "b.com"]; mine.sites = ["b.com", "c.com"]; now.sites = ["a.com", "b.com", "d.com"]
base.plans = [Plan(id: "1"), Plan(id: "2")]; mine.plans = [Plan(id: "1", title: "edited"), Plan(id: "3")]; now.plans = base.plans + [Plan(id: "4")]
let both = rebase(current: now, base: base, proposed: mine)
check(both.sites == ["b.com", "d.com", "c.com"], "site edits made together both survive")
check(both.plans.map(\.id) == ["1", "4", "3"] && both.plans[0].title == "edited", "plan edits made together both survive")

let list = DNSRules(blocked: ["youtube.com", "googlevideo.com"], allowed: nil)
check(list.verdict("rr1---sn-abc.googlevideo.com") == .deny && list.verdict("youtube.com") == .deny, "subdomains denied")
check(list.verdict("notyoutube.com") == .forward && list.verdict("github.com") == .forward, "lookalikes untouched")
check(list.verdict("www.google.co.in") == .strict("forcesafesearch.google.com") && list.verdict("www.bing.com") == .strict("strict.bing.com") && list.verdict("mail.google.com") == .forward, "safe search")
let work = DNSRules(blocked: ["youtube.com"], allowed: ["github.com", "youtube.com"])
check(work.verdict("api.github.com") == .forward && work.verdict("example.com") == .deny && work.verdict("youtube.com") == .deny, "allow-only")
let query: [UInt8] = [0xAB, 0xCD, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, 1, 0x61, 2, 0x63, 0x6F, 0, 0, 1, 0, 1]
check(parseQuestion(query)?.name == "a.co" && parseQuestion(query)?.type == 1, "parse")
for n in 0..<query.count { check(parseQuestion(Array(query[..<n])) == nil, "truncated packet \(n)") }
check(localReply(query, end: 22, deny: true)[3] & 0x0F == 3, "NXDOMAIN")
check(answers(localReply(query, end: 22, deny: false, addresses: [[1, 2, 3, 4], [5, 6, 7, 8]]), from: 22) == [[1, 2, 3, 4], [5, 6, 7, 8]], "answers round trip")
check(Array(addressQuery("a.co", id: 0xABCD)) == query, "query builder")
check(DNSRules(extra: ["bad.example"], allowed: ["bad.example"]).verdict("www.bad.example") == .deny, "bundled list always wins")
check(lengthStops.first == 1 && lengthStops.last == 1440 && lengthStops == Array(Set(lengthStops)).sorted(), "slider stops")
check(lengthText(1) == "1 min" && lengthText(90) == "1 h 30 min" && lengthText(1440) == "1 day", "length text")
check(clock(59) == "0:00:59" && clock(2 * 86400 + 3661) == "2d 1:01:01", "countdown text")
check(canHide("bad.example", Config()), "can hide")
for s in ["github.com", "gist.github.com", "apple.com", "com", "Bad.example", "a.b\nc.d"] { check(!canHide(s, Config()), "must not hide \(s)") }
var ec = EngineConfig()
ec.miniIntervalSec = 10; ec.miniDurationSec = 3; ec.longDurationSec = 6; ec.longEvery = 2; ec.preBreakSec = 2; ec.postponeSec = 5; ec.naturalRestSec = 8; ec.resetAfterIdleSec = 5
func engineRun(_ c: EngineConfig, _ body: (BreakEngine, (Int) -> Void) -> Void) -> [EngineEvent] {
    let g = BreakEngine(config: c); var log: [EngineEvent] = []
    g.onEvent = { log.append($0) }
    body(g) { for _ in 0..<$0 { g.tick(idle: 0, smartPaused: false) } }
    return log
}
check(engineRun(ec) { _, go in go(15); go(18) } == [.preBreakStarted(.mini), .breakStarted(.mini), .breakCompleted(.mini), .preBreakStarted(.long), .breakStarted(.long), .breakCompleted(.long)], "short then long break")
check(engineRun(ec) { g, go in go(12); g.skip() }.last == .breakSkipped(.mini), "skip")
check(engineRun(ec) { g, go in go(12); g.postpone(); go(7) }.suffix(3) == [.breakPostponed(.mini), .preBreakStarted(.mini), .breakStarted(.mini)], "postponed break returns")
ec.strictMini = true
check(engineRun(ec) { g, go in go(12); g.skip(); g.postpone() }.last == .breakStarted(.mini), "no skipping when strict")
check(isTorClient("/Users/x/Library/Application Support/BraveSoftware/Brave-Browser/cldoidikboihgcjfkhdeidbpclkineef/1.0/tor-0.4.9.16-darwin-brave-0"), "Brave's Tor client")
check(isTorClient("/opt/homebrew/bin/tor"), "plain tor")
check(!isTorClient("/Applications/Brave Browser.app/Contents/MacOS/Brave Browser") && !isTorClient("/usr/bin/tort") && !isTorClient("/bin/torch"), "other programs untouched")
var ch = Config(); ch.challengeSites = ["reddit.com"]; ch.challengeApps = ["t.app"]; ch.sites = ["youtube.com"]
var loose = ch; loose.challengeSites = []; loose.challengeApps = []; loose.sites = []
let inCh = merge(current: ch, proposed: loose, active: false, challenge: true)
check(inCh.challengeSites == ["reddit.com"] && inCh.challengeApps == ["t.app"] && inCh.sites == [], "challenge lists only grow, focus list free")
let inFocus = merge(current: ch, proposed: loose, active: true, challenge: false)
check(inFocus.sites == ["youtube.com"] && inFocus.challengeSites == [], "focus list only grows, challenge list free")
var st = State(); st.config = ch
check(st.blockedSites.isEmpty && !st.locked, "nothing blocked when idle")
st.challenge = 60
check(st.blockedSites == ["reddit.com"] && st.blockedApps == ["t.app"] && st.locked, "challenge alone")
st.remaining = 60
check(st.blockedSites == ["youtube.com", "reddit.com"], "both timers together")
st.challenge = 0
check(st.blockedSites == ["youtube.com"], "focus alone")
let oldCfg = try! JSONDecoder().decode(Config.self, from: Data(#"{"sites":["a.com"]}"#.utf8))
check(oldCfg.sites == ["a.com"] && oldCfg.challengeSites.contains("instagram.com") && oldCfg.challengeApps.isEmpty, "older settings get a challenge list")
print("all checks passed")
