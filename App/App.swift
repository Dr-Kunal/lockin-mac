import AppKit
import ServiceManagement
import SwiftUI

@MainActor final class Store: ObservableObject {
    @Published var state = State()
    @Published var installed = false
    @Published var error: String?
    /// Longest time left seen in this session, so the dial knows what "full" is.
    @Published var total = UserDefaults.standard.double(forKey: "total")
    private var timer: Timer?

    /// Set when Claude asks for a long session: the app shows its usual confirmation.
    @Published var requested: (minutes: Int, mode: Mode)?

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard let d = FileManager.default.contents(atPath: Paths.state), let s = try? JSONDecoder().decode(State.self, from: d) else {
            installed = false; return
        }
        installed = true
        if state.active && !s.active { chime("Glass") }
        // The service saves every few seconds; count down smoothly in between.
        if let m = (try? FileManager.default.attributesOfItem(atPath: Paths.state))?[.modificationDate] as? Date, s.active {
            var t = s; t.remaining = max(1, s.remaining - min(max(0, Date().timeIntervalSince(m)), 6)); state = t
        } else { state = s }
        let full = state.active ? max(total, state.remaining) : 0
        if full != total { total = full; UserDefaults.standard.set(full, forKey: "total") }
        reloadIfNeeded()
        ticks += 1
        if ticks % 2 == 0 { closeShorts() }
    }
    private var ticks = 0

    private var reloadedFor = "", reloading = false
    /// Pages opened before the session keep playing what they already downloaded, so reload them once the block is up.
    private func reloadIfNeeded() {
        let key = state.locked && state.applied ? state.blockedSites.joined(separator: ",") : ""
        guard key != reloadedFor, !reloading else { return }
        reloadedFor = key
        guard !key.isEmpty else { return }
        reloading = true
        let sites = expandedSites(state.blockedSites)
        Task {
            for wait in [4, 8] {
                try? await Task.sleep(for: .seconds(wait))
                reloadTabs(on: sites)
            }
            reloading = false
        }
    }

    func send(_ r: Request) {
        do {
            let name = "\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString).json"
            try JSONEncoder().encode(r).write(to: URL(fileURLWithPath: Paths.inbox + "/" + name), options: .atomic)
            error = nil
        } catch { self.error = "Could not reach the LockIn service: \(error.localizedDescription)" }
    }

    /// lockin://start?minutes=300&mode=deep only fills in the form. Starting still takes a click.
    func open(_ url: URL) {
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard url.scheme == "lockin", url.host == "start", !state.active,
              let m = q.first(where: { $0.name == "minutes" })?.value.flatMap(Int.init), (1...1440).contains(m) else { return }
        requested = (m, q.first { $0.name == "mode" }?.value == "deep" ? .allowOnly : .block)
        NSApp.activate(ignoringOtherApps: true)
    }

    func hide(_ sites: [String]) {
        send(Request(action: .hide, sites: sites))
        guard state.locked else { return }
        Task {
            try? await Task.sleep(for: .seconds(4))
            reloadTabs(on: expandedSites(sites))
        }
    }

    func update(_ change: (inout Config) -> Void) {
        let base = state.config
        var c = base
        change(&c)
        state.config = merge(current: state.config, proposed: c, active: state.active, challenge: state.inChallenge)
        send(Request(action: .config, config: c, base: base))
    }
}

/// Asks macOS once per browser for permission to control it.
@MainActor func reloadTabs(on sites: [String]) {
    let list = sites.map { "\"\($0)\"" }.joined(separator: ", ")      // validated domains only
    let browsers = [("com.google.Chrome", "reload t"), ("com.brave.Browser", "reload t"), ("com.apple.Safari", "set URL of t to u")]
    for (id, action) in browsers where !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
        var err: NSDictionary?
        NSAppleScript(source: """
        set sites to {\(list)}
        set text item delimiters to "/"
        tell application id "\(id)"
            repeat with w in windows
                repeat with t in tabs of w
                    try
                        set u to URL of t
                        set h to text item 3 of u
                        repeat with s in sites
                            if h is (s as text) or h ends with ("." & s) then
                                \(action)
                                exit repeat
                            end if
                        end repeat
                    end try
                end repeat
            end repeat
        end tell
        """)?.executeAndReturnError(&err)
        if let err { NSLog("LockIn: could not reload tabs in \(id): \(err)") }
    }
}

/// YouTube Shorts are blocked all the time; long videos stay. The site block can't tell them apart, so look at the tabs.
@MainActor func closeShorts() {
    let browsers = [("com.google.Chrome", "set URL of t to \"https://www.youtube.com/\""), ("com.brave.Browser", "set URL of t to \"https://www.youtube.com/\""),
                    ("com.apple.Safari", "set URL of t to \"https://www.youtube.com/\"")]
    for (id, action) in browsers where !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
        var err: NSDictionary?
        NSAppleScript(source: """
        tell application id "\(id)"
            repeat with w in windows
                repeat with t in tabs of w
                    try
                        if (URL of t) contains "youtube.com/shorts" then \(action)
                    end try
                end repeat
            end repeat
        end tell
        """)?.executeAndReturnError(&err)
        if let err, (err["NSAppleScriptErrorNumber"] as? Int) != -1743 { NSLog("LockIn: could not check tabs in \(id): \(err)") }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        // Opened by macOS at login: stay in the menu bar.
        let e = NSAppleEventManager.shared().currentAppleEvent
        if e?.eventID == kAEOpenApplication, e?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem {
            DispatchQueue.main.async { NSApp.windows.filter { $0.identifier?.rawValue.hasPrefix("main") == true }.forEach { $0.close() } }
        }
        if !UserDefaults.standard.bool(forKey: "loginItemSet") {
            do { try SMAppService.mainApp.register(); UserDefaults.standard.set(true, forKey: "loginItemSet") }
            catch { NSLog("LockIn: could not add itself to login items: \(error)") }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { false }
}

@main struct LockInApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store: Store
    @StateObject private var breaks: Breaks
    init() {
        let s = Store(), b = Breaks()
        b.sessionActive = { [weak s] in s?.state.active ?? false }
        _store = StateObject(wrappedValue: s)
        _breaks = StateObject(wrappedValue: b)
    }
    var body: some Scene {
        Window("LockIn", id: "main") { ContentView().environmentObject(store).environmentObject(breaks).frame(minWidth: 500, minHeight: 730).preferredColorScheme(.dark)
            .onOpenURL { store.open($0) } }
            .windowStyle(.hiddenTitleBar)
            .defaultSize(width: 540, height: 800)
        MenuBarExtra {
            MenuContent().environmentObject(store).environmentObject(breaks)
        } label: {
            Image(systemName: store.state.active ? "lock.fill" : "lock.open")
            if store.state.active { Text(clock(store.state.remaining)) }
        }
    }
}

struct MenuContent: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var breaks: Breaks
    @Environment(\.openWindow) private var openWindow
    @SwiftUI.State private var atLogin = SMAppService.mainApp.status == .enabled
    var body: some View {
        Text(store.state.active ? "Focused for \(clock(store.state.remaining))" : "No session running")
        Button("Open LockIn") { openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }
        if !breaks.status.isEmpty { Text(breaks.status) }
        Button("Take a break now") { breaks.now() }.disabled(!breaks.canTakeNow)
        Divider()
        Toggle("Open at login", isOn: Binding(get: { atLogin }, set: { on in
            do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
            catch { NSLog("LockIn: login item: \(error)") }
            atLogin = SMAppService.mainApp.status == .enabled
        }))
        Button("Quit") { NSApp.terminate(nil) }
    }
}

