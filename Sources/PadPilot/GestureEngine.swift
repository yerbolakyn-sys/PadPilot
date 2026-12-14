import AppKit
import Combine
import QuartzCore

/// Превращает поток касаний в жесты: углы (касание / удержание), края (скольжение) и рисование.
///
/// Внутри используются «физические» координаты: высота тачпада = 1, ширина = aspect,
/// чтобы пороги и фигуры не искажались из‑за вытянутой формы тачпада.
final class GestureEngine: ObservableObject {
    static let shared = GestureEngine()

    /// Линия, которую сейчас рисуют (для окна записи жеста).
    @Published private(set) var liveStroke: [CGPoint] = []
    @Published private(set) var lastRecognition = "—"

    /// Если задан — нарисованные фигуры отдаются сюда, а не распознаются (запись своего жеста).
    var recorder: (([CGPoint]) -> Void)?

    private enum Phase: Equatable {
        case idle
        case passive
        case corner(Corner)
        case edge(Edge)
        case drawing
    }

    private var phase: Phase = .idle
    private var ignoreUntilLift = false
    private var device = 0
    private var fingerID: Int32 = -1
    private var aspect = 1.6

    private var start = CGPoint.zero
    private var startTime = 0.0
    private var holdFired = false
    private var holdWork: DispatchWorkItem?
    private var edgeActive = false
    private var edgeAnchor = 0.0
    private var stroke: [CGPoint] = []
    private var lastLevel = -1.0
    private var absoluteFailed = false

    private(set) var suppressClicksUntil = 0.0
    private(set) var pointerFrozen = false
    private var frozenLocation = CGPoint.zero

    // Пороги в долях высоты тачпада.
    private let tapMoveTolerance = 0.05
    private let tapMaxDuration = 0.35
    private let edgeActivation = 0.045
    private let edgeCancelPerp = 0.05
    /// Поля сверху и снизу края, где уровень уже 100 % / 0 % — чтобы до них было легко дотянуться.
    private let levelMargin = 0.08
    private let discreteStep = 0.2
    private let minDrawingLength = 0.25

    private var settings: AppSettings { ConfigStore.shared.settings }

    // MARK: - Поток касаний

    func handle(_ touches: [TouchPoint], device: Int) {
        let down = touches.filter(\.isDown)

        if phase == .idle {
            if down.isEmpty { ignoreUntilLift = false; return }
            if ignoreUntilLift { return }
            if down.count > 1 || !settings.enabled { ignoreUntilLift = true; return }
            begin(down[0], device: device)
            return
        }

        guard device == self.device else { return }
        if down.isEmpty {
            finish()
        } else if down.count > 1 || down[0].id != fingerID {
            cancel() // второй палец — это обычный системный жест, не мешаем ему
        } else {
            update(down[0])
        }
    }

    private func physical(_ t: TouchPoint) -> CGPoint { CGPoint(x: t.x * aspect, y: t.y) }

    // MARK: Зоны

    private func corner(at t: TouchPoint) -> Corner? {
        let s = settings
        let w = s.cornerSize, h = min(0.45, s.cornerSize * aspect)
        let left = t.x < w, right = t.x > 1 - w
        let bottom = t.y < h, top = t.y > 1 - h
        let c: Corner? = switch (left, right, top, bottom) {
        case (true, _, true, _): .topLeft
        case (_, true, true, _): .topRight
        case (true, _, _, true): .bottomLeft
        case (_, true, _, true): .bottomRight
        default: nil
        }
        guard let c, !s.corners[c].isEmpty else { return nil }
        return c
    }

    private func edge(at t: TouchPoint) -> Edge? {
        let s = settings
        let w = s.edgeWidth, h = min(0.3, s.edgeWidth * aspect)
        let candidates: [(Edge, Bool)] = [
            (.right, t.x > 1 - w), (.left, t.x < w), (.top, t.y > 1 - h), (.bottom, t.y < h),
        ]
        return candidates.first { $0.1 && s.edges[$0.0].mode != .none }?.0
    }

    // MARK: Фазы

    private func begin(_ t: TouchPoint, device: Int) {
        let s = settings
        self.device = device
        fingerID = t.id
        aspect = MultitouchManager.shared.aspect(for: device)
        start = physical(t)
        startTime = CACurrentMediaTime()
        holdFired = false
        edgeActive = false

        let wantsDrawing = (s.drawingEnabled || recorder != nil) && s.drawingModifier.isHeld
        if wantsDrawing {
            phase = .drawing
            stroke = [start]
            liveStroke = stroke
            setPointerFrozen(true)
            if recorder == nil { DrawingOverlay.shared.begin(); DemoOverlay.shared.zone(.drawing) }
            return
        }

        if let c = corner(at: t) {
            phase = .corner(c)
            DemoOverlay.shared.zone(.corner(c))
            if !s.corners[c].hold.isNone {
                let work = DispatchWorkItem { [weak self] in self?.fireHold(c) }
                holdWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + s.holdDuration, execute: work)
            }
            return
        }

        if let e = edge(at: t) {
            phase = .edge(e)
            DemoOverlay.shared.zone(.edge(e))
            lastLevel = -1
            absoluteFailed = false
            // Курсор замирает сразу, иначе он успевает доехать до края экрана
            // и открыть боковые панели, Dock и т. п.
            setPointerFrozen(true)
            return
        }

        phase = .passive
    }

    private func update(_ t: TouchPoint) {
        let p = physical(t)
        switch phase {
        case .corner:
            if !holdFired, hypot(p.x - start.x, p.y - start.y) > tapMoveTolerance {
                holdWork?.cancel()
                phase = .passive
                DemoOverlay.shared.zone(nil)
            }

        case .edge(let e):
            let along = e.isVertical ? p.y : p.x
            let startAlong = e.isVertical ? start.y : start.x
            let perp = e.isVertical ? p.x - start.x : p.y - start.y
            let config = settings.edges[e]

            if !edgeActive {
                let dAlong = along - startAlong
                if abs(dAlong) > edgeActivation, abs(dAlong) > 1.5 * abs(perp) {
                    edgeActive = true
                    edgeAnchor = startAlong
                    setPointerFrozen(true)
                    if !config.mode.isAbsolute {
                        DemoOverlay.shared.caption(L("\(e.title) · скольжение", "\(e.title) · slide"), config.mode.title, symbol: config.mode.symbol)
                    }
                } else if abs(perp) > edgeCancelPerp {
                    // Это обычное движение курсора от края — отпускаем его.
                    setPointerFrozen(false)
                    phase = .passive
                    DemoOverlay.shared.zone(nil)
                    return
                }
            }
            guard edgeActive else { return }

            // Громкость и яркость — как ползунок: верх края = 100 %, низ = 0 %.
            if config.mode.isAbsolute, !absoluteFailed {
                let raw = e.isVertical ? t.y : t.x
                let level = min(1, max(0, (raw - levelMargin) / (1 - 2 * levelMargin)))
                if lastLevel >= 0, abs(level - lastLevel) < 0.004 { return }
                let ok = config.mode == .volume ? SystemVolume.set(Float(level)) : Brightness.set(Float(level))
                guard ok else { absoluteFailed = true; return }
                if lastLevel >= 0, Int(level * 16) != Int(lastLevel * 16) { tick(strong: false) }
                lastLevel = level
                if settings.showHUD { showLevelHUD(config.mode, level) }
                if DemoOverlay.shared.isOn {
                    DemoOverlay.shared.caption(L("\(e.title) · скольжение", "\(e.title) · slide"),
                                               "\(config.mode.title) \(Int((level * 100).rounded())) %",
                                               symbol: config.mode.symbol)
                }
                return
            }

            let step = config.mode.isContinuous ? settings.slideStep : discreteStep
            let (positive, negative) = config.actions
            var delta = along - edgeAnchor
            while delta >= step {
                ActionRunner.run(positive, origin: .edge)
                edgeAnchor += step; delta -= step
                tick(strong: false)
            }
            while delta <= -step {
                ActionRunner.run(negative, origin: .edge)
                edgeAnchor -= step; delta += step
                tick(strong: false)
            }

        case .drawing:
            if let last = stroke.last, hypot(p.x - last.x, p.y - last.y) > 0.004 {
                stroke.append(p)
                liveStroke = stroke
                if recorder == nil { DrawingOverlay.shared.update(stroke) }
            }

        case .idle, .passive:
            break
        }
    }

    private func finish() {
        let now = CACurrentMediaTime()
        holdWork?.cancel()

        switch phase {
        case .corner(let c):
            // Палец не сдвинулся дальше допуска, иначе фаза была бы passive.
            if holdFired {
                suppressClicksUntil = now + 0.35
            } else if now - startTime <= tapMaxDuration {
                suppressClicksUntil = now + 0.35
                let action = settings.corners[c].tap
                if !action.isNone {
                    DemoOverlay.shared.caption(L("\(c.title) · касание", "\(c.title) · tap"), action: action)
                    tick(strong: true)
                    ActionRunner.run(action, origin: .corner)
                }
            }

        case .edge:
            break

        case .drawing:
            let length = Recognizer.pathLength(stroke)
            if length >= minDrawingLength {
                suppressClicksUntil = now + 0.35
                if let recorder {
                    recorder(stroke)
                } else {
                    recognize(stroke)
                }
            } else if recorder == nil {
                DrawingOverlay.shared.cancel()
            }

        case .idle, .passive:
            break
        }

        reset()
    }

    private func cancel() {
        holdWork?.cancel()
        if phase == .drawing, recorder == nil { DrawingOverlay.shared.cancel() }
        reset()
        ignoreUntilLift = true
    }

    private func reset() {
        setPointerFrozen(false)
        DemoOverlay.shared.zone(nil)
        phase = .idle
        stroke = []
        if !liveStroke.isEmpty { liveStroke = [] }
    }

    private func fireHold(_ c: Corner) {
        guard phase == .corner(c), !holdFired else { return }
        holdFired = true
        DemoOverlay.shared.caption(L("\(c.title) · удержание", "\(c.title) · hold"), action: settings.corners[c].hold)
        tick(strong: true)
        ActionRunner.run(settings.corners[c].hold, origin: .corner)
    }

    // MARK: Рисование

    private func recognize(_ stroke: [CGPoint]) {
        let gestures = settings.gestures.filter { $0.enabled && !$0.templates.isEmpty }
        guard let match = Recognizer.bestMatch(stroke, candidates: gestures.map(\.templates)),
              match.score >= settings.recognitionThreshold
        else {
            lastRecognition = L("Не распознано", "Not recognized")
            DemoOverlay.shared.caption(L("Рисунок", "Drawing"), L("Не распознан", "Not recognized"), symbol: "questionmark.circle", failed: true)
            DrawingOverlay.shared.finish(gesture: nil)
            return
        }
        let g = gestures[match.index]
        lastRecognition = "\(g.name) — \(Int(match.score * 100))%"
        tick(strong: true)
        DrawingOverlay.shared.finish(gesture: g)
        DemoOverlay.shared.caption(L("Рисунок «\(g.name)»", "Drawing “\(g.name)”"), action: g.action)
        ActionRunner.run(g.action, origin: .drawing, stroke: stroke)
    }

    // MARK: Клики и курсор (вызывается из перехватчика событий)

    /// Нужно ли проглотить нажатие мыши, пришедшее прямо сейчас.
    func shouldSuppressClick() -> Bool {
        if CACurrentMediaTime() < suppressClicksUntil { return true }
        switch phase {
        case .corner, .drawing:
            if MultitouchManager.shared.rawDownCount == 0 {
                // «Касание для нажатия» пришло раньше, чем мы обработали отрыв пальца.
                return phase != .drawing || Recognizer.pathLength(stroke) >= minDrawingLength
            }
            // Палец всё ещё на тачпаде — это настоящее физическое нажатие: отдаём его системе.
            cancel()
            return false
        default:
            return false
        }
    }

    /// Возвращает курсор на место, пока идёт жест.
    func holdPointer() {
        guard pointerFrozen else { return }
        CGWarpMouseCursorPosition(frozenLocation)
    }

    private func setPointerFrozen(_ on: Bool) {
        guard on != pointerFrozen else { return }
        pointerFrozen = on
        if on {
            frozenLocation = CGEvent(source: nil)?.location ?? .zero
            CGAssociateMouseAndMouseCursorPosition(0)
        } else {
            CGAssociateMouseAndMouseCursorPosition(1)
        }
    }

    private func showLevelHUD(_ mode: EdgeMode, _ level: Double) {
        let symbol: String
        if mode == .volume {
            symbol = level < 0.01 ? "speaker.slash.fill"
                : level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        } else {
            symbol = level < 0.01 ? "sun.min" : level < 0.5 ? "sun.min.fill" : "sun.max.fill"
        }
        HUD.shared.show(symbol: symbol, title: "\(mode == .volume ? L("Громкость", "Volume") : L("Яркость", "Brightness")) \(Int((level * 100).rounded())) %",
                        level: level)
    }

    private func tick(strong: Bool) {
        guard settings.haptics else { return }
        MultitouchManager.shared.haptic(strong: strong)
    }
}
