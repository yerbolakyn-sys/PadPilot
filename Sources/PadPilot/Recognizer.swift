import CoreGraphics
import Foundation

/// Распознавание однострочных фигур (вариант алгоритма $1 Unistroke без поворота,
/// чтобы различать, например, «N» и «Z» и направление рисования).
enum Recognizer {
    static let sampleCount = 48

    struct Match {
        let index: Int
        let score: Double
    }

    static func pathLength(_ pts: [CGPoint]) -> Double {
        guard pts.count > 1 else { return 0 }
        var d = 0.0
        for i in 1..<pts.count { d += hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y) }
        return d
    }

    static func resample(_ pts: [CGPoint], count n: Int) -> [CGPoint] {
        guard pts.count > 1 else { return pts }
        let interval = pathLength(pts) / Double(n - 1)
        guard interval > 0 else { return Array(repeating: pts[0], count: n) }
        var src = pts
        var out = [src[0]]
        var acc = 0.0
        var i = 1
        while i < src.count {
            let a = src[i - 1], b = src[i]
            let d = hypot(b.x - a.x, b.y - a.y)
            if d > 0, acc + d >= interval {
                let t = (interval - acc) / d
                let q = CGPoint(x: a.x + t * (b.x - a.x), y: a.y + t * (b.y - a.y))
                out.append(q)
                src.insert(q, at: i)
                acc = 0
            } else {
                acc += d
            }
            i += 1
        }
        while out.count < n { out.append(src[src.count - 1]) }
        if out.count > n { out.removeLast(out.count - n) }
        return out
    }

    /// Пересэмплирование, равномерное масштабирование в единичный квадрат и центрирование.
    static func normalize(_ pts: [CGPoint]) -> [CGPoint]? {
        guard pts.count >= 2, pathLength(pts) > 0 else { return nil }
        let r = resample(pts, count: sampleCount)
        let xs = r.map(\.x), ys = r.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return nil }
        let size = max(maxX - minX, maxY - minY)
        guard size > 0 else { return nil }
        let scaled = r.map { CGPoint(x: ($0.x - minX) / size, y: ($0.y - minY) / size) }
        let cx = scaled.reduce(0.0) { $0 + $1.x } / Double(scaled.count)
        let cy = scaled.reduce(0.0) { $0 + $1.y } / Double(scaled.count)
        return scaled.map { CGPoint(x: $0.x - cx, y: $0.y - cy) }
    }

    static func distance(_ a: [CGPoint], _ b: [CGPoint]) -> Double {
        let n = min(a.count, b.count)
        guard n > 0 else { return .infinity }
        var d = 0.0
        for i in 0..<n { d += hypot(a[i].x - b[i].x, a[i].y - b[i].y) }
        return d / Double(n)
    }

    /// 1.0 — идеальное совпадение, 0 — ничего общего.
    static func score(_ a: [CGPoint], _ b: [CGPoint]) -> Double {
        max(0, 1 - distance(a, b) / 0.5)
    }

    /// candidates[i] — набор образцов i-го жеста.
    static func bestMatch(_ stroke: [CGPoint], candidates: [[[CGPoint]]]) -> Match? {
        guard let s = normalize(stroke) else { return nil }
        var best: Match?
        for (i, templates) in candidates.enumerated() {
            for t in templates {
                guard let nt = normalize(t) else { continue }
                let sc = score(s, nt)
                if best == nil || sc > best!.score { best = Match(index: i, score: sc) }
            }
        }
        return best
    }
}

// MARK: - Встроенные фигуры

struct BuiltinShape: Identifiable {
    let id: String
    let name: String
    let points: [CGPoint]
}

/// Координаты фигур: y направлен вверх, как на тачпаде.
enum ShapeLibrary {
    static let all: [BuiltinShape] = [
        BuiltinShape(id: "C", name: "C", points: arc(0, 0, 1, 50, 310)),
        BuiltinShape(id: "S", name: "S", points: arc(0, 0.5, 0.5, 20, 270) + arc(0, -0.5, 0.5, 90, -160)),
        BuiltinShape(id: "O", name: "O", points: arc(0, 0, 1, 90, 450)),
        BuiltinShape(id: "N", name: "N", points: poly([(0, 0), (0, 1), (0.8, 0), (0.8, 1)])),
        BuiltinShape(id: "M", name: "M", points: poly([(0, 0), (0, 1), (0.5, 0.35), (1, 1), (1, 0)])),
        BuiltinShape(id: "W", name: "W", points: poly([(0, 1), (0.25, 0), (0.5, 0.65), (0.75, 0), (1, 1)])),
        BuiltinShape(id: "Z", name: "Z", points: poly([(0, 1), (1, 1), (0, 0), (1, 0)])),
        BuiltinShape(id: "L", name: "L", points: poly([(0, 1), (0, 0), (0.6, 0)])),
        BuiltinShape(id: "V", name: "V", points: poly([(0, 1), (0.5, 0), (1, 1)])),
        BuiltinShape(id: "U", name: "U", points: poly([(0, 1), (0, 0.45)]) + arc(0.5, 0.45, 0.5, 180, 360) + poly([(1, 0.45), (1, 1)])),
        BuiltinShape(id: "caret", name: "∧", points: poly([(0, 0), (0.5, 1), (1, 0)])),
        BuiltinShape(id: "check", name: "✓", points: poly([(0, 0.45), (0.3, 0), (1, 1)])),
        BuiltinShape(id: "e", name: "e", points: poly([(0, 0.5), (1, 0.5)]) + arc(0.5, 0.5, 0.5, 0, 300)),
        BuiltinShape(id: "G", name: "G", points: arc(0, 0, 1, 50, 360) + poly([(1, 0), (0.3, 0)])),
        BuiltinShape(id: "question", name: "?", points: arc(0, 0.6, 0.4, 160, -90) + poly([(0, 0.2), (0, -0.25)])),
        BuiltinShape(id: "T", name: "T", points: poly([(0, 1), (1, 1), (0.5, 1), (0.5, 0)])),
    ]

    static func shape(_ id: String) -> BuiltinShape? { all.first { $0.id == id } }

    /// Дуга от угла a0 до a1 (в градусах); a1 < a0 — по часовой стрелке.
    private static func arc(_ cx: Double, _ cy: Double, _ r: Double, _ a0: Double, _ a1: Double) -> [CGPoint] {
        let steps = max(8, Int(abs(a1 - a0) / 6))
        return (0...steps).map { i in
            let a = (a0 + (a1 - a0) * Double(i) / Double(steps)) * .pi / 180
            return CGPoint(x: cx + r * cos(a), y: cy + r * sin(a))
        }
    }

    private static func poly(_ p: [(Double, Double)]) -> [CGPoint] {
        guard p.count > 1 else { return p.map { CGPoint(x: $0.0, y: $0.1) } }
        var out: [CGPoint] = []
        for i in 1..<p.count {
            let (x0, y0) = p[i - 1], (x1, y1) = p[i]
            for k in 0..<12 {
                let t = Double(k) / 12
                out.append(CGPoint(x: x0 + (x1 - x0) * t, y: y0 + (y1 - y0) * t))
            }
        }
        out.append(CGPoint(x: p[p.count - 1].0, y: p[p.count - 1].1))
        return out
    }
}
