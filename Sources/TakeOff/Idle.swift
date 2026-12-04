import AppKit
import CoreAudio
import Darwin
import UserNotifications

/// Finds apps that have sat unused: not frontmost for longer than the threshold, with CPU under 1%
/// the whole time. Runs one cheap pass a minute (cumulative CPU time deltas, no per-second sampling).
/// It only ever notifies. Every action (sleep, quit, keep) waits for the user's click.
final class IdleMonitor: NSObject, UNUserNotificationCenterDelegate {
    static let shared = IdleMonitor()

    /// Seconds each idle app has been idle, as of the last pass. Main thread.
    private(set) var idleFor: [pid_t: TimeInterval] = [:]

    private static let category = "takeoff.idle"
    /// UserNotifications needs a real app bundle; a bare executable (swift run) would trap.
    private static let canNotify = Bundle.main.bundleURL.pathExtension == "app"
    private let queue = DispatchQueue(label: "takeoff.idle", qos: .background)
    private var timer: DispatchSourceTimer?
    // Main thread only.
    private var firstSeen: [pid_t: Date] = [:]
    private var quietSince: [pid_t: Date] = [:]
    private var prevCPU: [pid_t: UInt64] = [:]
    private var prevTime: Date?
    private var kept: Set<pid_t> = []
    private var notified: Set<pid_t> = []

    private struct Candidate {
        let pid: pid_t
        let bundle: String?
        let name: String
    }

    func start() {
        guard timer == nil else { return }
        if Self.canNotify {
            let center = UNUserNotificationCenter.current()
            center.delegate = self
            let actions = [
                UNNotificationAction(identifier: "sleep", title: "Sleep", options: []),
                UNNotificationAction(identifier: "quit", title: "Quit", options: []),
                UNNotificationAction(identifier: "keep", title: "Keep", options: []),
            ]
            center.setNotificationCategories([
                UNNotificationCategory(identifier: Self.category, actions: actions, intentIdentifiers: [])])
        }

        // Keep means: ignore this app until the next time it is used.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            else { return }
            let pid = app.processIdentifier
            self.kept.remove(pid)
            self.notified.remove(pid)
            self.quietSince[pid] = Date()
            self.idleFor[pid] = nil
        }

        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + 2, repeating: 60, leeway: .seconds(5))
        t.setEventHandler { [weak self] in self?.tick() }
        timer = t
        t.resume()
    }

    // MARK: pass

    private func tick() {
        guard Prefs.idleThreshold > 0 else {
            idleFor = [:]; prevCPU = [:]; prevTime = nil
            return
        }
        let candidates = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() && !$0.isTerminated }
            .map { Candidate(pid: $0.processIdentifier, bundle: $0.bundleIdentifier, name: $0.localizedName ?? "App") }
        queue.async { [self] in
            let children = Insights.childMap()
            let audio = Self.audioProcesses()
            var cpu: [pid_t: UInt64] = [:]
            var audible: Set<pid_t> = []
            for c in candidates {
                let tree = Insights.tree(of: c.pid, children: children)
                var ticks: UInt64 = 0
                for p in tree { ticks &+= Insights.usage(p)?.cpu ?? 0 }
                cpu[c.pid] = ticks &* UInt64(Insights.timebase.numer) / UInt64(max(Insights.timebase.denom, 1))
                if tree.contains(where: audio.contains) { audible.insert(c.pid) }
            }
            DispatchQueue.main.async { self.apply(candidates, cpu: cpu, audible: audible) }
        }
    }

    private func apply(_ candidates: [Candidate], cpu: [pid_t: UInt64], audible: Set<pid_t>) {
        let now = Date()
        let threshold = Prefs.idleThreshold
        guard threshold > 0 else { return }
        let elapsed = prevTime.map { now.timeIntervalSince($0) }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let allow = Set(Prefs.idleAllow)
        let live = Set(candidates.map(\.pid))
        var idle: [pid_t: TimeInterval] = [:]

        for c in candidates {
            let first = firstSeen[c.pid] ?? now
            firstSeen[c.pid] = first
            // CPU under 1% of one core over the last pass, and no audio, keeps the quiet streak alive.
            var busy = audible.contains(c.pid)
            if let current = cpu[c.pid], let before = prevCPU[c.pid], let elapsed, elapsed > 0 {
                busy = busy || (current >= before && Double(current - before) / (elapsed * 1e9) * 100 >= 1)
            }
            if busy { quietSince[c.pid] = now }
            let quiet = now.timeIntervalSince(quietSince[c.pid] ?? first)
            // Never observed leaving the front: only the time TakeOff has been watching counts.
            let inactive = Insights.shared.idle(c.pid) ?? now.timeIntervalSince(first)
            let time = min(inactive, quiet)

            let eligible = c.pid != front && c.bundle != "com.apple.finder"
                && !(c.bundle.map(allow.contains) ?? false)
                && !audible.contains(c.pid) && !kept.contains(c.pid) && !Freezer.shared.isSleeping(c.pid)
            guard eligible, time >= threshold else { notified.remove(c.pid); continue }
            idle[c.pid] = time
            if Prefs.notifyIdle && !notified.contains(c.pid) {
                notified.insert(c.pid)
                post(c, idle: time)
            }
        }

        prevCPU = cpu
        prevTime = now
        idleFor = idle
        for pid in firstSeen.keys where !live.contains(pid) {
            firstSeen[pid] = nil; quietSince[pid] = nil; kept.remove(pid); notified.remove(pid)
        }
    }

    // MARK: audio

    /// Pids whose audio I/O is running right now (CoreAudio process objects, macOS 14.2 and later).
    /// This is the public signal; it also trips for apps that hold the microphone open, which is the
    /// conservative side. On older systems it reports nothing and the CPU rule alone applies.
    static func audioProcesses() -> Set<pid_t> {
        guard #available(macOS 14.2, *) else { return [] }
        func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                       mElement: kAudioObjectPropertyElementMain)
        }
        var list = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &list, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &list, 0, nil, &size, &objects)
                == noErr else { return [] }
        var pids: Set<pid_t> = []
        for object in objects {
            var running: UInt32 = 0, pid: pid_t = 0
            var runningSize = UInt32(MemoryLayout<UInt32>.size), pidSize = UInt32(MemoryLayout<pid_t>.size)
            var runningAddr = address(kAudioProcessPropertyIsRunning)
            var pidAddr = address(kAudioProcessPropertyPID)
            guard AudioObjectGetPropertyData(object, &runningAddr, 0, nil, &runningSize, &running) == noErr,
                  running != 0,
                  AudioObjectGetPropertyData(object, &pidAddr, 0, nil, &pidSize, &pid) == noErr else { continue }
            pids.insert(pid)
        }
        return pids
    }

    // MARK: notifications

    /// Asks for permission. Called only when the user turns the toggle on; a refusal turns it back off.
    func requestNotifications(completion: @escaping (Bool) -> Void) {
        guard Self.canNotify else { completion(false); return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { granted, _ in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    private func post(_ c: Candidate, idle: TimeInterval) {
        guard Self.canNotify else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(c.name) idle \((Usage.duration(idle) ?? "").lowercased())"
        content.body = "Sleep it, quit it, or keep it."
        content.categoryIdentifier = Self.category
        content.userInfo = ["pid": Int(c.pid), "bundle": c.bundle ?? ""]
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "takeoff.idle.\(c.pid)", content: content, trigger: nil))
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler handler: @escaping (UNNotificationPresentationOptions) -> Void) {
        handler([.banner])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler handler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let action = response.actionIdentifier
        DispatchQueue.main.async { [self] in
            defer { handler() }
            guard let pid = (info["pid"] as? Int).map({ pid_t($0) }),
                  let app = NSRunningApplication(processIdentifier: pid),
                  app.bundleIdentifier ?? "" == (info["bundle"] as? String ?? "") else { return }
            switch action {
            case "sleep":
                Freezer.shared.sleep(pid)
            case "quit":
                Freezer.shared.wake(pid)
                app.terminate()
            case "keep":
                kept.insert(pid)
                idleFor[pid] = nil
            default:
                break
            }
        }
    }
}
