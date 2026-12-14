import AppKit
import QuartzCore
import SwiftUI

/// Демо-режим для записи видео: в углу экрана — маленький тачпад, на котором видны пальцы,
/// активная зона, след рисунка, зажатая клавиша и подпись «что сделали → что произошло».
final class DemoOverlay {
    static let shared = DemoOverlay()

    enum Zone: Equatable {
        case corner(Corner)
        case edge(Edge)
        case drawing
    }

    private static let defaultsKey = "demoMode"
    private let model = DemoModel()
    private var panel: OverlayPanel?
    private var captionWork: DispatchWorkItem?

    private(set) var isOn = UserDefaults.standard.bool(forKey: DemoOverlay.defaultsKey)

    func setOn(_ on: Bool) {
        isOn = on
        UserDefaults.standard.set(on, forKey: Self.defaultsKey)
        if on { show() } else { hide() }
    }

    func restoreIfNeeded() { if isOn { show() } }

    // MARK: Поток касаний (главный поток)

    func feed(_ touches: [TouchPoint], device: Int) {
        guard isOn else { return }
        let aspect = MultitouchManager.shared.aspect(for: device)
        if abs(model.aspect - aspect) > 0.01 { model.aspect = aspect }

        let down = touches.filter(\.isDown)
        let now = CACurrentMediaTime()
        model.fingers = down.map { CGPoint(x: $0.x, y: $0.y) }
        if down.count == 1 {
            let p = CGPoint(x: down[0].x, y: down[0].y)
            if let last = model.trail.last, hypot(last.point.x - p.x, last.point.y - p.y) < 0.003 {
                // стоим на месте — след не удлиняем
            } else {
                model.trail.append(.init(point: p, time: now))
                if model.trail.count > 400 { model.trail.removeFirst(model.trail.count - 400) }
            }
        } else if down.count > 1 {
            model.trail.removeAll()
        }
        model.lastTouch = down.isEmpty ? model.lastTouch : now
        let held = ConfigStore.shared.settings.drawingModifier.isHeld
        if held != model.modifierHeld { model.modifierHeld = held }
    }

    // MARK: События движка жестов

    func zone(_ zone: Zone?) {
        guard isOn, model.zone != zone else { return }
        if zone == .drawing { model.trail.removeAll() }
        // Рисунок держим на экране ещё немного после отрыва пальца.
        if zone == nil, model.zone == .drawing { model.keepTrailUntil = CACurrentMediaTime() + 1.4 }
        model.zone = zone
    }

    /// Подпись под тачпадом: trigger — что сделал палец, title — что произошло.
    func caption(_ trigger: String, _ title: String, symbol: String, icon: NSImage? = nil, failed: Bool = false) {
        guard isOn else { return }
        model.caption = .init(trigger: trigger, title: title, symbol: symbol, icon: icon, failed: failed)
        captionWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.model.caption = nil }
        captionWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6, execute: work)
    }

    func caption(_ trigger: String, action: Action) {
        caption(trigger, action.title, symbol: action.symbol, icon: action.appIcon)
    }

    // MARK: Окно

    private func show() {
        let p = panel ?? {
            let p = OverlayPanel(size: NSSize(width: 380, height: 330))
            p.contentView = NSHostingView(rootView: DemoView(model: model))
            panel = p
            return p
        }()
        let screen = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        p.setFrameOrigin(NSPoint(x: screen.minX + 12, y: screen.minY + 12))
        p.orderFrontRegardless()
    }

    private func hide() {
        panel?.orderOut(nil)
        model.fingers = []
        model.trail = []
        model.caption = nil
    }
}

// MARK: - Модель

final class DemoModel: ObservableObject {
    struct TrailPoint { let point: CGPoint; let time: Double }
    struct Caption: Equatable {
        let trigger: String
        let title: String
        let symbol: String
        let icon: NSImage?
        let failed: Bool
    }

    @Published var aspect = 1.6
    @Published var fingers: [CGPoint] = []
    @Published var trail: [TrailPoint] = []
    @Published var zone: DemoOverlay.Zone?
    @Published var caption: Caption?
    @Published var modifierHeld = false
    var keepTrailUntil = 0.0
    var lastTouch = 0.0
}

// MARK: - Вид

struct DemoView: View {
    @ObservedObject var model: DemoModel
    private let padWidth: CGFloat = 300

    var body: some View {
        VStack(spacing: 10) {
            Spacer(minLength: 0)
            captionView
            pad
        }
        .padding(16)
        .frame(width: 380, height: 330, alignment: .bottomLeading)
    }

    // Подпись над тачпадом.
    @ViewBuilder private var captionView: some View {
        if let c = model.caption {
            HStack(spacing: 10) {
                Group {
                    if let icon = c.icon {
                        Image(nsImage: icon).resizable().interpolation(.high)
                    } else {
                        Image(systemName: c.symbol).font(.system(size: 18, weight: .semibold))
                            .symbolRenderingMode(.hierarchical)
                    }
                }
                .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(c.trigger).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    Text(c.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                }
            }
            .foregroundStyle(c.failed ? .secondary : .primary)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(BlurBackground(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.14)))
            .frame(width: padWidth, alignment: .leading)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var pad: some View {
        let height = padWidth / CGFloat(model.aspect)
        return TimelineView(.animation(minimumInterval: 1 / 60)) { timeline in
            Canvas { ctx, size in
                draw(in: &ctx, size: size, now: CACurrentMediaTime(), frame: timeline.date)
            }
        }
        .frame(width: padWidth, height: height)
        .background(BlurBackground(material: .hudWindow, cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 1))
        .overlay(alignment: .topTrailing) { modifierBadge }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: model.caption)
    }

    @ViewBuilder private var modifierBadge: some View {
        if model.modifierHeld {
            Text(ConfigStore.shared.settings.drawingModifier.title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Capsule().fill(Color.accentColor))
                .foregroundStyle(.white)
                .padding(8)
        }
    }

    // MARK: Рисование тачпада

    private func draw(in ctx: inout GraphicsContext, size: CGSize, now: Double, frame _: Date) {
        let s = ConfigStore.shared.settings
        let w = size.width, h = size.height
        let aspect = Double(model.aspect)
        func pt(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * w, y: (1 - p.y) * h) }

        // Зоны углов и краёв.
        let cw = s.cornerSize * w, ch = min(0.45, s.cornerSize * aspect) * h
        let ew = s.edgeWidth * w, eh = min(0.3, s.edgeWidth * aspect) * h
        let idle = Color.white.opacity(0.07)
        let active = Color.accentColor.opacity(0.55)

        for e in Edge.allCases where s.edges[e].mode != .none {
            let rect: CGRect = switch e {
            case .left: CGRect(x: 0, y: ch, width: ew, height: h - 2 * ch)
            case .right: CGRect(x: w - ew, y: ch, width: ew, height: h - 2 * ch)
            case .top: CGRect(x: cw, y: 0, width: w - 2 * cw, height: eh)
            case .bottom: CGRect(x: cw, y: h - eh, width: w - 2 * cw, height: eh)
            }
            let on = model.zone == .edge(e)
            ctx.fill(Path(roundedRect: rect.insetBy(dx: 2, dy: 2), cornerRadius: 5), with: .color(on ? active : idle))
        }
        for c in Corner.allCases where !s.corners[c].isEmpty {
            let rect = CGRect(x: c.isLeft ? 0 : w - cw, y: c.isTop ? 0 : h - ch, width: cw, height: ch)
            let on = model.zone == .corner(c)
            ctx.fill(Path(roundedRect: rect.insetBy(dx: 2, dy: 2), cornerRadius: 8), with: .color(on ? active : idle))
        }

        // След пальца: при рисовании — целиком, иначе — короткий затухающий хвост.
        let drawing = model.zone == .drawing || now < model.keepTrailUntil
        let lifetime = 0.45
        let points = model.trail.filter { drawing || now - $0.time < lifetime }
        if points.count > 1 {
            if drawing {
                var path = Path()
                path.addLines(points.map { pt($0.point) })
                let fade = model.zone == .drawing ? 1 : max(0, (model.keepTrailUntil - now) / 0.5)
                ctx.stroke(path, with: .color(Color.accentColor.opacity(min(1, fade))),
                           style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            } else {
                for i in 1..<points.count {
                    let age = now - points[i].time
                    let alpha = max(0, 1 - age / lifetime) * 0.6
                    var seg = Path()
                    seg.move(to: pt(points[i - 1].point))
                    seg.addLine(to: pt(points[i].point))
                    ctx.stroke(seg, with: .color(.white.opacity(alpha)),
                               style: StrokeStyle(lineWidth: 4, lineCap: .round))
                }
            }
        }

        // Пальцы.
        for f in model.fingers {
            let c = pt(f)
            let r: CGFloat = 13
            let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
            ctx.fill(Path(ellipseIn: rect.insetBy(dx: -5, dy: -5)), with: .color(.white.opacity(0.18)))
            ctx.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.92)))
        }
    }
}
