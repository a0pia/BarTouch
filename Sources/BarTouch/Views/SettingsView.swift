import SwiftUI
import UniformTypeIdentifiers

/// Panelin içinde açılan ayarlar.
///
/// Performans ve görünüm notu: macOS'te gruplu `Form`/`List` ve AppKit denetimleri panelin efektleri
/// altında her karede yeniden çiziliyor ve koyu panelde tutarsız görünüyordu. Ayarlar düz SwiftUI
/// yığınları ve `FlatControls.swift`'teki düz denetimlerle kurulur.
struct SettingsView: View {
    var body: some View {
        ScrollView(showsIndicators: false) {
            SettingsContent()
        }
    }
}

/// Ayarların kendisi (kaydırma görünümünden ayrı, önizleme ve testte tek başına çizilebilsin diye).
struct SettingsContent: View {
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var calendar = CalendarService.shared
    @ObservedObject private var updates = UpdateChecker.shared

    var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                section(L("Genel", "General")) {
                    row(L("Dil", "Language")) {
                        FlatSegmented(options: [(AppLanguage.system, L("Sistem", "System")),
                                                (.tr, "Türkçe"), (.en, "English")],
                                      selection: $settings.language)
                    }
                    row(L("Panel açılışı", "Open panel")) {
                        FlatSegmented(options: [(AppSettings.OpenMode.hover, L("Bekleyince", "On hover")),
                                                (.click, L("Tıklayınca", "On click"))],
                                      selection: $settings.openMode)
                    }
                    sliderRow(L("Bekleme süresi", "Hover delay"), value: $settings.dwellDuration, range: 0.2...2,
                              text: String(format: "%.1f %@", settings.dwellDuration, L("sn", "s")))
                        .disabled(settings.openMode == .click)
                        .opacity(settings.openMode == .click ? 0.4 : 1)
                    sliderRow(L("Kapanma gecikmesi", "Close delay"), value: $settings.closeDelay, range: 0.2...3,
                              text: String(format: "%.1f %@", settings.closeDelay, L("sn", "s")))
                    toggleRow(L("Aşağı kaydırma / çift tıklama ekran görüntüsü açsın", "Swipe down / double-click opens Screenshot"),
                              isOn: $settings.swipeOpensScreenshot)
                    row(L("Çentiği göster", "Show the notch on")) {
                        FlatSegmented(options: [(AppSettings.ScreenMode.internalDisplay, L("Dahili", "Built-in")),
                                                (.followMouse, L("Fare", "Mouse")),
                                                (.allDisplays, L("Hepsi", "All"))],
                                      selection: $settings.screenMode)
                    }
                    row(L("Çentiksiz ekranda", "On screens without a notch")) {
                        FlatSegmented(options: [(AppSettings.NotchlessMode.always, L("Hep göster", "Always")),
                                                (.onHover, L("Üzerindeyken", "On hover")),
                                                (.hidden, L("Gizle", "Hidden"))],
                                      selection: $settings.notchlessMode)
                    }
                    toggleRow(L("Tam ekran uygulamalarda açılmasın", "Don't open over full-screen apps"),
                              isOn: $settings.disabledInFullScreen)
                    toggleRow(L("Genel kısayollar: ⌃⌥N paneli açar, ⌃⌥V panoyu açar", "Global shortcuts: ⌃⌥N toggles the panel, ⌃⌥V opens the clipboard"),
                              isOn: $settings.globalShortcuts)
                    toggleRow(L("Girişte başlat", "Launch at login"),
                              isOn: Binding(get: { settings.launchAtLogin }, set: { settings.launchAtLogin = $0 }))
                    if let error = settings.lastError {
                        Text(error).font(.system(size: 10)).foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
                    }
                }

                section(L("Yedek", "Backup"), footer: L("İçe aktarınca BarTouch yeniden başlar.", "BarTouch restarts after importing.")) {
                    row(L("Ayarları dosyaya aktar", "Export settings to a file")) {
                        Button(L("Dışa aktar", "Export")) { settings.exportToFile() }.buttonStyle(FlatButtonStyle())
                    }
                    row(L("Ayarları dosyadan al", "Import settings from a file")) {
                        Button(L("İçe aktar", "Import")) { settings.importFromFile() }.buttonStyle(FlatButtonStyle())
                    }
                }

                section(L("Güncellemeler", "Updates")) {
                    toggleRow(L("Yeni sürümleri günde bir denetle", "Check for new versions daily"), isOn: $settings.checksForUpdates)
                    if let version = updates.newVersion {
                        row(L("Yeni sürüm var: \(version)", "New version available: \(version)")) {
                            Button(L("İndir", "Download")) { updates.openReleasePage() }
                                .buttonStyle(FlatButtonStyle(prominent: true))
                        }
                    }
                }
                .onAppear { updates.checkIfDue() }

                section(L("Görünüm", "Appearance")) {
                    row(L("Tema", "Theme")) {
                        HStack(spacing: 10) {
                            ForEach(AppTheme.allCases) { theme in
                                ThemeSwatch(theme: theme, isSelected: settings.theme == theme) {
                                    settings.theme = theme
                                }
                            }
                        }
                    }
                    sliderRow(L("Panel opaklığı", "Panel opacity"), value: $settings.panelOpacity, range: 0.5...1,
                              text: percentText(Int((settings.panelOpacity * 100).rounded())))
                    row(L("Animasyonlar", "Animations")) {
                        FlatSegmented(options: [(AppSettings.MotionLevel.full, L("Tam", "Full")),
                                                (.reduced, L("Sade", "Reduced")),
                                                (.minimal, L("En az", "Minimal"))],
                                      selection: $settings.motion)
                    }
                    toggleRow(L("Ses ve parlaklık göstergesi", "Volume & brightness indicator"), isOn: $settings.showsLevelHUD)
                    toggleRow(L("Çentikte kaydırarak sesi ayarla", "Scroll over the notch to change volume"),
                              isOn: $settings.scrollAdjustsVolume)
                }

                section(L("Sekmeler", "Tabs"), footer: L("Gizlenen sekmeler üst şeritte görünmez.",
                                                         "Hidden tabs don't appear in the top bar.")) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                        ForEach(NotchViewModel.Tab.allCases, id: \.self) { tab in
                            TabChip(tab: tab, isVisible: !settings.hiddenTabs.contains(tab.rawValue)) {
                                toggle(tab)
                            }
                        }
                    }
                    .padding(.vertical, 10)
                }

                section(L("Pano", "Clipboard"),
                        footer: L("Gizli işaretlenen öğeler diske yazılmaz; BarTouch yeniden başlayınca silinir.",
                                  "Items marked hidden are never written to disk; they're gone after BarTouch restarts.")) {
                    toggleRow(L("Pano geçmişini kaydet", "Save clipboard history to disk"), isOn: $settings.clipboardSavesHistory)
                    toggleRow(L("Geçmişi duraklat", "Pause history"), isOn: $settings.clipboardPaused)
                    toggleRow(L("Öğeye tıklayınca otomatik yapıştır (Erişilebilirlik izni)", "Paste automatically on click (needs Accessibility)"),
                              isOn: $settings.clipboardPastes)
                    row(L("Şu uygulamalardan kopyalananları kaydetme", "Don't record copies from")) {
                        Button(L("Uygulama ekle", "Add app")) { addExcludedApp() }
                            .buttonStyle(FlatButtonStyle())
                    }
                    ForEach(settings.clipboardExcludedApps.sorted(), id: \.self) { id in
                        row(appName(id)) {
                            Button(L("Kaldır", "Remove")) { settings.clipboardExcludedApps.remove(id) }
                                .buttonStyle(FlatButtonStyle())
                        }
                    }
                }

                section("Pomodoro") {
                    stepperRow(L("Odak", "Focus"), value: $settings.pomodoroWork, range: 5...120, step: 5)
                    stepperRow(L("Kısa mola", "Short break"), value: $settings.pomodoroBreak, range: 1...30, step: 1)
                    stepperRow(L("Uzun mola", "Long break"), value: $settings.pomodoroLongBreak, range: 5...60, step: 5)
                    toggleRow(L("Sıradaki aşamayı otomatik başlat", "Start the next phase automatically"),
                              isOn: $settings.pomodoroAutoAdvance)
                }

                section(L("Zamanlayıcı", "Timer")) {
                    toggleRow(L("Süre dolunca sistem bildirimi de gönder", "Also send a system notification when time's up"),
                              isOn: $settings.timerSystemNotification)
                }

                section(L("Takvim", "Calendar")) {
                    row(L("Etkinlik uyarısı", "Event reminder")) {
                        FlatSegmented(options: [(0, L("Kapalı", "Off"))] + [1, 5, 10, 15].map { ($0, L("\($0) dk", "\($0) min")) },
                                      selection: $settings.calendarAlertMinutes)
                    }
                    if !calendar.hasAccess {
                        row(calendar.isDenied
                            ? L("Takvim izni kapalı (Sistem Ayarları › Gizlilik › Takvimler)",
                                "Calendar access is off (System Settings › Privacy › Calendars)")
                            : L("Takvime erişim verilmedi", "Calendar access not granted")) {
                            if !calendar.isDenied {
                                Button(L("İzin ver", "Allow")) { calendar.requestAccess() }
                                    .buttonStyle(FlatButtonStyle(prominent: true))
                            }
                        }
                    }
                }

                section(L("Odak kısayolu", "Focus shortcut"),
                        footer: L("Araçlar'daki Odak düğmesi Kısayollar'da \"\(QuickSettings.focusShortcutName)\" adlı kısayolu çalıştırır. Kısayola \"Odak'ı Ayarla\" eylemini ekleyip \"Aç/Kapat\"ı seçin.",
                                  "The Focus button in Tools runs a shortcut named \"\(QuickSettings.focusShortcutName)\". Create it in Shortcuts with the \"Set Focus\" action set to \"Toggle\".")) {
                    row(L("Kısayol", "Shortcut")) {
                        Button(L("Kısayollar'ı aç", "Open Shortcuts")) {
                            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Shortcuts.app"))
                        }
                        .buttonStyle(FlatButtonStyle())
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
    }

    /// Kurulu değilse paket kimliği gösterilir.
    private func appName(_ bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path)
    }

    private func addExcludedApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { response in
            guard response == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
            MainActor.assumeIsolated { _ = AppSettings.shared.clipboardExcludedApps.insert(id) }
        }
    }

    private func toggle(_ tab: NotchViewModel.Tab) {
        withAnimation(.liquidSnappy) {
            if settings.hiddenTabs.contains(tab.rawValue) {
                settings.hiddenTabs.remove(tab.rawValue)
            } else if settings.hiddenTabs.count < NotchViewModel.Tab.allCases.count - 1 {
                // En az bir sekme görünür kalmalı.
                settings.hiddenTabs.insert(tab.rawValue)
            }
        }
    }

    // MARK: - Yapı taşları

    /// Başlık + satırları tek bir düz kartta toplayan bölüm. Satırlar arasında ince ayraç çizgisi.
    private func section<Content: View>(_ title: String, footer: String? = nil,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased(with: AppSettings.shared.language.locale))
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
            _VariadicView.Tree(DividedRows()) { content() }
                .padding(.horizontal, 12)
                .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            if let footer {
                Text(footer).font(.system(size: 10)).foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func row<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.system(size: 12))
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            control()
        }
        .frame(minHeight: 40)
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        row(title) { FlatToggle(isOn: isOn) }
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, text: String) -> some View {
        row(title) {
            FlatSlider(value: value, range: range).frame(width: 200)
            Text(text).font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
    }

    private func stepperRow(_ title: String, value: Binding<Int>, range: ClosedRange<Int>, step: Int) -> some View {
        row(title) {
            FlatStepper(value: value, range: range, step: step) { L("\($0) dk", "\($0) min") }
        }
    }
}

/// Bölüm kartındaki satırları alt alta dizip aralarına ince ayraç koyar.
private struct DividedRows: _VariadicView_MultiViewRoot {
    func body(children: _VariadicView.Children) -> some View {
        VStack(spacing: 0) {
            ForEach(children) { child in
                child
                if child.id != children.last?.id {
                    Rectangle().fill(.white.opacity(0.06)).frame(height: 1)
                }
            }
        }
    }
}

private struct ThemeSwatch: View {
    let theme: AppTheme
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color(nsColor: theme.glowNS))
                .frame(width: 18, height: 18)
                .padding(3)
                .overlay(Circle().stroke(.white.opacity(isSelected ? 0.9 : 0), lineWidth: 1.5))
                .contentShape(Circle())
        }
        .buttonStyle(BouncyButtonStyle(pressedScale: 0.85))
        .help(theme.title)
    }
}

private struct TabChip: View {
    let tab: NotchViewModel.Tab
    let isVisible: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: tab.symbol).font(.system(size: 10)).frame(width: 14)
                Text(tab.title).font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if isVisible {
                    Image(systemName: "checkmark").font(.system(size: 8, weight: .bold))
                }
            }
            .foregroundStyle(isVisible ? .white : .secondary)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(isVisible ? Theme.deep.opacity(0.6) : .white.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(BouncyButtonStyle(pressedScale: 0.94))
    }
}
