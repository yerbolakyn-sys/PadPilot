import SwiftUI

struct GeneralPane: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var permissions: Permissions
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    AppIconView(size: 60)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("PadPilot").font(.title2.weight(.semibold))
                        Text("Жесты в углах, на краях и рисование на тачпаде")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("Жесты", isOn: $store.settings.enabled)
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .controlSize(.large)
                }
                .padding(.vertical, 4)
            }

            Section {
                HStack(spacing: 10) {
                    SettingsIcon(symbol: "accessibility", color: .blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Универсальный доступ")
                        Text(permissions.accessibility
                             ? "Разрешено — PadPilot может нажимать клавиши и блокировать лишние клики."
                             : "Нужно, чтобы закрывать окна, менять вкладки и не мешать курсору во время жестов.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if permissions.accessibility {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title3)
                    } else {
                        Button("Разрешить…") { permissions.requestAccessibility() }
                    }
                }
                HStack(spacing: 10) {
                    SettingsIcon(symbol: "rectangle.and.hand.point.up.left.fill", color: .indigo)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Тачпад")
                        Text(MultitouchManager.shared.isRunning
                             ? "Подключено устройств: \(MultitouchManager.shared.deviceCount)"
                             : "Тачпад не найден")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Переподключить") { MultitouchManager.shared.start() }
                }
            } header: {
                Text("Доступ")
            }

            Section("Общие") {
                Toggle("Запускать при входе в систему", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        LaunchAtLogin.set(on)
                        launchAtLogin = LaunchAtLogin.isEnabled
                    }
                Toggle("Отклик тачпада (вибрация)", isOn: $store.settings.haptics)
                Toggle("Показывать подсказки на экране", isOn: $store.settings.showHUD)
            }

            Section("Чувствительность") {
                ValueSlider(title: "Размер угловых зон", value: $store.settings.cornerSize,
                            range: 0.08...0.22, step: 0.01) { "\(Int(($0 * 100).rounded())) %" }
                ValueSlider(title: "Ширина краёв", value: $store.settings.edgeWidth,
                            range: 0.04...0.12, step: 0.01) { "\(Int(($0 * 100).rounded())) %" }
                ValueSlider(title: "Время удержания", value: $store.settings.holdDuration,
                            range: 0.3...1.2, step: 0.05) { String(format: "%.2f с", $0) }
            }

            Section {
                HStack {
                    Button("Открыть файл настроек") {
                        ConfigStore.shared.save()
                        NSWorkspace.shared.activateFileViewerSelecting([store.fileURL])
                    }
                    Spacer()
                    Button("Сбросить всё…", role: .destructive) { confirmReset = true }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { launchAtLogin = LaunchAtLogin.isEnabled }
        .confirmationDialog("Сбросить все настройки PadPilot?", isPresented: $confirmReset) {
            Button("Сбросить", role: .destructive) { store.resetToDefaults() }
        } message: {
            Text("Углы, края и нарисованные жесты вернутся к исходным.")
        }
    }
}

struct HelpPane: View {
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        Form {
            Section {
                helpRow("square.dashed.inset.filled", .blue, "Углы",
                        "Коснитесь угла тачпада одним пальцем. Правый верхний: касание — закрыть окно (⌘W), удержание — завершить программу (⌘Q).")
                helpRow("arrow.up.and.down", .orange, "Края",
                        "Скользите пальцем вдоль края: справа — громкость, слева — яркость, сверху — вкладки.")
                helpRow("sparkles", Color(white: 0.15), "Grok",
                        "Выделите текст и нарисуйте с \(store.settings.drawingModifier.short): «?» — объяснить, «T» — перевести, «✓» — исправить прямо в тексте. Обведите что‑нибудь кругом «O» — Grok посмотрит на эту часть экрана. «G» или удержание левого верхнего угла — задать вопрос.")
                helpRow("scribble.variable", .purple, "Рисование",
                        "Удерживайте \(store.settings.drawingModifier.short) и нарисуйте букву: C — Claude, S — Safari. Добавляйте свои фигуры во вкладке «Рисование».")
            }

            Section("Чтобы не было случайных срабатываний") {
                TipView(symbol: "hand.raised", text: "Жесты срабатывают только от одного пальца. Два и больше пальцев — это обычная прокрутка и системные жесты, PadPilot их не трогает.")
                TipView(symbol: "cursorarrow.click", text: "Настоящее нажатие на тачпад в углу проходит как обычный клик, а «касание для нажатия» после жеста в углу блокируется.")
                TipView(symbol: "slider.horizontal.3", text: "Если углы или края срабатывают слишком часто, уменьшите их размер во вкладке «Основные».")
            }

            Section("Если что‑то не работает") {
                TipView(symbol: "accessibility", text: "Проверьте, что PadPilot включён в Системных настройках → Конфиденциальность и безопасность → Универсальный доступ. После обновления программы переключатель иногда нужно выключить и включить заново.")
                TipView(symbol: "moon.zzz", text: "После сна тачпад переподключается автоматически. Если жесты пропали — «Основные» → «Переподключить».")
            }
        }
        .formStyle(.grouped)
    }

    private func helpRow(_ symbol: String, _ color: Color, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            SettingsIcon(symbol: symbol, color: color, size: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
    }
}
