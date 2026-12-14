import AppKit
import SwiftUI

// MARK: - Прозрачная панель поверх всех окон

final class OverlayPanel: NSPanel {
    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .screenSaver
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    static var activeScreen: NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }
}

/// Размытая подложка «как у системных индикаторов».
struct BlurBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var cornerRadius: CGFloat = 20

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        v.maskImage = Self.mask(cornerRadius)
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        v.material = material
        v.maskImage = Self.mask(cornerRadius)
    }

    static func mask(_ r: CGFloat) -> NSImage {
        let size = NSSize(width: r * 2 + 1, height: r * 2 + 1)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        image.resizingMode = .stretch
        return image
    }
}

// MARK: - Подсказка внизу экрана

final class HUDModel: ObservableObject {
    @Published var symbol = "checkmark"
    @Published var title = ""
    @Published var level: Double?
    @Published var icon: NSImage?
    @Published var visible = false
}

struct HUDView: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        VStack(spacing: 10) {
            Group {
                if let icon = model.icon {
                    Image(nsImage: icon).resizable().interpolation(.high).frame(width: 52, height: 52)
                } else {
                    Image(systemName: model.symbol)
                        .font(.system(size: 34, weight: .medium))
                        .symbolRenderingMode(.hierarchical)
                        .frame(height: 44)
                }
            }
            Text(model.title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
            if let level = model.level {
                LevelBar(value: level).frame(width: 130, height: 6)
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .frame(minWidth: 168)
        .background(BlurBackground(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .scaleEffect(model.visible ? 1 : 0.9)
        .opacity(model.visible ? 1 : 0)
        .animation(.spring(response: 0.28, dampingFraction: 0.8), value: model.visible)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}

struct LevelBar: View {
    var value: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.18))
                Capsule().fill(.primary.opacity(0.85)).frame(width: geo.size.width * max(0, min(1, value)))
            }
        }
        .animation(.easeOut(duration: 0.12), value: value)
    }
}

final class HUD {
    static let shared = HUD()

    private let model = HUDModel()
    private lazy var panel: OverlayPanel = {
        let p = OverlayPanel(size: NSSize(width: 320, height: 170))
        p.contentView = NSHostingView(rootView: HUDView(model: model))
        return p
    }()
    private var hideWork: DispatchWorkItem?

    func hide() {
        hideWork?.cancel()
        model.visible = false
    }

    /// sticky — не скрывать автоматически (например, пока Grok работает).
    func show(symbol: String, title: String, level: Double? = nil, icon: NSImage? = nil, sticky: Bool = false) {
        model.symbol = symbol
        model.title = title
        model.level = level
        model.icon = icon

        let screen = OverlayPanel.activeScreen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: screen.midX - panel.frame.width / 2, y: screen.minY + 90))
        panel.orderFrontRegardless()
        model.visible = true

        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.model.visible = false }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (sticky ? 30 : level == nil ? 1.1 : 1.4), execute: work)
    }
}

// MARK: - Рисование: след пальца и результат

final class DrawingModel: ObservableObject {
    enum State: Equatable { case drawing, matched, failed }
    @Published var points: [CGPoint] = []
    @Published var state: State = .drawing
    @Published var title = ""
    @Published var symbol = "checkmark"
    @Published var icon: NSImage?
    @Published var visible = false
}

struct DrawingOverlayView: View {
    @ObservedObject var model: DrawingModel

    var body: some View {
        VStack(spacing: 14) {
            StrokeCanvas(points: model.points, color: strokeColor, lineWidth: 7, showStart: false)
                .frame(width: 200, height: 160)

            HStack(spacing: 8) {
                switch model.state {
                case .drawing:
                    Text(L("Рисуйте…", "Draw…")).foregroundStyle(.secondary)
                case .matched:
                    if let icon = model.icon {
                        Image(nsImage: icon).resizable().frame(width: 22, height: 22)
                    } else {
                        Image(systemName: model.symbol)
                    }
                    Text(model.title)
                case .failed:
                    Image(systemName: "questionmark.circle")
                    Text(L("Жест не распознан", "Gesture not recognized"))
                }
            }
            .font(.system(size: 14, weight: .semibold))
            .frame(height: 24)
        }
        .padding(22)
        .background(BlurBackground(cornerRadius: 30))
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .scaleEffect(model.visible ? 1 : 0.94)
        .opacity(model.visible ? 1 : 0)
        .animation(.spring(response: 0.3, dampingFraction: 0.82), value: model.visible)
        .animation(.easeOut(duration: 0.2), value: model.state)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var strokeColor: Color {
        switch model.state {
        case .drawing: .accentColor
        case .matched: .green
        case .failed: .secondary
        }
    }
}

/// Рисует линию в координатах тачпада (y вверх), вписывая её в рамку.
struct StrokeCanvas: View {
    var points: [CGPoint]
    var color: Color = .accentColor
    var lineWidth: CGFloat = 4
    var showStart = true

    var body: some View {
        Canvas { ctx, size in
            let pts = Self.fit(points, in: CGRect(origin: .zero, size: size).insetBy(dx: lineWidth, dy: lineWidth))
            guard pts.count > 1 else { return }
            var path = Path()
            path.addLines(pts)
            ctx.stroke(path, with: .color(color),
                       style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            if showStart, let first = pts.first {
                let r = lineWidth * 1.1
                ctx.fill(Path(ellipseIn: CGRect(x: first.x - r, y: first.y - r, width: r * 2, height: r * 2)),
                         with: .color(color))
            }
        }
    }

    static func fit(_ pts: [CGPoint], in rect: CGRect) -> [CGPoint] {
        guard let minX = pts.map(\.x).min(), let maxX = pts.map(\.x).max(),
              let minY = pts.map(\.y).min(), let maxY = pts.map(\.y).max() else { return [] }
        let w = max(maxX - minX, 0.0001), h = max(maxY - minY, 0.0001)
        let scale = min(rect.width / w, rect.height / h)
        let ox = rect.midX - w * scale / 2, oy = rect.midY - h * scale / 2
        return pts.map { CGPoint(x: ox + ($0.x - minX) * scale, y: oy + (maxY - $0.y) * scale) }
    }
}

final class DrawingOverlay {
    static let shared = DrawingOverlay()

    private let model = DrawingModel()
    private lazy var panel: OverlayPanel = {
        let p = OverlayPanel(size: NSSize(width: 300, height: 300))
        p.contentView = NSHostingView(rootView: DrawingOverlayView(model: model))
        return p
    }()
    private var hideWork: DispatchWorkItem?

    private var enabled: Bool { ConfigStore.shared.settings.showHUD }

    func begin() {
        guard enabled else { return }
        hideWork?.cancel()
        model.points = []
        model.state = .drawing
        let screen = OverlayPanel.activeScreen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: screen.midX - 150, y: screen.midY - 150))
        panel.orderFrontRegardless()
        model.visible = true
    }

    func update(_ points: [CGPoint]) {
        guard enabled else { return }
        model.points = points
    }

    func finish(gesture: DrawGesture?) {
        guard enabled else { return }
        if let g = gesture {
            model.state = .matched
            model.title = g.action.isNone ? g.name : g.action.title
            model.symbol = g.action.symbol
            model.icon = g.action.appIcon
        } else {
            model.state = .failed
        }
        scheduleHide(after: gesture == nil ? 0.9 : 0.7)
    }

    func cancel() {
        guard enabled else { return }
        scheduleHide(after: 0)
    }

    private func scheduleHide(after delay: Double) {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.model.visible = false }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}
