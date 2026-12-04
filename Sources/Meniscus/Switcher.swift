import AppKit
import SwiftUI

// MARK: - Layout

struct GridLayout {
    static let pad: CGFloat = 22
    static let captionH: CGFloat = 46
    static let gap: CGFloat = 16
    static let minInner: CGFloat = 400

    var columns = 1
    var rows = 1
    var cell = CGSize(width: 104, height: 104)
    var spacing: CGFloat = 6
    var thumbs = false

    var gridSize: CGSize {
        CGSize(width: CGFloat(columns) * cell.width + CGFloat(columns - 1) * spacing,
               height: CGFloat(rows) * cell.height + CGFloat(rows - 1) * spacing)
    }
    var innerWidth: CGFloat { max(gridSize.width, Self.minInner) }
    var panelSize: CGSize {
        CGSize(width: innerWidth + 2 * Self.pad,
               height: gridSize.height + Self.gap + Self.captionH + 2 * Self.pad)
    }
    var windowSize: CGSize {
        CGSize(width: panelSize.width + 2 * SwitcherView.outer, height: panelSize.height + 2 * SwitcherView.outer)
    }
    /// Centre of tile `i` in the glass panel's coordinate space.
    func center(_ i: Int) -> CGPoint {
        let c = i % max(columns, 1), r = i / max(columns, 1)
        let ox = Self.pad + (innerWidth - gridSize.width) / 2
        return CGPoint(x: ox + CGFloat(c) * (cell.width + spacing) + cell.width / 2,
                       y: Self.pad + CGFloat(r) * (cell.height + spacing) + cell.height / 2)
    }
}

// MARK: - Model

final class SwitcherModel: ObservableObject {
    @Published var items: [WindowItem] = []
    @Published var selected = 0
    @Published var visible = false
    @Published var thumbs: [CGWindowID: NSImage] = [:]
    @Published var layout = GridLayout()
    @Published var pointer: CGPoint?
    @Published var accents: [NSColor]?

    var lastImpulse = Date.distantPast
    var onActivate: ((Int) -> Void)?
    private var hoverArmed = false
    private var hoverOrigin: CGPoint?

    var selectedItem: WindowItem? { items.indices.contains(selected) ? items[selected] : nil }

    /// Ripple energy: 1 at the moment of a selection change, decaying to 0.
    func energy(at date: Date) -> Double { exp(-max(0, date.timeIntervalSince(lastImpulse)) * 3.0) }

    func select(_ i: Int) {
        guard items.indices.contains(i), i != selected else { return }
        lastImpulse = Date()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { selected = i }
    }

    func resetHover() { hoverArmed = false; hoverOrigin = nil; pointer = nil }

    /// Hover only selects once the mouse has actually moved, so the panel opening under a
    /// resting cursor never steals the selection.
    func pointerPhase(_ phase: HoverPhase) {
        switch phase {
        case .active(let p):
            pointer = p
            if let o = hoverOrigin {
                if hypot(p.x - o.x, p.y - o.y) > 6 { hoverArmed = true }
            } else { hoverOrigin = p }
        case .ended:
            pointer = nil
        }
    }

    func hover(_ i: Int) { if hoverArmed { select(i) } }
}

// MARK: - Panel

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class SwitcherPanel: NSPanel {
    init(view: NSView) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .popUpMenu
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        contentView = view
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - Controller

final class SwitcherController {
    let model = SwitcherModel()
    /// Read and written synchronously by the event tap; everything else runs async on main, in order.
    var isActive = false

    private var panel: SwitcherPanel!
    private var host: FirstMouseHostingView<SwitcherView>!
    private var showWork: DispatchWorkItem?
    private var pendingDelta = 1
    private var panelShown = false

    func setup() {
        host = FirstMouseHostingView(rootView: SwitcherView(model: model))
        panel = SwitcherPanel(view: host)
        model.onActivate = { [weak self] i in
            self?.model.selected = i
            self?.commit()
        }
    }

    /// Called from the event tap on the first Cmd+Tab.
    func begin(reverse: Bool) {
        isActive = true
        pendingDelta = reverse ? -1 : 1
        DispatchQueue.main.async { self.load() }
    }

    private func load() {
        if let front = NSWorkspace.shared.frontmostApplication {
            WindowIndex.shared.stampFocusedWindow(of: front.processIdentifier)
        }
        // Pick up any window opened on another Space since the last index pass.
        WindowIndex.shared.refresh { [weak self] in self?.refresh() }
        let items = WindowService.list(includeWindowless: Prefs.windowless)
        guard !items.isEmpty else { isActive = false; return }
        model.items = items
        model.selected = ((pendingDelta % items.count) + items.count) % items.count
        model.lastImpulse = Date()
        applyLayout()
        loadThumbnails()
        // A quick tap-and-release switches without ever flashing the panel.
        let work = DispatchWorkItem { [weak self] in self?.present() }
        showWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.11, execute: work)
    }

    func step(_ delta: Int) {
        let n = model.items.count
        guard n > 0 else { return }
        model.select(((model.selected + delta) % n + n) % n)
        if !panelShown { showWork?.cancel(); present() }
    }

    func handleKey(_ code: Int) {
        switch code {
        case 53: cancel()                              // esc
        case 36, 76, 49: commit()                      // return, enter, space
        case 123: step(-1)                             // left
        case 124: step(1)                              // right
        case 125: step(model.layout.columns)           // down
        case 126: step(-model.layout.columns)          // up
        case 13: act(WindowService.close)              // W
        case 46: act(WindowService.minimize)           // M
        case 4: act(WindowService.hide)                // H
        case 12: act(WindowService.quit)               // Q
        default: break
        }
    }

    func commit() {
        showWork?.cancel()
        let item = model.selectedItem
        dismiss()
        if let item { WindowService.focus(item) }
    }

    func cancel() {
        showWork?.cancel()
        dismiss()
    }

    func demo() {
        begin(reverse: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            if let n = self?.panel.windowNumber { print("panel-window \(n)"); fflush(stdout) }
        }
        Timer.scheduledTimer(withTimeInterval: 1.4, repeats: true) { [weak self] _ in self?.step(1) }
    }

    // MARK: private

    private func act(_ action: (WindowItem) -> Void) {
        guard let item = model.selectedItem else { return }
        action(item)
        model.lastImpulse = Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.refresh() }
    }

    private func refresh() {
        guard isActive else { return }
        let keep = model.selected
        let keepID = model.selectedItem?.id
        let items = WindowService.list(includeWindowless: Prefs.windowless)
        guard !items.isEmpty else { cancel(); return }
        if items.map(\.id) == model.items.map(\.id) { return }
        model.items = items
        model.selected = items.firstIndex { $0.id == keepID } ?? min(keep, items.count - 1)
        applyLayout()
        position()
        loadThumbnails()
    }

    private func present() {
        guard isActive, !panelShown else { return }
        panelShown = true
        model.resetHover()
        position()
        if Prefs.matchWallpaper {
            Wallpaper.accents(for: screen) { [weak self] colors in self?.model.accents = colors }
        }
        panel.orderFrontRegardless()
        DispatchQueue.main.async { self.model.visible = true }
    }

    private func dismiss() {
        isActive = false
        guard panelShown else { return }
        panelShown = false
        model.visible = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
            guard let self, !self.panelShown else { return }
            self.panel.orderOut(nil)
        }
    }

    private var screen: NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private func applyLayout() {
        let thumbs = Prefs.previews && Thumbnails.allowed
        var L = GridLayout()
        L.thumbs = thumbs
        L.cell = thumbs ? CGSize(width: 212, height: 150) : CGSize(width: 104, height: 104)
        L.spacing = thumbs ? 10 : 6
        let maxW = screen.visibleFrame.width * 0.86 - 2 * (GridLayout.pad + SwitcherView.outer)
        let maxCols = max(1, Int((maxW + L.spacing) / (L.cell.width + L.spacing)))
        L.columns = max(1, min(model.items.count, maxCols))
        L.rows = Int(ceil(Double(model.items.count) / Double(L.columns)))
        model.layout = L
        let size = L.windowSize
        host.frame = CGRect(origin: .zero, size: size)
        panel.setContentSize(size)
    }

    private func position() {
        let f = screen.frame
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: (f.midX - size.width / 2).rounded(),
                                     y: (f.midY - size.height / 2 + f.height * 0.04).rounded()))
    }

    private func loadThumbnails() {
        guard model.layout.thumbs else { return }
        let ids = model.items.compactMap(\.windowID)
        for id in ids where model.thumbs[id] == nil {
            if let cached = Thumbnails.cache[id] { model.thumbs[id] = NSImage(cgImage: cached, size: .zero) }
        }
        Thumbnails.capture(ids: ids, maxSize: CGSize(width: 200, height: 130)) { [weak self] id, image in
            self?.model.thumbs[id] = NSImage(cgImage: image, size: .zero)
        }
    }
}

// MARK: - Global Cmd+Tab interception

final class HotkeyTap {
    private var tap: CFMachPort?
    private let controller: SwitcherController
    var isRunning: Bool { tap != nil }

    init(controller: SwitcherController) { self.controller = controller }

    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(mask), callback: hotkeyCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        self.tap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        Private.setNativeSwitcher(enabled: false)
        return true
    }

    fileprivate func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        }
        let flags = event.flags
        let cmd = flags.contains(.maskCommand)
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
        let c = controller

        switch type {
        case .keyDown:
            if code == 48 && cmd && !flags.contains(.maskControl) && !flags.contains(.maskAlternate) {
                let back = flags.contains(.maskShift)
                if c.isActive {
                    DispatchQueue.main.async { c.step(back ? -1 : 1) }
                } else {
                    c.begin(reverse: back)
                }
                return nil
            }
            if c.isActive {
                DispatchQueue.main.async { c.handleKey(code) }
                return nil
            }
        case .keyUp:
            if c.isActive { return nil }
        case .flagsChanged:
            if c.isActive && !cmd {
                c.isActive = false
                DispatchQueue.main.async { c.commit() }
            }
        default:
            break
        }
        return pass
    }
}

private func hotkeyCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                            refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    return Unmanaged<HotkeyTap>.fromOpaque(refcon).takeUnretainedValue().handle(type, event)
}
