import AppKit
import SwiftUI

enum Palette {
    /// Ice: a near-white with no hue cast, used for frost, highlights and the rim.
    static let ice = Color(red: 0.975, green: 0.98, blue: 0.985)
    static let expoOut = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.36)
}

/// A fine, static crystalline grain that makes the blur read as frosted ice rather than smoke.
enum FrostGrain {
    static let image: NSImage = {
        let side = 160
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                                   bitsPerSample: 8, samplesPerPixel: 2, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceWhite, bytesPerRow: side * 2, bitsPerPixel: 16)!
        let bytes = rep.bitmapData!
        var seed: UInt32 = 0x9E3779B9
        for i in 0..<(side * side) {
            seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
            bytes[i * 2] = UInt8(truncatingIfNeeded: seed)            // gray
            bytes[i * 2 + 1] = UInt8(truncatingIfNeeded: seed >> 8) % 46 // alpha 0-45
        }
        let image = NSImage(size: NSSize(width: side, height: side))
        image.addRepresentation(rep)
        return image
    }()
}

// MARK: - Liquid rim shape

/// A rounded rectangle whose perimeter is displaced along its normal by slow travelling waves,
/// plus a swell where the selection just landed and a softer one under the pointer.
struct LiquidShape: Shape {
    var time: Double
    var energy: Double
    var focus: CGPoint?
    var pointer: CGPoint?
    var radius: CGFloat = 30
    var samples = 360

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: 3, dy: 3)
        let rad = min(radius, r.width / 2, r.height / 2)
        var pts: [CGPoint] = []
        pts.reserveCapacity(samples)
        let tau = Double.pi * 2

        for i in 0..<samples {
            let s = Double(i) / Double(samples)
            let (p, n) = perimeter(r, rad, s)
            var d = 1.0 * sin(s * tau * 5 + time * 1.5)
                + 0.6 * sin(s * tau * 9 - time * 2.2)
                + 0.35 * sin(s * tau * 14 + time * 0.8)
            if let f = focus, energy > 0.001 {
                let dist = hypot(p.x - f.x, p.y - f.y)
                let g = exp(-(dist * dist) / (2 * 110 * 110))
                d += energy * g * (6.5 + 2.5 * sin(dist * 0.08 - time * 10))
            }
            if let q = pointer {
                let dist = hypot(p.x - q.x, p.y - q.y)
                d += 2.6 * exp(-(dist * dist) / (2 * 70 * 70))
            }
            pts.append(CGPoint(x: p.x + n.dx * d, y: p.y + n.dy * d))
        }

        var path = Path()
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        path.move(to: mid(pts[samples - 1], pts[0]))
        for i in 0..<samples {
            path.addQuadCurve(to: mid(pts[i], pts[(i + 1) % samples]), control: pts[i])
        }
        path.closeSubpath()
        return path
    }

    /// Point and outward normal at fraction `s` along a rounded rect's perimeter (y-down).
    private func perimeter(_ r: CGRect, _ rad: CGFloat, _ s: Double) -> (CGPoint, CGVector) {
        let w = r.width - 2 * rad, h = r.height - 2 * rad, arc = .pi * rad / 2
        var d = CGFloat(s) * (2 * w + 2 * h + 4 * arc)
        func corner(_ cx: CGFloat, _ cy: CGFloat, _ start: CGFloat, _ t: CGFloat) -> (CGPoint, CGVector) {
            let a = start + (t / arc) * (.pi / 2)
            return (CGPoint(x: cx + rad * cos(a), y: cy + rad * sin(a)), CGVector(dx: cos(a), dy: sin(a)))
        }
        if d < w { return (CGPoint(x: r.minX + rad + d, y: r.minY), CGVector(dx: 0, dy: -1)) }; d -= w
        if d < arc { return corner(r.maxX - rad, r.minY + rad, -.pi / 2, d) }; d -= arc
        if d < h { return (CGPoint(x: r.maxX, y: r.minY + rad + d), CGVector(dx: 1, dy: 0)) }; d -= h
        if d < arc { return corner(r.maxX - rad, r.maxY - rad, 0, d) }; d -= arc
        if d < w { return (CGPoint(x: r.maxX - rad - d, y: r.maxY), CGVector(dx: 0, dy: 1)) }; d -= w
        if d < arc { return corner(r.minX + rad, r.maxY - rad, .pi / 2, d) }; d -= arc
        if d < h { return (CGPoint(x: r.minX, y: r.maxY - rad - d), CGVector(dx: -1, dy: 0)) }; d -= h
        return corner(r.minX + rad, r.minY + rad, .pi, min(d, arc))
    }
}

// MARK: - Glass

struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .fullScreenUI
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .aqua)
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// Deep frost: a heavy behind-window blur, with Liquid Glass refraction layered on top where available.
struct GlassFill<S: Shape>: View {
    let shape: S
    var body: some View {
        ZStack {
            VisualEffect().clipShape(shape)
            if #available(macOS 26.0, *) {
                Color.clear.glassEffect(.regular, in: shape)
            }
        }
    }
}

struct LiquidBackdrop: View {
    @ObservedObject var model: SwitcherModel

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !model.visible)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let energy = model.energy(at: ctx.date)
            let shape = LiquidShape(time: t, energy: energy,
                                    focus: model.layout.center(model.selected), pointer: model.pointer)
            ZStack {
                GlassFill(shape: shape)
                    .shadow(color: .black.opacity(0.26), radius: 30, y: 16)
                // Milky ice body.
                shape.fill(Palette.ice.opacity(0.2))
                Image(nsImage: FrostGrain.image).resizable(resizingMode: .tile)
                    .blendMode(.overlay)
                    .clipShape(shape)
                    .allowsHitTesting(false)
                sheen(t).clipShape(shape)
                // Frozen rim glow, brighter right after a selection change.
                shape.stroke(Palette.ice.opacity(0.4 + 0.45 * energy), lineWidth: 5)
                    .blur(radius: 6)
                // Crisp specular edge whose highlight slowly circles the rim.
                shape.stroke(
                    AngularGradient(colors: [Palette.ice.opacity(0.95), Palette.ice.opacity(0.25), Palette.ice.opacity(0.05),
                                             Palette.ice.opacity(0.35), Palette.ice.opacity(0.8), Palette.ice.opacity(0.95)],
                                    center: .center, angle: .degrees(t * 22)),
                    lineWidth: 1.2)
            }
        }
    }

    /// Slow drifting light through the ice: white, no hue.
    private func sheen(_ t: Double) -> some View {
        Canvas { ctx, size in
            for k in 0..<3 {
                let fk = Double(k)
                let x = size.width * (0.5 + 0.4 * sin(t * 0.21 + fk * 2.1))
                let y = size.height * (0.5 + 0.35 * cos(t * 0.17 + fk * 1.3))
                let r = max(size.width, size.height) * 0.36
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r * 0.6, width: 2 * r, height: 1.2 * r)),
                         with: .radialGradient(Gradient(colors: [Palette.ice.opacity(0.22), .clear]),
                                               center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
            }
        }
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
    }
}

// MARK: - Tiles

struct TileView: View {
    let item: WindowItem
    let thumb: NSImage?
    let selected: Bool
    let layout: GridLayout
    let ns: Namespace.ID

    var body: some View {
        ZStack {
            if selected {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(red: 0.1, green: 0.11, blue: 0.12).opacity(0.07))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(LinearGradient(colors: [Palette.ice, Palette.ice.opacity(0.15)],
                                                         startPoint: .top, endPoint: .bottom), lineWidth: 1.2))
                    .shadow(color: Palette.ice.opacity(0.9), radius: 1, y: 1)
                    .matchedGeometryEffect(id: "droplet", in: ns)
            }
            content.padding(layout.thumbs ? 10 : 18)
        }
        .frame(width: layout.cell.width, height: layout.cell.height)
        .scaleEffect(selected ? 1 : 0.965)
        .opacity(item.isMinimized || item.isHidden ? 0.55 : (selected ? 1 : 0.9))
        .contentShape(Rectangle())
    }

    @ViewBuilder private var content: some View {
        if layout.thumbs && thumb == nil {
            // No preview available (app without windows, or capture pending): a single centred icon.
            Image(nsImage: item.icon).resizable().interpolation(.high).frame(width: 64, height: 64)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if layout.thumbs {
            ZStack(alignment: .bottomLeading) {
                Image(nsImage: thumb!).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Image(nsImage: item.icon).resizable().frame(width: 30, height: 30)
                    .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
                    .offset(x: -6, y: 6)
            }
        } else {
            Image(nsImage: item.icon).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
        }
    }
}

struct CaptionView: View {
    let item: WindowItem?

    private var meta: String {
        guard let item else { return "" }
        var parts = [item.appName.uppercased()]
        if item.axWindow == nil { parts.append("NO WINDOWS") }
        if item.isMinimized { parts.append("MINIMIZED") }
        if item.isHidden { parts.append("HIDDEN") }
        return parts.joined(separator: "  ·  ")
    }

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item?.displayTitle ?? " ")
                    .font(.system(size: 16, weight: .medium, design: .serif))
                    .lineLimit(1).truncationMode(.middle)
                Text(meta)
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .tracking(1.3)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .id(item?.id)
            .transition(.opacity)
            Spacer(minLength: 10)
            Text("⌘W close   ⌘M min   ⌘Q quit   esc")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.tertiary)
                .fixedSize()
        }
        .animation(.easeOut(duration: 0.16), value: item?.id)
    }
}

// MARK: - Root

struct SwitcherView: View {
    static let outer: CGFloat = 44
    @ObservedObject var model: SwitcherModel
    @Namespace private var ns

    var body: some View {
        let L = model.layout
        VStack(spacing: GridLayout.gap) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(L.cell.width), spacing: L.spacing), count: L.columns),
                      alignment: .leading, spacing: L.spacing) {
                ForEach(Array(model.items.enumerated()), id: \.element.id) { i, item in
                    TileView(item: item, thumb: item.windowID.flatMap { model.thumbs[$0] },
                             selected: i == model.selected, layout: L, ns: ns)
                        .opacity(model.visible ? 1 : 0)
                        .offset(y: model.visible ? 0 : 8)
                        .animation(Palette.expoOut.delay(model.visible ? Double(min(i, 14)) * 0.016 : 0),
                                   value: model.visible)
                        .onHover { if $0 { model.hover(i) } }
                        .onTapGesture { model.onActivate?(i) }
                }
            }
            .frame(width: L.gridSize.width, height: L.gridSize.height, alignment: .topLeading)
            .frame(width: L.innerWidth)

            CaptionView(item: model.selectedItem)
                .frame(width: L.innerWidth, height: GridLayout.captionH)
        }
        .padding(GridLayout.pad)
        .frame(width: L.panelSize.width, height: L.panelSize.height, alignment: .top)
        .background(LiquidBackdrop(model: model))
        .coordinateSpace(name: "glass")
        .onContinuousHover(coordinateSpace: .named("glass")) { model.pointerPhase($0) }
        .scaleEffect(model.visible ? 1 : 0.94)
        .blur(radius: model.visible ? 0 : 12)
        .opacity(model.visible ? 1 : 0)
        .animation(model.visible ? Palette.expoOut : .easeOut(duration: 0.12), value: model.visible)
        .padding(Self.outer)
    }
}

// MARK: - Onboarding

final class PermissionState: ObservableObject {
    @Published var accessibility = AXIsProcessTrusted()
    @Published var screen = CGPreflightScreenCaptureAccess()
    @Published var tapRunning = false

    func refresh() {
        let ax = AXIsProcessTrusted(), sc = CGPreflightScreenCaptureAccess()
        if ax != accessibility { accessibility = ax }
        if sc != screen { screen = sc }
    }
}

struct OnboardingView: View {
    @ObservedObject var state: PermissionState

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Meniscus").font(.system(size: 30, weight: .semibold, design: .serif))
                Text("Every window, one ⌘Tab away.")
                    .font(.system(size: 14, design: .serif)).foregroundStyle(.secondary)
            }
            VStack(spacing: 10) {
                row("Accessibility", "Required. Lets Meniscus catch ⌘Tab and raise the exact window you pick.",
                    granted: state.accessibility) {
                    let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                    _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
                    open("Privacy_Accessibility")
                }
                row("Screen Recording", "Optional. Shows a live preview of each window. Takes effect after relaunch.",
                    granted: state.screen) {
                    _ = CGRequestScreenCaptureAccess()
                    open("Privacy_ScreenCapture")
                }
            }
            Text(state.tapRunning ? "READY  ·  HOLD ⌘ AND PRESS TAB" : "WAITING FOR ACCESSIBILITY")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .tracking(1.4)
                .foregroundStyle(state.tapRunning ? Color.primary : .secondary)
        }
        .padding(30)
        .frame(width: 460)
    }

    private func row(_ title: String, _ detail: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Circle().fill(granted ? Color.primary : Color.secondary.opacity(0.35)).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .medium, design: .serif))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if granted {
                Text("GRANTED").font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(.secondary)
            } else {
                Button("Grant", action: action).controlSize(.regular)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.primary.opacity(0.04)))
    }

    private func open(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}
