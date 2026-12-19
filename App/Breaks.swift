import AppKit
import Charts
import SwiftUI

// MARK: settings and history

struct BreakSettings: Codable, Equatable {
    var enabled = false
    var sessionsOnly = true
    var workMinutes = 25
    var shortSeconds = 5 * 60
    var longMinutes = 15
    var longEvery = 4           // every Nth break is long; 0 = never
    var strict = false
    var waitForCalls = true

    var engine: EngineConfig {
        var c = EngineConfig()
        c.miniIntervalSec = workMinutes * 60
        c.miniDurationSec = shortSeconds
        c.longDurationSec = longMinutes * 60
        c.longEvery = max(longEvery, 1)
        c.longEnabled = longEvery > 0
        c.strictMini = strict
        c.strictLong = strict
        return c
    }
}

struct BreakDay: Codable { var taken = 0, skipped = 0, active = 0 }

/// Breaks and active minutes per day, kept only on this Mac.
struct BreakHistory {
    private static let url = URL.applicationSupportDirectory.appending(path: "LockIn/breaks.json")
    private(set) var days: [String: BreakDay]

    init() { days = (try? JSONDecoder().decode([String: BreakDay].self, from: Data(contentsOf: Self.url))) ?? [:] }
    var today: BreakDay { days[dayKey(Date())] ?? BreakDay() }
    mutating func change(_ f: (inout BreakDay) -> Void) { f(&days[dayKey(Date()), default: BreakDay()]) }
    func save() {
        try? FileManager.default.createDirectory(at: Self.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(days).write(to: Self.url, options: .atomic)
    }
}

// MARK: running breaks

@MainActor final class Breaks: ObservableObject {
    @Published var settings: BreakSettings { didSet {
        UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey: "breaks")
        engine.updateConfig(settings.engine)
    } }
    @Published private(set) var history = BreakHistory()
    @Published private(set) var status = ""
    @Published private(set) var left = 0            // seconds left in the warning or the break
    @Published private(set) var type = BreakType.mini

    private var engine: BreakEngine
    private var running = false, seconds = 0, demo = 0
    private let activity = ActivityMonitor(), calls = SmartPauseMonitor()
    private var windows: [NSWindow] = [], banner: NSPanel?
    private var timer: Timer?
    var sessionActive: () -> Bool = { false }

    init() {
        let s = UserDefaults.standard.data(forKey: "breaks").flatMap { try? JSONDecoder().decode(BreakSettings.self, from: $0) } ?? BreakSettings()
        settings = s
        engine = BreakEngine(config: s.engine)
        listen()
        activity.onExternalRest = { [weak self] s in
            guard let self else { return }
            closeAll()
            engine.reportExternalRest(seconds: s)
        }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(t, forMode: .common)
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.holdKeyboard() }
            }
        }
        timer = t
    }

    private func listen() {
        engine.onEvent = { [weak self] e in MainActor.assumeIsolated { self?.handle(e) } }
    }

    private func tick() {
        let idle = activity.idleSeconds()
        if idle < 5 { history.change { $0.active += 1 } }
        seconds += 1
        if seconds % 60 == 0 { history.save() }

        if demo > 0 {
            demo -= 1; left = demo
            if demo == 0 { closeAll(); chime("Glass") } else { holdKeyboard() }
            return
        }
        let wanted = settings.enabled && (!settings.sessionsOnly || sessionActive())
        if wanted != running {
            running = wanted
            closeAll()
            engine = BreakEngine(config: settings.engine)     // every session starts with a full work stretch
            listen()
        }
        guard running else { status = ""; return }
        // Reading and thinking count as work; only a minute without input pauses the countdown.
        engine.tick(idle: idle < 60 ? 0 : idle, smartPaused: settings.waitForCalls && calls.isBusy())
        switch engine.phase {
        case .working(let s): status = "Next break in \(s < 60 ? "\(s) s" : lengthText(s / 60))"
        case .preBreak(let s, _), .inBreak(let s, _): left = s; status = "Break"; holdKeyboard()
        case .smartPaused: status = "Break waits until your call ends"
        case .paused: status = ""
        }
    }

    private func handle(_ e: EngineEvent) {
        switch e {
        case .preBreakStarted(let t): type = t; left = engine.config.preBreakSec; showBanner()
        case .breakStarted(let t): type = t; left = engine.config.duration(of: t); showBlack(); chime("Tink")
        case .breakCompleted: closeAll(); chime("Glass"); history.change { $0.taken += 1 }; history.save()
        case .breakSkipped: closeAll(); history.change { $0.skipped += 1 }; history.save()
        case .breakPostponed: closeAll()
        case .naturalBreak: break
        }
    }

    func now() { if running { engine.startBreakNow(.mini) } }
    func skip() { if demo > 0 { demo = 0; closeAll() } else { engine.skip() } }
    func postpone() { if demo > 0 { skip() } else { engine.postpone() } }
    /// Ten seconds of the real thing. Not counted.
    func tryIt() {
        guard windows.isEmpty, banner == nil else { return }
        demo = 10; left = 10; type = .mini
        showBlack()
        chime("Tink")
    }
    var canTakeNow: Bool { running && windows.isEmpty }

    // Windows are made fresh for each break and dropped after it, so none goes stale across sleep or Spaces.
    private func showBlack() {
        closeAll()
        for screen in NSScreen.screens {
            // Only a non-activating panel may cover other apps' full-screen spaces; a plain window stays on its own desktop.
            let w = CoverPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.hidesOnDeactivate = false
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            w.backgroundColor = .black
            w.contentView = NSHostingView(rootView: BlackBreak(breaks: self))
            w.setFrame(screen.frame, display: true)
            w.alphaValue = 0
            w.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.6; w.animator().alphaValue = 1 }
            windows.append(w)
        }
        holdKeyboard()
    }

    /// Swiping to another space or switching apps hands the keyboard back, so take it again.
    private func holdKeyboard() {
        guard let first = windows.first, !windows.contains(where: \.isKeyWindow) else { return }
        windows.forEach { $0.orderFrontRegardless() }
        first.makeKey()
    }

    private func showBanner() {
        closeAll()
        guard let screen = NSScreen.main else { return }
        let view = NSHostingView(rootView: BreakBanner(breaks: self))
        view.setFrameSize(view.fittingSize)
        let p = NSPanel(contentRect: view.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isReleasedWhenClosed = false
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.backgroundColor = .clear
        p.isOpaque = false
        p.contentView = view
        p.setFrameOrigin(NSPoint(x: screen.visibleFrame.maxX - view.frame.width - 12, y: screen.visibleFrame.maxY - view.frame.height - 12))
        p.orderFrontRegardless()
        banner = p
    }

    private func closeAll() {
        banner?.orderOut(nil); banner = nil
        guard !windows.isEmpty else { return }
        windows.forEach { $0.orderOut(nil); $0.contentView = nil }
        windows = []
    }
}

/// Takes key presses during a break and drops them.
final class CoverPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func keyDown(with event: NSEvent) {}
    override func performKeyEquivalent(with event: NSEvent) -> Bool { true }
    override func cancelOperation(_ sender: Any?) {}
}

@MainActor func chime(_ name: String) {
    guard let s = NSSound(named: name) else { return }
    s.stop()
    s.volume = 0.5
    s.play()
}

func shortClock(_ s: Int) -> String { String(format: "%d:%02d", s / 60, s % 60) }

/// Deliberately dull: nothing here is worth watching.
struct BlackBreak: View {
    @ObservedObject var breaks: Breaks
    var body: some View {
        ZStack {
            Color.black
            VStack(spacing: 14) {
                Text(shortClock(breaks.left)).font(.system(size: 64, weight: .light, design: .rounded)).monospacedDigit()
                Text(breaks.type == .mini ? "Look away from the screen." : "Stand up and walk around.").font(.title3)
            }.foregroundStyle(.white.opacity(0.38))
            if !breaks.settings.strict {
                VStack {
                    Spacer()
                    HStack(spacing: 24) {
                        Button("Postpone 5 min") { breaks.postpone() }
                        Button("Skip") { breaks.skip() }
                    }.buttonStyle(.plain).font(.body).foregroundStyle(.white.opacity(0.38)).padding(.bottom, 56)
                }
            }
        }.ignoresSafeArea()
    }
}

struct BreakBanner: View {
    @ObservedObject var breaks: Breaks
    var body: some View {
        HStack(spacing: 10) {
            Text("\(breaks.type == .mini ? "Break" : "Long break") in \(breaks.left) s").monospacedDigit().padding(.horizontal, 6)
            if !breaks.settings.strict {
                Button("Postpone") { breaks.postpone() }.buttonStyle(PillStyle())
                Button("Skip") { breaks.skip() }.buttonStyle(PillStyle())
            }
        }
        .foregroundStyle(Look.text).padding(10)
        .background(Look.ink, in: .capsule).overlay(Capsule().strokeBorder(Look.line))
        .fixedSize().padding(6)
    }
}

// MARK: page

struct BreaksView: View {
    @EnvironmentObject var breaks: Breaks

    var body: some View {
        let s = breaks.settings
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Breaks").font(.title2.weight(.semibold))
                        Text(breaks.status.isEmpty ? "The screen goes black for a moment, so you rest." : breaks.status).foregroundStyle(Look.soft).monospacedDigit()
                    }
                    Spacer()
                    Button("Try it") { breaks.tryIt() }.buttonStyle(PillStyle()).help("Show a 10 second break")
                    Toggle("Breaks", isOn: $breaks.settings.enabled).toggleStyle(.switch).labelsHidden().controlSize(.large)
                }
                Panel {
                    VStack(spacing: 14) {
                        Picker("When", selection: $breaks.settings.sessionsOnly) {
                            Text("During sessions").tag(true)
                            Text("All the time").tag(false)
                        }.pickerStyle(.segmented)
                        Divider()
                        row("Work for", "\(s.workMinutes) min") { Stepper("Work for", value: $breaks.settings.workMinutes, in: 5...120, step: 5) }
                        row("Short break", s.shortSeconds < 60 ? "\(s.shortSeconds) s" : "\(shortClock(s.shortSeconds)) min") {
                            Stepper("Short break") { step(1) } onDecrement: { step(-1) }
                        }
                        row("Long break", s.longEvery == 0 ? "Off" : s.longEvery == 1 ? "Every break" : "Every \(s.longEvery) breaks") {
                            Stepper("Long break", value: $breaks.settings.longEvery, in: 0...10)
                        }
                        if s.longEvery > 0 {
                            row("Long break length", "\(s.longMinutes) min") { Stepper("Long break length", value: $breaks.settings.longMinutes, in: 5...60, step: 5) }
                        }
                        Divider()
                        row("No skipping", "") { Toggle("No skipping", isOn: $breaks.settings.strict).toggleStyle(.switch) }
                        row("Wait while the camera or mic is in use", "") { Toggle("Wait while the camera or mic is in use", isOn: $breaks.settings.waitForCalls).toggleStyle(.switch) }
                    }
                }.opacity(s.enabled ? 1 : 0.6)
                Panel { chart }
            }
        }
    }

    private static let lengths = [20, 30, 45, 60, 120, 180, 300, 420, 600]
    private func step(_ d: Int) {
        let l = Self.lengths, i = l.lastIndex { $0 <= breaks.settings.shortSeconds } ?? 0
        breaks.settings.shortSeconds = l[min(max(i + d, 0), l.count - 1)]
    }

    private func row(_ title: String, _ value: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack { Text(title); Spacer(); Text(value).monospacedDigit().foregroundStyle(Look.soft); control().labelsHidden() }
    }

    private var chart: some View {
        let today = breaks.history.today
        let days = (0..<14).reversed().map { Calendar.current.date(byAdding: .day, value: -$0, to: Calendar.current.startOfDay(for: Date()))! }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Today: \(today.taken) taken, \(today.skipped) skipped, \(lengthText(today.active / 60)) at the Mac").font(.headline).monospacedDigit()
            Chart(days, id: \.self) { d in
                let n = breaks.history.days[dayKey(d)] ?? BreakDay()
                BarMark(x: .value("Day", d, unit: .day), y: .value("Breaks", n.taken)).foregroundStyle(by: .value("Kind", "Taken"))
                BarMark(x: .value("Day", d, unit: .day), y: .value("Breaks", n.skipped)).foregroundStyle(by: .value("Kind", "Skipped"))
            }
            .chartForegroundStyleScale(["Taken": Look.accent(.allowOnly), "Skipped": Look.accent(.block)])
            .frame(height: 120)
        }
    }
}
