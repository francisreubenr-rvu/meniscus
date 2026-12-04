import AppKit
import Darwin

// MARK: - Frozen pids in plain C memory

/// Every pid currently stopped, mirrored here so the termination signal handlers can resume them
/// without locks or allocation.
private let frozenSlots = 4096
private let frozenBuffer = UnsafeMutablePointer<Int32>.allocate(capacity: frozenSlots)
private var frozenCount: Int32 = 0

/// The same list on disk, for the watchdog to resume after a crash.
enum SleepState {
    static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TakeOff/sleeping.json")
    }

    static func read() -> [pid_t] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([pid_t].self, from: data)) ?? []
    }

    static func write(_ pids: [pid_t]) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(pids).write(to: url, options: .atomic)
    }
}

// MARK: - Sleep and wake

/// Sleep is SIGSTOP on the app and every process below it; wake is SIGCONT on the same set.
/// The app keeps its memory and resumes exactly where it stopped.
final class Freezer {
    static let shared = Freezer()

    private let lock = NSLock()
    /// App pid -> every pid stopped with it (the app first, then its descendants).
    private var frozen: [pid_t: [pid_t]] = [:]

    private init() { frozenCount = 0 }

    var sleeping: Set<pid_t> {
        lock.lock(); defer { lock.unlock() }
        return Set(frozen.keys)
    }

    func isSleeping(_ pid: pid_t) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return frozen[pid] != nil
    }

    /// Call once at launch: resumes anything a crashed run left stopped, then watches app lifecycle.
    func start() {
        for pid in SleepState.read() { kill(pid, SIGCONT) }
        SleepState.write([])
        let center = NSWorkspace.shared.notificationCenter
        // An app that comes to the front by any route (Dock, click) must not be frozen.
        center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.wake(app.processIdentifier)
        }
        center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let self,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self.lock.lock(); self.frozen.removeValue(forKey: app.processIdentifier); self.lock.unlock()
            self.persist()
        }
    }

    private static let neverFreeze: Set<String> = [
        "Finder", "Dock", "WindowServer", "loginwindow", "SystemUIServer", "ControlCenter", "TakeOff",
    ]

    /// Never the frontmost app, TakeOff, the system's own processes, or any com.apple.* app.
    static func canSleep(_ app: NSRunningApplication) -> Bool {
        let pid = app.processIdentifier
        guard app.activationPolicy == .regular, !app.isTerminated, pid > 1, pid != getpid(),
              pid != NSWorkspace.shared.frontmostApplication?.processIdentifier else { return false }
        if let id = app.bundleIdentifier, id.hasPrefix("com.apple.") { return false }
        if let name = app.localizedName, neverFreeze.contains(name) { return false }
        if let exe = app.executableURL?.lastPathComponent, neverFreeze.contains(exe) { return false }
        return true
    }

    /// Sleeps the app if the rules allow it. Returns whether it is now asleep.
    @discardableResult
    func sleep(_ pid: pid_t) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid), Self.canSleep(app) else { return false }
        return isSleeping(pid) || freeze(pid)
    }

    /// Stops the process tree rooted at `pid`. Callers apply `canSleep` first.
    @discardableResult
    func freeze(_ pid: pid_t) -> Bool {
        let tree = Insights.tree(of: pid, children: Insights.childMap())
        guard kill(pid, SIGSTOP) == 0 else { return false }
        for p in tree.dropFirst() { kill(p, SIGSTOP) }
        lock.lock(); frozen[pid] = tree; lock.unlock()
        persist()
        return true
    }

    /// Resumes the app and everything stopped with it. Returns whether it was asleep.
    @discardableResult
    func wake(_ pid: pid_t) -> Bool {
        lock.lock(); let tree = frozen.removeValue(forKey: pid); lock.unlock()
        guard let tree else { return false }
        for p in tree.reversed() { kill(p, SIGCONT) }
        persist()
        return true
    }

    func wakeAll() {
        for pid in sleeping { wake(pid) }
    }

    /// Async-signal-safe: reads only plain C memory. For the SIGTERM, SIGINT and SIGHUP handlers.
    static func emergencyWake() {
        var i: Int32 = 0
        while i < frozenCount {
            kill(frozenBuffer[Int(i)], SIGCONT)
            i += 1
        }
    }

    private func persist() {
        lock.lock(); let all = frozen.values.flatMap { $0 }; lock.unlock()
        let n = min(all.count, frozenSlots)
        frozenCount = 0
        for i in 0..<n { frozenBuffer[i] = all[i] }
        frozenCount = Int32(n)
        SleepState.write(all)
    }
}
