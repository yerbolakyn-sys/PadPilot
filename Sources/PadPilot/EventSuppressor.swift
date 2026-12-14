import AppKit

/// Перехват событий мыши: глушит «клик касанием» после жеста в углу и
/// не даёт курсору двигаться, пока идёт жест на краю или рисование.
/// Требует разрешения «Универсальный доступ».
final class EventSuppressor {
    static let shared = EventSuppressor()

    private var tap: CFMachPort?
    private var dropLeftUp = false
    private var dropRightUp = false

    var isRunning: Bool { tap != nil }

    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let types: [CGEventType] = [
            .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
            .mouseMoved, .leftMouseDragged, .rightMouseDragged,
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let t = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: suppressorCallback,
            userInfo: nil
        ) else {
            NSLog("PadPilot: не удалось перехватить события мыши (нет разрешения?)")
            return false
        }
        tap = t
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        return true
    }

    fileprivate func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let engine = GestureEngine.shared
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }

        case .mouseMoved, .leftMouseDragged, .rightMouseDragged:
            if engine.pointerFrozen {
                engine.holdPointer()
                return nil
            }

        case .leftMouseDown:
            if engine.shouldSuppressClick() { dropLeftUp = true; return nil }
        case .rightMouseDown:
            if engine.shouldSuppressClick() { dropRightUp = true; return nil }
        case .leftMouseUp:
            if dropLeftUp { dropLeftUp = false; return nil }
        case .rightMouseUp:
            if dropRightUp { dropRightUp = false; return nil }

        default:
            break
        }
        return Unmanaged.passUnretained(event)
    }
}

private func suppressorCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    EventSuppressor.shared.handle(type, event)
}
