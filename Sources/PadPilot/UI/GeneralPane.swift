import SwiftUI

struct GeneralPane: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var permissions: Permissions
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var confirmReset = false
    @ObservedObject private var lang = Lang.shared

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    AppIconView(size: 60)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("PadPilot").font(.title2.weight(.semibold))
                        Text(L("Жесты в углах, на краях и рисование на тачпаде", "Gestures in the corners, on the edges and drawn on the trackpad"))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle(L("Жесты", "Gestures"), isOn: $store.settings.enabled)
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
                        Text(L("Универсальный доступ", "Accessibility"))
                        Text(permissions.accessibility
                             ? L("Разрешено — PadPilot может нажимать клавиши и блокировать лишние клики.", "Granted — PadPilot can press keys and block stray clicks.")
                             : L("Нужно, чтобы закрывать окна, менять вкладки и не мешать курсору во время жестов.", "Needed to close windows, switch tabs and keep the pointer still during gestures."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if permissions.accessibility {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title3)
                    } else {
                        Button(L("Разрешить…", "Allow…")) { permissions.requestAccessibility() }
                    }
                }
                HStack(spacing: 10) {
                    SettingsIcon(symbol: "rectangle.and.hand.point.up.left.fill", color: .indigo)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Тачпад", "Trackpad"))
                        Text(MultitouchManager.shared.isRunning
                             ? L("Подключено устройств: \(MultitouchManager.shared.deviceCount)", "Connected devices: \(MultitouchManager.shared.deviceCount)")
                             : L("Тачпад не найден", "Trackpad not found"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L("Переподключить", "Reconnect")) { MultitouchManager.shared.start() }
                }
            } header: {
                Text(L("Доступ", "Access"))
            }

            Section(L("Общие", "General")) {
                Picker(L("Язык интерфейса", "Language"), selection: $lang.choice) {
                    ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
                }
                Toggle(L("Запускать при входе в систему", "Launch at login"), isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        LaunchAtLogin.set(on)
                        launchAtLogin = LaunchAtLogin.isEnabled
                    }
                Toggle(L("Отклик тачпада (вибрация)", "Haptic feedback"), isOn: $store.settings.haptics)
                Toggle(L("Показывать подсказки на экране", "Show on-screen hints"), isOn: $store.settings.showHUD)
            }

            Section(L("Чувствительность", "Sensitivity")) {
                ValueSlider(title: L("Размер угловых зон", "Corner zone size"), value: $store.settings.cornerSize,
                            range: 0.08...0.22, step: 0.01) { "\(Int(($0 * 100).rounded())) %" }
                ValueSlider(title: L("Ширина краёв", "Edge width"), value: $store.settings.edgeWidth,
                            range: 0.04...0.12, step: 0.01) { "\(Int(($0 * 100).rounded())) %" }
                ValueSlider(title: L("Время удержания", "Hold duration"), value: $store.settings.holdDuration,
                            range: 0.3...1.2, step: 0.05) { String(format: L("%.2f с", "%.2f s"), $0) }
            }

            Section {
                HStack {
                    Button(L("Открыть файл настроек", "Open settings file")) {
                        ConfigStore.shared.save()
                        NSWorkspace.shared.activateFileViewerSelecting([store.fileURL])
                    }
                    Spacer()
                    Button(L("Сбросить всё…", "Reset everything…"), role: .destructive) { confirmReset = true }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { launchAtLogin = LaunchAtLogin.isEnabled }
        .confirmationDialog(L("Сбросить все настройки PadPilot?", "Reset all PadPilot settings?"), isPresented: $confirmReset) {
            Button(L("Сбросить", "Reset"), role: .destructive) { store.resetToDefaults() }
        } message: {
            Text(L("Углы, края и нарисованные жесты вернутся к исходным.", "Corners, edges and drawn gestures will go back to the defaults."))
        }
    }
}

struct HelpPane: View {
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        Form {
            Section {
                helpRow("square.dashed.inset.filled", .blue, L("Углы", "Corners"),
                        L("Коснитесь угла тачпада одним пальцем. Правый верхний: касание — закрыть окно (⌘W), удержание — завершить программу (⌘Q).", "Touch a corner of the trackpad with one finger. Top-right: tap closes the window (⌘W), hold quits the app (⌘Q)."))
                helpRow("arrow.up.and.down", .orange, L("Края", "Edges"),
                        L("Скользите пальцем вдоль края: справа — громкость, слева — яркость, сверху — вкладки.", "Slide a finger along an edge: right — volume, left — brightness, top — tabs."))
                helpRow("sparkles", Color(white: 0.15), "Grok",
                        L("Выделите текст и нарисуйте с \(store.settings.drawingModifier.short): «?» — объяснить, «T» — перевести, «✓» — исправить прямо в тексте. Обведите что‑нибудь кругом «O» — Grok посмотрит на эту часть экрана. «G» или удержание левого верхнего угла — задать вопрос.", "Select text and draw with \(store.settings.drawingModifier.short) held: “?” explains it, “T” translates, “✓” fixes it right in place. Circle something with “O” and Grok looks at that part of the screen. “G” or holding the top-left corner asks a question."))
                helpRow("scribble.variable", .purple, L("Рисование", "Drawing"),
                        L("Удерживайте \(store.settings.drawingModifier.short) и нарисуйте букву: C — Claude, S — Safari. Добавляйте свои фигуры во вкладке «Рисование».", "Hold \(store.settings.drawingModifier.short) and draw a letter: C — Claude, S — Safari. Add your own shapes in the Drawing tab."))
            }

            Section(L("Чтобы не было случайных срабатываний", "Avoiding accidental triggers")) {
                TipView(symbol: "hand.raised", text: L("Жесты срабатывают только от одного пальца. Два и больше пальцев — это обычная прокрутка и системные жесты, PadPilot их не трогает.", "Gestures use one finger only. Two or more fingers are regular scrolling and system gestures — PadPilot leaves them alone."))
                TipView(symbol: "cursorarrow.click", text: L("Настоящее нажатие на тачпад в углу проходит как обычный клик, а «касание для нажатия» после жеста в углу блокируется.", "A real press in a corner still clicks normally; only tap-to-click after a corner gesture is blocked."))
                TipView(symbol: "slider.horizontal.3", text: L("Если углы или края срабатывают слишком часто, уменьшите их размер во вкладке «Основные».", "If corners or edges trigger too often, make them smaller in the General tab."))
            }

            Section(L("Если что‑то не работает", "If something doesn’t work")) {
                TipView(symbol: "accessibility", text: L("Проверьте, что PadPilot включён в Системных настройках → Конфиденциальность и безопасность → Универсальный доступ. После обновления программы переключатель иногда нужно выключить и включить заново.", "Make sure PadPilot is enabled in System Settings → Privacy & Security → Accessibility. After an update you may need to switch it off and on again."))
                TipView(symbol: "moon.zzz", text: L("После сна тачпад переподключается автоматически. Если жесты пропали — «Основные» → «Переподключить».", "The trackpad reconnects automatically after sleep. If gestures stop working, use General → Reconnect."))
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
