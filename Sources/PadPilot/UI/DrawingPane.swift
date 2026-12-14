import SwiftUI

struct DrawingPane: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: GestureEngine
    @State private var editing: DrawGesture?

    private let columns = [GridItem(.adaptive(minimum: 128, maximum: 180), spacing: 12)]

    var body: some View {
        Form {
            Section {
                Toggle("Рисование жестов", isOn: $store.settings.drawingEnabled)
                Picker("Удерживать клавишу", selection: $store.settings.drawingModifier) {
                    ForEach(DrawModifier.allCases) { Text($0.title).tag($0) }
                }
            } footer: {
                Text("Удерживайте \(store.settings.drawingModifier.short) и нарисуйте фигуру одним пальцем на тачпаде, затем отпустите палец. Пока вы рисуете, курсор не двигается.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section("Жесты") {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(store.settings.gestures) { g in
                        GestureCard(gesture: g)
                            .onTapGesture { editing = g }
                    }
                    AddGestureCard()
                        .onTapGesture { editing = DrawGesture(name: "", builtin: nil) }
                }
                .padding(.vertical, 6)
            }

            Section("Распознавание") {
                ValueSlider(title: "Строгость", value: $store.settings.recognitionThreshold,
                            range: 0.6...0.9, step: 0.01) { "\(Int(($0 * 100).rounded())) %" }
                LabeledContent("Последний рисунок", value: engine.lastRecognition)
            }
        }
        .formStyle(.grouped)
        .sheet(item: $editing) { g in
            let exists = store.settings.gestures.contains { $0.id == g.id }
            GestureEditor(draft: g, isNew: !exists) { saved in
                if let i = store.settings.gestures.firstIndex(where: { $0.id == saved.id }) {
                    store.settings.gestures[i] = saved
                } else {
                    store.settings.gestures.append(saved)
                }
            } onDelete: {
                store.settings.gestures.removeAll { $0.id == g.id }
            }
        }
    }
}

struct GestureCard: View {
    let gesture: DrawGesture
    @State private var hover = false

    var body: some View {
        VStack(spacing: 8) {
            StrokeCanvas(points: gesture.previewPoints, color: .accentColor, lineWidth: 3.5)
                .frame(width: 64, height: 54)
                .padding(.top, 6)
            Text(gesture.name.isEmpty ? "Без названия" : gesture.name)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
            HStack(spacing: 5) {
                ActionIcon(action: gesture.action, size: 12)
                Text(gesture.action.title).lineLimit(1)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 130)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.primary.opacity(hover ? 0.08 : 0.045)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
        .opacity(gesture.enabled ? 1 : 0.45)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}

struct AddGestureCard: View {
    @State private var hover = false

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .medium))
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.accentColor.opacity(0.14)))
                .foregroundStyle(Color.accentColor)
            Text("Новый жест").font(.system(size: 13, weight: .medium))
        }
        .frame(maxWidth: .infinity, minHeight: 130)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.primary.opacity(hover ? 0.3 : 0.15), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}

// MARK: - Редактор жеста

struct GestureEditor: View {
    enum Source: Hashable { case library, custom }

    @State var draft: DrawGesture
    let isNew: Bool
    var onSave: (DrawGesture) -> Void
    var onDelete: () -> Void

    @EnvironmentObject var engine: GestureEngine
    @EnvironmentObject var store: ConfigStore
    @Environment(\.dismiss) private var dismiss
    @State private var source: Source = .library

    private let shapeColumns = [GridItem(.adaptive(minimum: 58), spacing: 8)]

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Название", text: $draft.name, prompt: Text("Например, Claude"))
                    Toggle("Жест включён", isOn: $draft.enabled)
                }

                Section("Фигура") {
                    Picker("Фигура", selection: $source) {
                        Text("Из библиотеки").tag(Source.library)
                        Text("Нарисовать свою").tag(Source.custom)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    if source == .library {
                        LazyVGrid(columns: shapeColumns, spacing: 8) {
                            ForEach(ShapeLibrary.all) { shape in
                                shapeTile(shape)
                            }
                        }
                        .padding(.vertical, 4)
                    } else {
                        recorder
                    }
                }

                Section("Действие") {
                    ActionEditor(title: "Что сделать", action: $draft.action)
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                if !isNew {
                    Button("Удалить жест", role: .destructive) {
                        onDelete()
                        dismiss()
                    }
                }
                Spacer()
                Button("Отменить") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Сохранить") {
                    var g = draft
                    if g.name.trimmingCharacters(in: .whitespaces).isEmpty {
                        g.name = g.action.kind == .openApp ? g.action.appName : (g.builtin ?? "Жест")
                    }
                    if source == .library { g.samples = [] } else { g.builtin = nil }
                    onSave(g)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
            .padding(16)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(width: 540, height: 640)
        .onAppear {
            source = (draft.builtin == nil && !draft.samples.isEmpty) ? .custom : .library
            if isNew && draft.builtin == nil && draft.samples.isEmpty { draft.builtin = "C" }
            engine.recorder = { stroke in
                guard source == .custom else { return }
                if draft.samples.count >= 5 { draft.samples.removeFirst() }
                draft.samples.append(stroke)
            }
        }
        .onDisappear { engine.recorder = nil }
    }

    private var canSave: Bool {
        source == .library ? draft.builtin != nil : !draft.samples.isEmpty
    }

    private func shapeTile(_ shape: BuiltinShape) -> some View {
        let selected = draft.builtin == shape.id
        let usedBy = store.settings.gestures.first { $0.builtin == shape.id && $0.id != draft.id }
        return VStack(spacing: 3) {
            StrokeCanvas(points: shape.points, color: selected ? .white : .accentColor, lineWidth: 2.5)
                .frame(width: 34, height: 30)
            Text(shape.name).font(.system(size: 10, weight: .medium))
                .foregroundStyle(selected ? .white : .secondary)
        }
        .frame(width: 58, height: 56)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(selected ? Color.accentColor : Color.primary.opacity(0.05)))
        .overlay(alignment: .topTrailing) {
            if usedBy != nil && !selected {
                Circle().fill(.orange).frame(width: 7, height: 7).padding(5)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { draft.builtin = shape.id }
        .help(usedBy.map { "Уже используется жестом «\($0.name)»" } ?? shape.name)
    }

    @ViewBuilder
    private var recorder: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [6, 4])))
                if !engine.liveStroke.isEmpty {
                    StrokeCanvas(points: engine.liveStroke, color: .accentColor, lineWidth: 5)
                        .padding(18)
                } else if let last = draft.samples.last {
                    StrokeCanvas(points: last, color: .green, lineWidth: 5).padding(18)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "hand.draw").font(.system(size: 28)).foregroundStyle(.secondary)
                        Text("Удерживайте \(store.settings.drawingModifier.short) и нарисуйте фигуру на тачпаде")
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .padding()
                }
            }
            .frame(height: 170)

            HStack(spacing: 8) {
                ForEach(Array(draft.samples.enumerated()), id: \.offset) { _, sample in
                    StrokeCanvas(points: sample, color: .secondary, lineWidth: 2)
                        .frame(width: 34, height: 30)
                        .padding(4)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.05)))
                }
                Spacer()
                Text(sampleHint).font(.caption).foregroundStyle(.secondary)
                if !draft.samples.isEmpty {
                    Button("Очистить") { draft.samples.removeAll() }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var sampleHint: String {
        switch draft.samples.count {
        case 0: "Нарисуйте 2–3 раза"
        case 1: "Ещё 1–2 раза — точнее"
        default: "Образцов: \(draft.samples.count)"
        }
    }
}
