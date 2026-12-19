import Foundation

/// Offices, hotels and cafes often hold all traffic until you sign in on their page.
/// True when neither known test page answers as expected, so we are offline or behind a login page.
func internetMissing(_ probes: [(url: String, expect: String)] = [
    ("http://captive.apple.com/hotspot-detect.html", "Success"), ("http://connectivitycheck.gstatic.com/generate_204", ""),
]) -> Bool {
    !probes.contains { p in
        let done = DispatchSemaphore(value: 0)
        let result = Box()
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 4
        c.timeoutIntervalForResource = 5
        let session = URLSession(configuration: c)
        session.dataTask(with: URL(string: p.url)!) { data, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode
            let text = String(decoding: data ?? Data(), as: UTF8.self)
            result.ok = p.expect.isEmpty ? code == 204 : code == 200 && text.contains(p.expect)
            done.signal()
        }.resume()
        done.wait()
        session.finishTasksAndInvalidate()
        return result.ok
    }
}

final class Box: @unchecked Sendable { var ok = false }

/// Repeats the check in the background while `wanted`.
final class PortalWatch: @unchecked Sendable {
    private let lock = NSLock()
    private var _wanted = false, _missing = false
    var wanted: Bool { get { lock.withLock { _wanted } } set { lock.withLock { _wanted = newValue; if !newValue { _missing = false } } } }
    var missing: Bool { lock.withLock { _missing } }
    init() {
        Thread.detachNewThread { [self] in
            while true {
                if wanted {
                    let m = internetMissing()
                    lock.withLock { _missing = _wanted && m }
                }
                sleep(5)
            }
        }
    }
}
