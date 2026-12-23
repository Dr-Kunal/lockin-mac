import Foundation

// A small MCP server over stdio. It can start, extend, plan and block. It has no way to stop, shorten or unblock.

let clickLimit = 240    // minutes; anything longer needs a click in the app

struct Failure: Error { let text: String }

func readState() throws -> State {
    guard let d = FileManager.default.contents(atPath: Paths.state), let s = try? JSONDecoder().decode(State.self, from: d) else {
        throw Failure(text: "LockIn's service is not installed or not running.")
    }
    return s
}

func send(_ r: Request, until done: (State) -> Bool) throws -> State {
    let name = "\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString).json"
    do { try JSONEncoder().encode(r).write(to: URL(fileURLWithPath: Paths.inbox + "/" + name), options: .atomic) }
    catch { throw Failure(text: "Could not reach LockIn's service: \(error.localizedDescription)") }
    for _ in 0..<40 {
        usleep(250_000)
        if let s = try? readState(), done(s) { return s }
    }
    throw Failure(text: "LockIn did not confirm the change. Check the app before trying again.")
}

func describe(_ s: State) -> String {
    var out: [String] = []
    if s.active {
        out.append("Session running: \(s.mode == .block ? "Block distractions" : "Deep work"), \(clock(s.remaining)) left.")
    } else { out.append("No session running.") }
    if s.inChallenge { out.append("Challenge running: \(clock(s.challenge)) left. Blocked for the whole challenge: \(s.config.challengeSites.joined(separator: ", ")).") }
    if let w = s.warning { out.append("Warning: \(w)") }
    out.append("Today is \(dayKey(Date())), local time \(Date().formatted(date: .omitted, time: .shortened)).")
    out.append("Blocked during a focus session: \(s.config.sites.joined(separator: ", ")).")
    out.append("Sites open in Deep work: \(s.config.allowed.joined(separator: ", ")).")
    out.append(s.config.plans.isEmpty ? "No focus plans." : "Focus plans:\n" + s.config.plans.map { "- " + describe($0) }.joined(separator: "\n"))
    return out.joined(separator: "\n")
}

func hhmm(_ m: Int) -> String { String(format: "%02d:%02d", m / 60 % 24, m % 60) }
let dayNames = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]

func describe(_ p: Plan) -> String {
    let when = p.date ?? p.days.map { dayNames[$0 - 1] }.joined(separator: " ")
    return "\(p.title.isEmpty ? "Focus" : p.title): \(when), \(hhmm(p.startMinute)) to \(hhmm(p.startMinute + p.durationMinutes)), \(p.mode == .block ? "block" : "deep")\(p.enabled ? "" : " (off)")"
}

func minutes(_ a: [String: Any], _ range: ClosedRange<Int>) throws -> Int {
    guard let m = a["minutes"] as? Int, range.contains(m) else { throw Failure(text: "minutes must be a whole number from \(range.lowerBound) to \(range.upperBound).") }
    return m
}

func mode(_ a: [String: Any]) throws -> Mode {
    switch a["mode"] as? String { case nil, "block": return .block; case "deep": return .allowOnly
    default: throw Failure(text: "mode must be \"block\" or \"deep\".") }
}

func call(_ name: String, _ a: [String: Any]) throws -> String {
    let state = try readState()
    switch name {
    case "status": return describe(state)
    case "start_session":
        let m = try minutes(a, 1...1440), md = try mode(a)
        guard !state.active else { throw Failure(text: "A session is already running with \(clock(state.remaining)) left. Use extend_session to add time.") }
        if m > clickLimit {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            p.arguments = ["lockin://start?minutes=\(m)&mode=\(md == .block ? "block" : "deep")"]
            try p.run()
            return "Not started yet. Sessions over 4 hours need the person's own click, so LockIn is now asking them to confirm \(lengthText(m))."
        }
        return "Started. " + describe(try send(Request(action: .start, minutes: m, mode: md)) { $0.active })
    case "extend_session":
        let m = try minutes(a, 1...clickLimit)
        guard state.active else { throw Failure(text: "No session is running.") }
        guard state.remaining + Double(m) * 60 <= Double(clickLimit) * 60 else { throw Failure(text: "That would leave more than 4 hours on the timer. The person has to add it in the app.") }
        let s = try send(Request(action: .extend, minutes: m)) { $0.remaining > state.remaining + Double(m) * 60 - 30 }
        return "Added \(lengthText(m)). \(clock(s.remaining)) left."
    case "block_sites":
        let raw = a["sites"] as? [String] ?? []
        let sites = raw.compactMap(normalizeDomain)
        guard !sites.isEmpty, sites.count == raw.count else { throw Failure(text: "sites must be a list of domains such as example.com.") }
        _ = try send(Request(action: .block, sites: sites)) { s in sites.allSatisfy(s.config.sites.contains) }
        return "On the blocked list: \(sites.joined(separator: ", "))."
    case "add_plan":
        let m = try minutes(a, 5...720)
        let t = (a["start"] as? String ?? "").split(separator: ":").compactMap { Int($0) }
        guard t.count == 2, (0...23).contains(t[0]), (0...59).contains(t[1]) else { throw Failure(text: "start must be a 24 hour time such as 09:30.") }
        let begin = t[0] * 60 + t[1]
        guard begin + m <= 1440 else { throw Failure(text: "A plan has to end by midnight. Split it in two.") }
        var p = Plan(title: a["title"] as? String ?? "", enabled: m <= clickLimit, days: [], startMinute: begin, durationMinutes: m, mode: try mode(a))
        if let d = a["date"] as? String {
            guard a["days"] == nil, validDay(d), d >= dayKey(Date()) else { throw Failure(text: "date must be today or later as yyyy-MM-dd, without days.") }
            let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
            guard d > dayKey(Date()) || begin + m > now.hour! * 60 + now.minute! else { throw Failure(text: "That time has already passed today.") }
            p.date = d
        } else {
            let names = a["days"] as? [String] ?? []
            p.days = names.compactMap { dayNames.firstIndex(of: String($0.lowercased().prefix(3))).map { $0 + 1 } }
            guard !p.days.isEmpty, p.days.count == names.count else { throw Failure(text: "Give either date (yyyy-MM-dd) or days (such as [\"mon\",\"wed\"]).") }
        }
        _ = try send(Request(action: .plan, plan: p)) { $0.config.plans.contains { $0.id == p.id } }
        return "Planned: \(describe(p))." + (p.enabled ? " It starts by itself and can't be stopped early." : " It is over 4 hours, so it stays off until the person turns it on in the app.")
    default: throw Failure(text: "Unknown tool \(name).")
    }
}

func tool(_ name: String, _ text: String, _ props: [String: Any] = [:], required: [String] = [], readOnly: Bool = false) -> [String: Any] {
    ["name": name, "description": text, "inputSchema": ["type": "object", "properties": props, "required": required],
     "annotations": ["readOnlyHint": readOnly, "destructiveHint": false, "openWorldHint": false]]
}
let modeArg: [String: Any] = ["type": "string", "enum": ["block", "deep"], "description": "block: everything opens except the blocked list. deep: only the work list opens. Default block."]
let tools = [
    tool("status", "Show whether a focus session is running, the time left, the site lists, the focus plans and the local date and time.", readOnly: true),
    tool("start_session", "Start a focus session now. It cannot be stopped early by anyone, so confirm the length and mode with the person first. Over 240 minutes, the app asks them to confirm.",
         ["minutes": ["type": "integer", "minimum": 1, "maximum": 1440], "mode": modeArg], required: ["minutes"]),
    tool("extend_session", "Add time to the running session. Added time cannot be taken back. At most 240 minutes may be left afterwards.",
         ["minutes": ["type": "integer", "minimum": 1, "maximum": 240]], required: ["minutes"]),
    tool("block_sites", "Add websites to the blocked list. Works during a session too. Sites can only be removed by the person, in the app, when no session is running.",
         ["sites": ["type": "array", "items": ["type": "string"], "description": "Domains such as example.com"]], required: ["sites"]),
    tool("add_plan", "Plan a session that starts by itself, once on a date or weekly on chosen days. Call status first for today's date and existing plans. Agree the times with the person before adding. Plans over 240 minutes are saved switched off. Plans can only be deleted in the app.",
         ["title": ["type": "string"], "start": ["type": "string", "description": "24 hour local time, HH:mm"], "minutes": ["type": "integer", "minimum": 5, "maximum": 720],
          "date": ["type": "string", "description": "yyyy-MM-dd for a single day"], "days": ["type": "array", "items": ["type": "string", "enum": dayNames], "description": "For a weekly plan"],
          "mode": modeArg], required: ["start", "minutes"]),
]

func reply(_ id: Any, _ body: [String: Any]) {
    guard let d = try? JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": id].merging(body) { $1 }) else { return }
    FileHandle.standardOutput.write(d + Data("\n".utf8))
}

while let line = readLine() {
    guard let m = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any], let method = m["method"] as? String, let id = m["id"] else { continue }
    let params = m["params"] as? [String: Any] ?? [:]
    switch method {
    case "initialize":
        reply(id, ["result": ["protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18", "capabilities": ["tools": [:] as [String: Any]],
                              "serverInfo": ["name": "lockin", "version": "1.0.0"]]])
    case "ping": reply(id, ["result": [:] as [String: Any]])
    case "tools/list": reply(id, ["result": ["tools": tools]])
    case "tools/call":
        var text = "", failed = false
        do { text = try call(params["name"] as? String ?? "", params["arguments"] as? [String: Any] ?? [:]) }
        catch let f as Failure { text = f.text; failed = true }
        catch { text = error.localizedDescription; failed = true }
        reply(id, ["result": ["content": [["type": "text", "text": text]], "isError": failed]])
    default: reply(id, ["error": ["code": -32601, "message": "Method not found"]])
    }
}
