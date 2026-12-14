import SwiftUI

private let padAspect: CGFloat = 1.6

// MARK: - Углы

struct CornersPane: View {
    @EnvironmentObject var store: ConfigStore
    @State private var selected: Corner = .topRight

    var body: some View {
        Form {
            Section {
                CornerPicker(selection: $selected)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            } footer: {
                Text("Выберите угол на схеме. Короткое касание одним пальцем — «Касание», палец задержан на \(String(format: "%.1f", store.settings.holdDuration)) с — «Удержание».")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section(selected.title) {
                ActionEditor(title: "Касание", action: binding(\.tap))
                ActionEditor(title: "Удержание", action: binding(\.hold))
            }
        }
        .formStyle(.grouped)
    }

    private func binding(_ kp: WritableKeyPath<CornerConfig, Action>) -> Binding<Action> {
        Binding(
            get: { store.settings.corners[selected][keyPath: kp] },
            set: { store.settings.corners[selected][keyPath: kp] = $0 })
    }
}

struct CornerPicker: View {
    @EnvironmentObject var store: ConfigStore
    @Binding var selection: Corner
    private let radius: CGFloat = 18

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let side = max(w * store.settings.cornerSize, 56)
            ZStack(alignment: .topLeading) {
                TrackpadSurface(radius: radius)
                ForEach(Corner.allCases) { c in
                    zone(c, side: side)
                        .offset(x: c.isLeft ? 0 : w - side, y: c.isTop ? 0 : h - side)
                }
            }
        }
        .aspectRatio(padAspect, contentMode: .fit)
        .frame(maxWidth: 440)
    }

    private func zone(_ c: Corner, side: CGFloat) -> some View {
        let config = store.settings.corners[c]
        let isSelected = selection == c
        let shape = ZoneShape(corner: c, outer: radius, inner: 10)
        return shape
            .fill(isSelected ? Color.accentColor.opacity(0.26) : Color.primary.opacity(config.isEmpty ? 0.03 : 0.08))
            .overlay(shape.stroke(isSelected ? Color.accentColor : Color.primary.opacity(0.1),
                                  lineWidth: isSelected ? 2 : 1))
            .overlay {
                VStack(spacing: 4) {
                    ActionIcon(action: config.tap, size: 18)
                    if !config.hold.isNone {
                        HStack(spacing: 2) {
                            Image(systemName: "hand.tap").font(.system(size: 8))
                            ActionIcon(action: config.hold, size: 10)
                        }
                        .foregroundStyle(.secondary)
                    }
                }
                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
            }
            .frame(width: side, height: side)
            .contentShape(shape)
            .onTapGesture { withAnimation(.snappy(duration: 0.2)) { selection = c } }
            .help(c.title)
    }
}

/// Угловая зона: внешний угол скруглён как у тачпада.
struct ZoneShape: Shape {
    let corner: Corner
    let outer: CGFloat
    let inner: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = RectangleCornerRadii(
            topLeading: corner == .topLeft ? outer : (corner == .bottomRight ? inner : 4),
            bottomLeading: corner == .bottomLeft ? outer : (corner == .topRight ? inner : 4),
            bottomTrailing: corner == .bottomRight ? outer : (corner == .topLeft ? inner : 4),
            topTrailing: corner == .topRight ? outer : (corner == .bottomLeft ? inner : 4))
        return UnevenRoundedRectangle(cornerRadii: r, style: .continuous).path(in: rect)
    }
}

// MARK: - Края

struct EdgesPane: View {
    @EnvironmentObject var store: ConfigStore
    @State private var selected: Edge = .right

    var body: some View {
        Form {
            Section {
                EdgePicker(selection: $selected)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            } footer: {
                Text("Проведите одним пальцем вдоль края тачпада — курсор при этом стоит на месте. Громкость и яркость работают как ползунок: верх тачпада — максимум, низ — минимум.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section(selected.title) {
                Picker(selection: modeBinding) {
                    ForEach(EdgeMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.symbol).tag(mode)
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: config.mode.symbol).foregroundStyle(.secondary).frame(width: 18)
                        Text("Действие")
                    }
                }

                if config.mode == .custom {
                    ActionEditor(title: selected.positiveTitle, action: actionBinding(\.positive))
                    ActionEditor(title: selected.negativeTitle, action: actionBinding(\.negative))
                } else if config.mode.isAbsolute {
                    LabeledContent(selected.isVertical ? "Верх края" : "Правый конец") { Text("100 %").foregroundStyle(.secondary) }
                    LabeledContent(selected.isVertical ? "Низ края" : "Левый конец") { Text("0 %").foregroundStyle(.secondary) }
                } else if config.mode != .none {
                    let pair = config.actions
                    LabeledContent(selected.positiveTitle) { Text(pair.positive.title).foregroundStyle(.secondary) }
                    LabeledContent(selected.negativeTitle) { Text(pair.negative.title).foregroundStyle(.secondary) }
                }
            }

            Section("Чувствительность") {
                ValueSlider(title: "Ширина краёв", value: $store.settings.edgeWidth,
                            range: 0.04...0.12, step: 0.01) { "\(Int(($0 * 100).rounded())) %" }
            }
        }
        .formStyle(.grouped)
    }

    private var config: EdgeConfig { store.settings.edges[selected] }

    private var modeBinding: Binding<EdgeMode> {
        Binding(get: { store.settings.edges[selected].mode },
                set: { store.settings.edges[selected].mode = $0 })
    }

    private func actionBinding(_ kp: WritableKeyPath<EdgeConfig, Action>) -> Binding<Action> {
        Binding(get: { store.settings.edges[selected][keyPath: kp] },
                set: { store.settings.edges[selected][keyPath: kp] = $0 })
    }
}

struct EdgePicker: View {
    @EnvironmentObject var store: ConfigStore
    @Binding var selection: Edge
    private let radius: CGFloat = 18

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let thick = max(w * store.settings.edgeWidth, 34)
            let inset = max(w * store.settings.cornerSize, 56) + 6
            ZStack(alignment: .topLeading) {
                TrackpadSurface(radius: radius)
                strip(.left, size: CGSize(width: thick, height: h - inset * 2))
                    .offset(x: 0, y: inset)
                strip(.right, size: CGSize(width: thick, height: h - inset * 2))
                    .offset(x: w - thick, y: inset)
                strip(.top, size: CGSize(width: w - inset * 2, height: thick))
                    .offset(x: inset, y: 0)
                strip(.bottom, size: CGSize(width: w - inset * 2, height: thick))
                    .offset(x: inset, y: h - thick)
            }
        }
        .aspectRatio(padAspect, contentMode: .fit)
        .frame(maxWidth: 440)
    }

    private func strip(_ e: Edge, size: CGSize) -> some View {
        let mode = store.settings.edges[e].mode
        let isSelected = selection == e
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let arrows = e.isVertical ? "arrow.up.and.down" : "arrow.left.and.right"
        return shape
            .fill(isSelected ? Color.accentColor.opacity(0.26) : Color.primary.opacity(mode == .none ? 0.03 : 0.08))
            .overlay(shape.strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.1),
                                        lineWidth: isSelected ? 2 : 1))
            .overlay {
                let layout = e.isVertical ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
                layout {
                    Image(systemName: mode == .none ? "circle.dashed" : mode.symbol).font(.system(size: 14))
                    if mode != .none { Image(systemName: arrows).font(.system(size: 10)) }
                }
                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.snappy(duration: 0.2)) { selection = e } }
            .help(e.title)
    }
}
