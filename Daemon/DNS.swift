import Darwin
import Foundation

enum Verdict: Equatable { case forward, deny, strict(String) }

/// Search engines that publish an address where strict search is always on.
func strictHost(_ name: String) -> String? {
    switch name {
    case "bing.com", "www.bing.com": return "strict.bing.com"
    case "search.brave.com": return "forcesafe.search.brave.com"
    default:
        let google = name.range(of: #"^www\.google\.[a-z]{2,3}(\.[a-z]{2})?$"#, options: .regularExpression) != nil
        return google ? "forcesafesearch.google.com" : nil
    }
}

/// What to do with a lookup during a session. Blocked names win over allowed ones; subdomains always count.
struct DNSRules {
    var blocked: Set<String> = []
    var extra: Set<String> = []     // the bundled list
    var allowed: Set<String>?       // nil = everything not blocked is fine
    var fallback: [String] = []     // the network's own DNS, asked too while a login page is in the way

    private func matches(_ name: String, _ set: Set<String>) -> Bool {
        var rest = Substring(name)
        while true {
            if set.contains(String(rest)) { return true }
            guard let dot = rest.firstIndex(of: ".") else { return false }
            rest = rest[rest.index(after: dot)...]
        }
    }

    func verdict(_ name: String) -> Verdict {
        if matches(name, blocked) || matches(name, extra) { return .deny }
        let local = !name.contains(".") || name.hasSuffix(".arpa") || name.hasSuffix(".local")
        if let allowed, !local, !matches(name, allowed) { return .deny }
        return strictHost(name).map(Verdict.strict) ?? .forward
    }
}

/// Returns the first question's name and type, and where the question section ends.
func parseQuestion(_ p: [UInt8]) -> (name: String, type: UInt16, end: Int)? {
    guard p.count >= 17, p[2] & 0x80 == 0, p[4] == 0, p[5] == 1 else { return nil }
    var i = 12, labels: [String] = []
    while i < p.count, p[i] != 0 {
        let n = Int(p[i])
        guard n < 64, i + 1 + n < p.count else { return nil }
        labels.append(String(decoding: p[(i + 1)...(i + n)], as: UTF8.self))
        i += n + 1
    }
    guard i + 4 < p.count else { return nil }
    return (labels.joined(separator: ".").lowercased(), UInt16(p[i + 1]) << 8 | UInt16(p[i + 2]), i + 5)
}

/// Builds a reply without passing one on: "no such name", or the given addresses.
func localReply(_ p: [UInt8], end: Int, deny: Bool, addresses: [[UInt8]] = []) -> [UInt8] {
    var r = Array(p[..<end])
    r[2] = 0x80 | (p[2] & 0x01)
    r[3] = deny ? 0x83 : 0x80
    r.replaceSubrange(6..<12, with: [0, UInt8(min(addresses.count, 20)), 0, 0, 0, 0])
    for a in addresses.prefix(20) { r += [0xC0, 12, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4] + a }
    return r
}

func addressQuery(_ name: String, id: UInt16) -> [UInt8] {
    [UInt8(id >> 8), UInt8(id & 0xFF), 1, 0, 0, 1, 0, 0, 0, 0, 0, 0]
        + name.split(separator: ".").flatMap { [UInt8($0.utf8.count)] + Array($0.utf8) } + [0, 0, 1, 0, 1]
}

/// IPv4 addresses in a reply whose question section ends at `start`.
func answers(_ r: [UInt8], from start: Int) -> [[UInt8]] {
    var i = start, out: [[UInt8]] = []
    for _ in 0..<(Int(r[6]) << 8 | Int(r[7])) {
        while i < r.count, r[i] != 0, r[i] < 192 { i += Int(r[i]) + 1 }
        guard i < r.count else { break }
        i += r[i] >= 192 ? 2 : 1
        guard i + 10 <= r.count else { break }
        let type = Int(r[i]) << 8 | Int(r[i + 1]), len = Int(r[i + 8]) << 8 | Int(r[i + 9])
        i += 10
        guard i + len <= r.count else { break }
        if type == 1, len == 4 { out.append(Array(r[i..<(i + 4)])) }
        i += len
    }
    return out
}

private func address(_ ip: String, _ port: UInt16) -> sockaddr_in {
    var a = sockaddr_in()
    a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    a.sin_family = sa_family_t(AF_INET)
    a.sin_port = port.bigEndian
    inet_pton(AF_INET, ip, &a.sin_addr)
    return a
}

private func send(_ fd: Int32, _ data: [UInt8], to addr: sockaddr_in) {
    var a = addr
    _ = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        sendto(fd, data, data.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
}

private func receive(_ fd: Int32) -> ([UInt8], sockaddr_in)? {
    var buf = [UInt8](repeating: 0, count: 4096), a = sockaddr_in(), len = socklen_t(MemoryLayout<sockaddr_in>.size)
    let n = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        recvfrom(fd, &buf, buf.count, 0, $0, &len) } }
    return n > 0 ? (Array(buf[..<n]), a) : nil
}

// ponytail: UDP only; add a TCP listener if some lookup ever needs answers over 4 KB.
final class DNSProxy: @unchecked Sendable {
    private let lock = NSLock()
    private var current = DNSRules()
    var rules: DNSRules {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }

    init?(port: UInt16, upstreams: [String]) {
        let client = socket(AF_INET, SOCK_DGRAM, 0), up = socket(AF_INET, SOCK_DGRAM, 0)
        var a = address("127.0.0.1", port)
        let ok = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            bind(client, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        guard client >= 0, up >= 0, ok == 0 else { close(client); close(up); return nil }
        let servers = upstreams.map { address($0, 53) }
        Thread.detachNewThread { [self] in loop(client, up, servers) }
    }

    private func loop(_ client: Int32, _ up: Int32, _ servers: [sockaddr_in]) {
        struct Pending { var to: sockaddr_in; var id: (UInt8, UInt8); var question: [UInt8]; var strict: [UInt8]?; var at: Date }
        var pending: [UInt16: Pending] = [:], helpers: [sockaddr_in] = []
        var fds = [pollfd(fd: client, events: Int16(POLLIN), revents: 0), pollfd(fd: up, events: Int16(POLLIN), revents: 0)]
        while true {
            if poll(&fds, 2, -1) <= 0 { continue }
            if fds[0].revents != 0, let (p, from) = receive(client), let q = parseQuestion(p) {
                let now = rules, v = now.verdict(q.name)
                helpers = now.fallback.map { address($0, 53) }
                if pending.count > 2000 { pending = pending.filter { $0.value.at.timeIntervalSinceNow > -10 } }
                let id = UInt16.random(in: 0...UInt16.max)
                var out: [UInt8]?, strict: [UInt8]?
                switch v {
                case .forward:
                    out = p
                    out![0] = UInt8(id >> 8); out![1] = UInt8(id & 0xFF)
                case .strict(let host) where q.type == 1:
                    out = addressQuery(host, id: id); strict = Array(p[..<q.end])
                case .strict: send(client, localReply(p, end: q.end, deny: false), to: from)
                case .deny: send(client, localReply(p, end: q.end, deny: true), to: from)
                }
                if let out {
                    let question = strict == nil ? Array(p[12..<q.end]) : Array(out[12...])
                    pending[id] = Pending(to: from, id: (p[0], p[1]), question: question, strict: strict, at: Date())
                    for s in servers + helpers { send(up, out, to: s) }      // first answer wins
                }
            }
            if fds[1].revents != 0, let (r, from) = receive(up), r.count >= 12,
               (servers + helpers).contains(where: { $0.sin_addr.s_addr == from.sin_addr.s_addr && $0.sin_port == from.sin_port }) {
                let id = UInt16(r[0]) << 8 | UInt16(r[1])
                if let w = pending[id], r.dropFirst(12).starts(with: w.question) {
                    pending[id] = nil
                    if let ask = w.strict {
                        send(client, localReply(ask, end: ask.count, deny: false, addresses: answers(r, from: 12 + w.question.count)), to: w.to)
                    } else {
                        var out = r
                        out[0] = w.id.0; out[1] = w.id.1
                        send(client, out, to: w.to)
                    }
                }
            }
        }
    }
}
