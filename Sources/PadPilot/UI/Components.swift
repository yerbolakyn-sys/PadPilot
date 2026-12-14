import AppKit
import SwiftUI

/// Цветная иконка в скруглённом квадрате, как в боковом меню Системных настроек.
struct SettingsIcon: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 22

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(color.gradient))
    }
}

struct AppIconView: View {
    var size: CGFloat = 64

    var body: some View {
        if let icon = NSApp.applicationIconImage, Bundle.main.bundlePath.hasSuffix(".app") {
            Image(nsImage: icon).resizable().interpolation(.high).frame(width: size, height: size)
        } else {
            SettingsIcon(symbol: "rectangle.and.hand.point.up.left.fill", color: .indigo, size: size * 0.86)
                .frame(width: size, height: size)
        }
    }
}

/// Иконка действия: значок программы или SF Symbol.
struct ActionIcon: View {
    let action: Action
    var size: CGFloat = 16

    var body: some View {
        if let icon = action.appIcon {
            Image(nsImage: icon).resizable().frame(width: size + 2, height: size + 2)
        } else {
            Image(systemName: action.symbol)
                .font(.system(size: size * 0.85))
                .frame(width: size + 2, height: size + 2)
                .foregroundStyle(action.isNone ? .tertiary : .secondary)
        }
    }
}

/// Поверхность тачпада.
struct TrackpadSurface: View {
    var radius: CGFloat = 18

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(LinearGradient(colors: [Color.primary.opacity(0.07), Color.primary.opacity(0.035)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
            .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
    }
}

/// Слайдер с подписью и значением справа.
struct ValueSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double? = nil
    let format: (Double) -> String

    var body: some View {
        LabeledContent {
            HStack(spacing: 10) {
                Slider(value: Binding(
                    get: { value },
                    set: { v in value = step.map { (v / $0).rounded() * $0 } ?? v }
                ), in: range)
                Text(format(value))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .trailing)
            }
            .frame(maxWidth: 300)
        } label: {
            Text(title)
        }
    }
}

/// Небольшая плашка с подсказкой.
struct TipView: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 18)
            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
