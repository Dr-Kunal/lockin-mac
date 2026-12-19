import Foundation

enum BreakType: String, Codable {
    case mini
    case long
}

enum EnginePhase: Equatable {
    /// Counting down active work time until the next break.
    case working(untilBreak: Int)
    /// Short warning window before the overlay appears.
    case preBreak(remaining: Int, type: BreakType)
    /// Break overlay is up.
    case inBreak(remaining: Int, type: BreakType)
    /// Break is due but deferred because camera/mic is in use.
    case smartPaused(type: BreakType)
    /// User-requested pause. nil = until resumed manually.
    case paused(remaining: Int?)
}

enum EngineEvent: Equatable {
    case preBreakStarted(BreakType)
    case breakStarted(BreakType)
    case breakCompleted(BreakType)
    case breakSkipped(BreakType)
    case breakPostponed(BreakType)
    case naturalBreak(restSeconds: Int)
}

struct EngineConfig {
    var miniIntervalSec = 600
    var miniDurationSec = 20
    var longDurationSec = 300
    /// Every Nth break is a long break.
    var longEvery = 3
    /// Interval between breaks when mini breaks are disabled (long-only mode).
    var longIntervalSec = 2400
    var preBreakSec = 10
    var postponeSec = 300
    /// Idle stretch that counts as a full (long) natural break.
    var naturalRestSec = 300
    /// Idle stretch that counts as rest and restarts the break cadence.
    /// Shorter pauses only freeze the countdown (thinking/reading isn't rest).
    var resetAfterIdleSec = 180
    var strictMini = false
    var strictLong = false
    var miniEnabled = true
    var longEnabled = true

    /// Work stretch before the next break, given which break types are on.
    var workIntervalSec: Int {
        miniEnabled ? miniIntervalSec : longIntervalSec
    }

    func duration(of type: BreakType) -> Int {
        type == .mini ? miniDurationSec : longDurationSec
    }

    func isStrict(_ type: BreakType) -> Bool {
        type == .mini ? strictMini : strictLong
    }
}

/// Pure, tick-driven break state machine. Owns no windows, no timers, no OS
/// handles — the app shell calls `tick` once per second and reacts to events.
final class BreakEngine {
    private(set) var phase: EnginePhase
    private(set) var config: EngineConfig
    /// Breaks completed/skipped since the last long break.
    private(set) var breaksSinceLong = 0

    var onEvent: ((EngineEvent) -> Void)?

    /// Type of the break that a postpone deferred; fires again after the
    /// postpone interval instead of restarting normal cadence.
    private var postponedType: BreakType?
    /// Consecutive idle seconds observed while working (for natural breaks).
    private var idleRun = 0

    init(config: EngineConfig = EngineConfig()) {
        self.config = config
        self.phase = .working(untilBreak: config.workIntervalSec)
    }

    var nextBreakType: BreakType {
        if let postponedType { return postponedType }
        if !config.miniEnabled { return .long }
        if !config.longEnabled { return .mini }
        return (breaksSinceLong + 1) >= config.longEvery ? .long : .mini
    }

    /// Advance one second. `idle` = system idle seconds, `smartPaused` = camera/mic busy.
    func tick(idle: Int, smartPaused: Bool) {
        switch phase {
        case .working(let untilBreak):
            tickWorking(untilBreak: untilBreak, idle: idle, smartPaused: smartPaused)
        case .preBreak(let remaining, let type):
            if smartPaused {
                phase = .smartPaused(type: type)
            } else if remaining <= 1 {
                phase = .inBreak(remaining: config.duration(of: type), type: type)
                onEvent?(.breakStarted(type))
            } else {
                phase = .preBreak(remaining: remaining - 1, type: type)
            }
        case .inBreak(let remaining, let type):
            if remaining <= 1 {
                finishBreak(type: type, completed: true)
            } else {
                phase = .inBreak(remaining: remaining - 1, type: type)
            }
        case .smartPaused(let type):
            if idle >= config.naturalRestSec {
                // Long meeting away from keyboard etc. — count as natural rest.
                applyNaturalReset(restSeconds: idle)
            } else if !smartPaused {
                phase = .preBreak(remaining: config.preBreakSec, type: type)
                onEvent?(.preBreakStarted(type))
            }
        case .paused(let remaining):
            if let remaining {
                if remaining <= 1 {
                    resume()
                } else {
                    phase = .paused(remaining: remaining - 1)
                }
            }
        }
    }

    private func tickWorking(untilBreak: Int, idle: Int, smartPaused: Bool) {
        // Track idle runs for natural-break detection.
        if idle >= 1 {
            idleRun = idle
            if idleRun >= config.naturalRestSec {
                applyNaturalReset(restSeconds: idleRun)
                return
            }
            // Idle: freeze the countdown.
            return
        }

        // User is back at the keyboard.
        if idleRun >= config.resetAfterIdleSec {
            // Away long enough to count as rest — restart the mini cadence,
            // then keep counting this active second.
            idleRun = 0
            tickWorking(untilBreak: config.workIntervalSec, idle: 0, smartPaused: smartPaused)
            return
        }
        idleRun = 0

        if untilBreak <= 1 {
            // Nothing to fire when both break types are disabled — hold here.
            guard config.miniEnabled || config.longEnabled else {
                phase = .working(untilBreak: 1)
                return
            }
            let type = nextBreakType
            if smartPaused {
                phase = .smartPaused(type: type)
            } else {
                phase = .preBreak(remaining: config.preBreakSec, type: type)
                onEvent?(.preBreakStarted(type))
            }
        } else {
            phase = .working(untilBreak: untilBreak - 1)
        }
    }

    private func applyNaturalReset(restSeconds: Int) {
        idleRun = 0
        postponedType = nil
        breaksSinceLong = 0
        phase = .working(untilBreak: config.workIntervalSec)
        onEvent?(.naturalBreak(restSeconds: restSeconds))
    }

    private func finishBreak(type: BreakType, completed: Bool) {
        postponedType = nil
        if type == .long {
            breaksSinceLong = 0
        } else {
            breaksSinceLong += 1
        }
        phase = .working(untilBreak: config.workIntervalSec)
        onEvent?(completed ? .breakCompleted(type) : .breakSkipped(type))
    }

    // MARK: - User actions

    /// Skip the current or imminent break. No-op in strict mode.
    func skip() {
        switch phase {
        case .inBreak(_, let type), .preBreak(_, let type), .smartPaused(let type):
            guard !config.isStrict(type) else { return }
            finishBreak(type: type, completed: false)
        default:
            break
        }
    }

    /// Push the imminent/current break back by the postpone interval. No-op in strict mode.
    func postpone() {
        switch phase {
        case .inBreak(_, let type), .preBreak(_, let type):
            guard !config.isStrict(type) else { return }
            postponedType = type
            phase = .working(untilBreak: config.postponeSec)
            onEvent?(.breakPostponed(type))
        default:
            break
        }
    }

    /// Start a break immediately from the menu.
    func startBreakNow(_ type: BreakType? = nil) {
        let t = type ?? nextBreakType
        postponedType = nil
        phase = .inBreak(remaining: config.duration(of: t), type: t)
        onEvent?(.breakStarted(t))
    }

    /// Pause the engine (menu action). nil = indefinitely.
    func pause(seconds: Int?) {
        phase = .paused(remaining: seconds)
    }

    func resume() {
        idleRun = 0
        phase = .working(untilBreak: config.workIntervalSec)
    }

    /// System slept/locked for `seconds`; treat it as completed rest.
    func reportExternalRest(seconds: Int) {
        guard case .paused = phase else {
            if seconds >= config.naturalRestSec {
                applyNaturalReset(restSeconds: seconds)
            } else if seconds >= config.resetAfterIdleSec {
                idleRun = 0
                postponedType = nil
                phase = .working(untilBreak: config.workIntervalSec)
            }
            return
        }
    }

    func updateConfig(_ newConfig: EngineConfig) {
        config = newConfig
        if case .working(let untilBreak) = phase, untilBreak > newConfig.workIntervalSec {
            phase = .working(untilBreak: newConfig.workIntervalSec)
        }
    }
}
