import AppKit
import CoreAudio
import CoreGraphics
import CoreMediaIO
import Foundation

/// System idle time plus sleep/lock awareness. Reports rest periods the
/// machine itself enforced (sleep, screen lock) so the engine can reset.
final class ActivityMonitor {
    /// Called with the number of seconds the system was asleep/locked.
    var onExternalRest: ((Int) -> Void)?

    private var restStartedAt: Date?

    init() {
        let wsnc = NSWorkspace.shared.notificationCenter
        wsnc.addObserver(self, selector: #selector(restBegan), name: NSWorkspace.willSleepNotification, object: nil)
        wsnc.addObserver(self, selector: #selector(restEnded), name: NSWorkspace.didWakeNotification, object: nil)
        wsnc.addObserver(self, selector: #selector(restBegan), name: NSWorkspace.screensDidSleepNotification, object: nil)
        wsnc.addObserver(self, selector: #selector(restEnded), name: NSWorkspace.screensDidWakeNotification, object: nil)

        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(restBegan), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        dnc.addObserver(self, selector: #selector(restEnded), name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)
    }

    /// Seconds since the last keyboard/mouse/trackpad input.
    func idleSeconds() -> Int {
        let anyInput = CGEventType(rawValue: ~0) ?? .null
        let seconds = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        return Int(seconds)
    }

    @objc private func restBegan() {
        if restStartedAt == nil { restStartedAt = Date() }
    }

    @objc private func restEnded() {
        guard let start = restStartedAt else { return }
        restStartedAt = nil
        let seconds = Int(Date().timeIntervalSince(start))
        if seconds > 0 { onExternalRest?(seconds) }
    }
}

/// Detects "user is on a call": any camera or microphone in use by any app.
/// Uses hardware "is running somewhere" properties — no capture, no permissions.
final class SmartPauseMonitor {
    private var cached = false
    private var lastCheck = Date.distantPast
    private let checkInterval: TimeInterval = 3

    /// Cheap cached check, suitable for a 1s tick loop.
    func isBusy() -> Bool {
        let now = Date()
        if now.timeIntervalSince(lastCheck) >= checkInterval {
            lastCheck = now
            cached = Self.cameraInUse() || Self.micInUse()
        }
        return cached
    }

    static func cameraInUse() -> Bool {
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var dataSize: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, &dataSize) == 0,
              dataSize > 0 else { return false }
        let count = Int(dataSize) / MemoryLayout<CMIOObjectID>.size
        var devices = [CMIOObjectID](repeating: 0, count: count)
        var dataUsed: UInt32 = 0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil,
                                        dataSize, &dataUsed, &devices) == 0 else { return false }

        for device in devices {
            var runAddress = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard))
            var isUsed: UInt32 = 0
            var usedSize = UInt32(MemoryLayout<UInt32>.size)
            if CMIOObjectGetPropertyData(device, &runAddress, 0, nil, usedSize, &usedSize, &isUsed) == 0,
               isUsed != 0 {
                return true
            }
        }
        return false
    }

    static func micInUse() -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize) == noErr,
              dataSize > 0 else { return false }
        let count = Int(dataSize) / MemoryLayout<AudioObjectID>.size
        var devices = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                         &dataSize, &devices) == noErr else { return false }

        for device in devices {
            // Only consider devices that have input streams (i.e. microphones).
            var streamsAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain)
            var streamsSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(device, &streamsAddress, 0, nil, &streamsSize) == noErr,
                  streamsSize > 0 else { continue }

            var runAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            var running: UInt32 = 0
            var runSize = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(device, &runAddress, 0, nil, &runSize, &running) == noErr,
               running != 0 {
                return true
            }
        }
        return false
    }
}
