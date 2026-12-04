import AppKit
import Carbon
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = SwitcherController()
    lazy var tap = HotkeyTap(controller: controller)
    let permissions = PermissionState()
    var statusItem: NSStatusItem!
    var onboarding: NSWindow?
    var pollTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.setup()
        buildStatusItem()

        if CommandLine.arguments.contains("--demo") {
            controller.demo()
            return
        }

        permissions.tapRunning = AXIsProcessTrusted() && tap.start()
        if permissions.tapRunning { startTracking() } else { showOnboarding() }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
    }

    private var tracking = false

    /// Watches focus in every app (true most-recently-used order) and keeps other-Space windows indexed.
    private func startTracking() {
        guard !tracking else { return }
        tracking = true
        let index = WindowIndex.shared
        index.seedFromStackingOrder()
        NSWorkspace.shared.runningApplications.forEach(index.observe)
        index.refresh()

        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            index.observe(app)
            index.stampFocusedWindow(of: app.processIdentifier)
        }
        center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                index.observe(app)
                index.refresh()
            }
        }
        center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            index.forget(app.processIdentifier)
        }
        center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
            Wallpaper.invalidate()
            index.refresh()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Private.setNativeSwitcher(enabled: true)
    }

    private var secureInput = false

    private func poll() {
        permissions.refresh()
        if !permissions.tapRunning && permissions.accessibility {
            permissions.tapRunning = tap.start()
            if permissions.tapRunning { startTracking() }
        }
        // Accessibility revoked while running: the tap is dead, so give ⌘Tab back to the system.
        if permissions.tapRunning && !permissions.accessibility {
            tap.stop()
            permissions.tapRunning = false
            secureInput = false
            showOnboarding()
        }
        // While any app holds Secure Event Input (password fields, Terminal secure keyboard entry)
        // the tap receives no keys, so the system switcher takes over until it is released.
        guard permissions.tapRunning else { return }
        let secure = IsSecureEventInputEnabled()
        if secure != secureInput {
            secureInput = secure
            Private.setNativeSwitcher(enabled: secure)
        }
    }

    // MARK: menu bar

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "arrow.2.circlepath", accessibilityDescription: "Volta")
        image?.isTemplate = true
        statusItem.button?.image = image
        rebuildMenu()
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        let header = NSMenuItem(title: "Volta", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())
        menu.addItem(toggle("Window previews", Prefs.previews, #selector(togglePreviews)))
        menu.addItem(toggle("Include apps without windows", Prefs.windowless, #selector(toggleWindowless)))
        menu.addItem(toggle("Match wallpaper", Prefs.matchWallpaper, #selector(toggleWallpaper)))
        menu.addItem(toggle("Show usage stats", Prefs.insights, #selector(toggleInsights)))
        menu.addItem(toggle("Group by app", Prefs.groupByApp, #selector(toggleGroup)))
        menu.addItem(toggle("Launch at login", SMAppService.mainApp.status == .enabled, #selector(toggleLogin)))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Permissions…", action: #selector(showOnboarding), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Quit Volta", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
    }

    private func toggle(_ title: String, _ on: Bool, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = on ? .on : .off
        return item
    }

    @objc private func togglePreviews() {
        Prefs.previews.toggle()
        if Prefs.previews && !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }
        rebuildMenu()
    }

    @objc private func toggleWallpaper() {
        Prefs.matchWallpaper.toggle()
        rebuildMenu()
    }

    @objc private func toggleInsights() {
        Prefs.insights.toggle()
        rebuildMenu()
    }

    @objc private func toggleGroup() {
        Prefs.groupByApp.toggle()
        rebuildMenu()
    }

    @objc private func toggleWindowless() {
        Prefs.windowless.toggle()
        rebuildMenu()
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        if service.status == .enabled { try? service.unregister() } else { try? service.register() }
        rebuildMenu()
    }

    @objc func showOnboarding() {
        if onboarding == nil {
            let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: OnboardingView(state: permissions))
            window.center()
            onboarding = window
        }
        NSApp.activate()
        onboarding?.makeKeyAndOrderFront(nil)
    }
}

// A previous crash can leave the system switcher disabled; restore it until our tap is live.
Private.setNativeSwitcher(enabled: true)

// Restore the system switcher if we are killed rather than quit.
for sig in [SIGTERM, SIGINT, SIGHUP] {
    signal(sig) { _ in
        Private.setNativeSwitcher(enabled: true)
        exit(0)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
