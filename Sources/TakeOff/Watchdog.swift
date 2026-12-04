import AppKit
import Darwin

/// Pid of the helper, a plain C global so the termination signal handlers can read it.
private var watchdogPID: pid_t = 0

/// A second copy of this executable, started as `TakeOff --watchdog <parent pid>`. It shows no UI.
/// If TakeOff dies without cleaning up (crash, kill -9) it re-enables the system Cmd+Tab and
/// resumes every app listed in the sleeping state file, then exits.
enum Watchdog {
    /// Starts the helper once per run.
    static func launch() {
        guard watchdogPID == 0, let exe = Bundle.main.executableURL else { return }
        let helper = Process()
        helper.executableURL = exe
        helper.arguments = ["--watchdog", String(getpid())]
        helper.standardInput = FileHandle.nullDevice
        helper.standardOutput = FileHandle.nullDevice
        do {
            try helper.run()
            watchdogPID = helper.processIdentifier
        } catch {
            FileHandle.standardError.write(Data("takeoff: watchdog failed to start: \(error)\n".utf8))
        }
    }

    /// A clean quit has already restored everything, so the helper is stopped instead of repeating it.
    /// Async-signal-safe.
    static func stop() {
        if watchdogPID > 0 { kill(watchdogPID, SIGTERM) }
    }

    /// Entry point of the helper process. Never returns.
    static func run(parent: pid_t) -> Never {
        guard parent > 1, kill(parent, 0) == 0 else { exit(0) }   // parent already gone: nothing to guard
        let source = DispatchSource.makeProcessSource(identifier: parent, eventMask: .exit, queue: .main)
        source.setEventHandler { restore(parent) }
        source.resume()
        // The parent may have died between the check above and the source being armed.
        if kill(parent, 0) != 0 { restore(parent) }
        dispatchMain()
    }

    private static func restore(_ parent: pid_t) -> Never {
        Private.setNativeSwitcher(enabled: true)
        let pids = SleepState.read()
        for pid in pids { kill(pid, SIGCONT) }
        SleepState.write([])
        FileHandle.standardError.write(Data(
            "takeoff-watchdog: parent \(parent) exited, system switcher restored, \(pids.count) pids resumed\n".utf8))
        exit(0)
    }
}
