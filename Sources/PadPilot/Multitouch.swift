import AppKit
import Foundation

/// Одно касание тачпада. Координаты нормализованы: x 0…1 слева направо, y 0…1 снизу вверх.
struct TouchPoint {
    let id: Int32
    let state: Int32
    let x: Double
    let y: Double
    let size: Double

    /// 3 = палец коснулся, 4 = палец на поверхности.
    var isDown: Bool { state == 3 || state == 4 }
}

typealias MTContactFrameCallback = @convention(c) (
    UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32
) -> Int32

/// Размер структуры касания в MultitouchSupport (96 байт).
private let mtFingerStride = 96

private let mtCallback: MTContactFrameCallback = { device, data, count, timestamp, _ in
    var touches: [TouchPoint] = []
    if let data, count > 0 {
        touches.reserveCapacity(Int(count))
        for i in 0..<Int(count) {
            let p = data.advanced(by: i * mtFingerStride)
            touches.append(TouchPoint(
                id: p.load(fromByteOffset: 16, as: Int32.self),
                state: p.load(fromByteOffset: 20, as: Int32.self),
                x: Double(p.load(fromByteOffset: 32, as: Float.self)),
                y: Double(p.load(fromByteOffset: 36, as: Float.self)),
                size: Double(p.load(fromByteOffset: 48, as: Float.self))
            ))
        }
    }
    MultitouchManager.shared.setRawDownCount(touches.filter(\.isDown).count)
    let key = Int(bitPattern: device)
    DispatchQueue.main.async {
        MultitouchManager.shared.deliver(touches, timestamp: timestamp, device: key)
    }
    return 0
}

/// Обёртка над закрытым фреймворком MultitouchSupport (его же используют BetterTouchTool, MiddleClick и др.).
final class MultitouchManager {
    static let shared = MultitouchManager()

    var onFrame: (([TouchPoint], Double, Int) -> Void)?
    private(set) var isRunning = false
    private(set) var deviceCount = 0

    private var deviceList: CFArray?
    private var devices: [UnsafeMutableRawPointer] = []
    private var aspects: [Int: Double] = [:]
    private var actuator: AnyObject?

    private let lock = NSLock()
    private var rawDown = 0

    private lazy var framework: UnsafeMutableRawPointer? = dlopen(
        "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)

    private func sym<T>(_ name: String, _ type: T.Type) -> T? {
        guard let framework, let s = dlsym(framework, name) else { return nil }
        return unsafeBitCast(s, to: type)
    }

    // MARK: Состояние «сырых» касаний (читается из потока перехвата событий)

    var rawDownCount: Int {
        lock.lock(); defer { lock.unlock() }
        return rawDown
    }

    fileprivate func setRawDownCount(_ n: Int) {
        lock.lock(); rawDown = n; lock.unlock()
    }

    fileprivate func deliver(_ touches: [TouchPoint], timestamp: Double, device: Int) {
        onFrame?(touches, timestamp, device)
    }

    /// Соотношение ширины к высоте поверхности конкретного тачпада.
    func aspect(for device: Int) -> Double { aspects[device] ?? 1.6 }

    // MARK: Запуск / остановка

    @discardableResult
    func start() -> Bool {
        stop()
        typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
        typealias Register = @convention(c) (UnsafeMutableRawPointer, MTContactFrameCallback) -> Void
        typealias Start = @convention(c) (UnsafeMutableRawPointer, Int32) -> Int32
        typealias GetInt = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<Int32>) -> Int32
        typealias GetDims = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32
        typealias IsBuiltIn = @convention(c) (UnsafeMutableRawPointer) -> Bool

        guard let createList = sym("MTDeviceCreateList", CreateList.self),
              let register = sym("MTRegisterContactFrameCallback", Register.self),
              let startDevice = sym("MTDeviceStart", Start.self),
              let list = createList()?.takeRetainedValue()
        else {
            NSLog("PadPilot: MultitouchSupport недоступен")
            return false
        }
        let family = sym("MTDeviceGetFamilyID", GetInt.self)
        let dims = sym("MTDeviceGetSensorSurfaceDimensions", GetDims.self)
        let isBuiltIn = sym("MTDeviceIsBuiltIn", IsBuiltIn.self)

        deviceList = list
        var builtIn: UnsafeMutableRawPointer?
        for i in 0..<CFArrayGetCount(list) {
            guard let raw = CFArrayGetValueAtIndex(list, i) else { continue }
            let dev = UnsafeMutableRawPointer(mutating: raw)
            var fam: Int32 = 0
            _ = family?(dev, &fam)
            if fam == 112 || fam == 113 { continue } // Magic Mouse — не тачпад

            var w: Int32 = 0, h: Int32 = 0
            if let dims, dims(dev, &w, &h) == 0, w > 0, h > 0 {
                aspects[Int(bitPattern: dev)] = Double(w) / Double(h)
            }
            register(dev, mtCallback)
            _ = startDevice(dev, 0)
            devices.append(dev)
            if isBuiltIn?(dev) == true || builtIn == nil { builtIn = dev }
        }
        deviceCount = devices.count
        isRunning = !devices.isEmpty
        if let builtIn { setUpActuator(for: builtIn) }
        NSLog("PadPilot: отслеживается тачпадов: \(devices.count)")
        return isRunning
    }

    func stop() {
        typealias Unregister = @convention(c) (UnsafeMutableRawPointer, MTContactFrameCallback) -> Void
        typealias Stop = @convention(c) (UnsafeMutableRawPointer) -> Int32
        let unregister = sym("MTUnregisterContactFrameCallback", Unregister.self)
        let stopDevice = sym("MTDeviceStop", Stop.self)
        for dev in devices {
            unregister?(dev, mtCallback)
            _ = stopDevice?(dev)
        }
        devices.removeAll()
        deviceList = nil
        isRunning = false
        deviceCount = 0
    }

    // MARK: Тактильный отклик

    private func setUpActuator(for device: UnsafeMutableRawPointer) {
        typealias GetID = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UInt64>) -> Int32
        typealias Create = @convention(c) (UInt64) -> Unmanaged<AnyObject>?
        typealias Open = @convention(c) (AnyObject) -> Int32
        guard let getID = sym("MTDeviceGetDeviceID", GetID.self),
              let create = sym("MTActuatorCreateFromDeviceID", Create.self),
              let open = sym("MTActuatorOpen", Open.self)
        else { return }
        var id: UInt64 = 0
        guard getID(device, &id) == 0, let act = create(id)?.takeRetainedValue() else { return }
        if open(act) == 0 { actuator = act }
    }

    /// Короткий «щелчок» тачпада. strong — для удержания и распознанных жестов.
    func haptic(strong: Bool) {
        typealias Actuate = @convention(c) (AnyObject, Int32, UInt32, Float, Float) -> Int32
        if let actuator, let actuate = sym("MTActuatorActuate", Actuate.self) {
            _ = actuate(actuator, strong ? 6 : 3, 0, 0, 0)
        } else {
            NSHapticFeedbackManager.defaultPerformer.perform(strong ? .levelChange : .generic, performanceTime: .now)
        }
    }
}
