import AVFoundation
import SwiftUI

struct ToolsTab: View {
    let onPickColor: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            QuickSettingsCard().staggeredAppear(0, step: 0.06, base: 0.08)
            SystemStatsCard().staggeredAppear(1, step: 0.06, base: 0.08)
            ColorPickerCard(onPick: onPickColor).frame(width: 150).staggeredAppear(2, step: 0.06, base: 0.08)
        }
    }
}

// MARK: - Hızlı ayarlar

private struct QuickSettingsCard: View {
    @ObservedObject private var quick = QuickSettings.shared

    var body: some View {
        WidgetCard {
            VStack(alignment: .leading, spacing: 8) {
                Label(L("Hızlı ayarlar", "Quick settings"), systemImage: "switch.2")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    GridRow {
                        toggle(L("Karanlık", "Dark mode"), quick.isDark ? "moon.fill" : "sun.max.fill",
                               isOn: quick.isDark, tint: Theme.deep) { quick.toggleDarkMode() }
                        toggle(L("Uyanık tut", "Stay awake"), quick.keepAwake ? "cup.and.saucer.fill" : "cup.and.saucer",
                               isOn: quick.keepAwake, tint: Theme.deep) { quick.toggleKeepAwake() }
                    }
                    GridRow {
                        toggle(L("Simgeleri gizle", "Hide icons"), quick.desktopIconsHidden ? "eye.slash.fill" : "eye",
                               isOn: quick.desktopIconsHidden, tint: Theme.deep) { quick.toggleDesktopIcons() }
                        toggle(L("Odak", "Focus"), "moon.circle.fill", isOn: false, tint: Theme.deep) { quick.toggleFocus() }
                            .help(quick.focusShortcutExists == true
                                  ? L("Odak'ı aç/kapat (\"\(QuickSettings.focusShortcutName)\" kısayolu)",
                                      "Toggle Focus (\"\(QuickSettings.focusShortcutName)\" shortcut)")
                                  : L("Kısayollar'da \"\(QuickSettings.focusShortcutName)\" adlı, Odak'ı aç/kapatan bir kısayol oluşturun. Tıklayınca Kısayollar açılır.",
                                      "Create a shortcut named \"\(QuickSettings.focusShortcutName)\" in Shortcuts that toggles Focus. Click to open Shortcuts."))
                    }
                }
                if let error = quick.lastError {
                    Text(error).font(.system(size: 9)).foregroundStyle(.orange).lineLimit(2)
                }
            }
        }
        .onAppear {
            quick.checkFocusShortcut()
            quick.syncDesktopIcons()
        }
    }

    private func toggle(_ title: String, _ symbol: String, isOn: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .magicSymbolReplace()
                    .foregroundStyle(isOn ? .white : .secondary)
                    .frame(width: 30, height: 30)
                    .background(isOn ? tint : .white.opacity(0.1), in: Circle())
                Text(title).font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .animation(.liquidSnappy, value: isOn)
        }
        .buttonStyle(BouncyButtonStyle(pressedScale: 0.9))
    }
}

// MARK: - Sistem durumu

private struct SystemStatsCard: View {
    @ObservedObject private var stats = SystemStats.shared

    var body: some View {
        WidgetCard {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Label(L("Sistem", "System"), systemImage: "gauge.with.dots.needle.67percent")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    Spacer()
                    if stats.isMonitoring {
                        Button { withAnimation(.liquid) { stats.stop() } } label: {
                            Image(systemName: "stop.fill").font(.system(size: 9, weight: .bold))
                                .frame(width: 20, height: 16)
                        }
                        .buttonStyle(.bouncy).foregroundStyle(.secondary)
                        .help(L("Ölçümü durdur", "Stop monitoring"))
                    }
                }
                if stats.isMonitoring { monitor.transition(.opacity) } else { prompt.transition(.opacity) }
            }
            .animation(.liquid, value: stats.isMonitoring)
        }
        // Sekmeden çıkınca ya da panel kapanınca ölçüm durur, bellek bırakılır.
        .onDisappear { stats.stop() }
    }

    private var prompt: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("CPU, GPU, bellek ve ağ. Yalnızca siz açınca ölçülür.",
                   "CPU, GPU, memory and network. Measured only when you turn it on."))
                .font(.system(size: 10)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                withAnimation(.liquid) { stats.start() }
            } label: {
                Label(L("Göster", "Show"), systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(FlatButtonStyle(prominent: true))
        }
        .frame(maxHeight: .infinity)
    }

    private var monitor: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                metric("CPU", stats.cpu, history: stats.cpuHistory)
                if let gpu = stats.gpu {
                    metric("GPU", gpu, history: stats.gpuHistory)
                }
            }

            HStack(alignment: .firstTextBaseline) {
                Text(L("Bellek", "Memory")).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                Text("\(SystemStats.formatBytes(stats.memoryUsed)) / \(SystemStats.formatBytes(stats.memoryTotal))")
                    .font(.system(size: 10)).monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.12))
                    Capsule()
                        .fill(stats.memory > 0.85 ? Color.red : Theme.glow)
                        .frame(width: geo.size.width * stats.memory)
                        .animation(.liquid, value: stats.memory)
                }
            }
            .frame(height: 5)

            HStack(spacing: 10) {
                Label(SystemStats.formatRate(stats.download), systemImage: "arrow.down")
                Label(SystemStats.formatRate(stats.upload), systemImage: "arrow.up")
            }
            .font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
            .lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private func metric(_ title: String, _ value: Double, history: [Double]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 2)
                Text(L("%\(Int((value * 100).rounded()))", "\(Int((value * 100).rounded()))%"))
                    .font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText(value: value))
                    .animation(.snappy, value: value)
            }
            Sparkline(values: history, maxValue: 1, color: value > 0.85 ? .red : Theme.glow)
                .frame(height: 20)
        }
    }
}

/// Son değerlerin dolgulu küçük çizgi grafiği.
struct Sparkline: View {
    let values: [Double]
    /// nil ise en büyük değere göre ölçeklenir.
    var maxValue: Double?
    var color: Color = Theme.glow

    var body: some View {
        GeometryReader { geo in
            let top = max(maxValue ?? (values.max() ?? 1), 0.0001)
            let step = geo.size.width / CGFloat(max(values.count - 1, 1))
            let points = values.enumerated().map { i, v in
                CGPoint(x: CGFloat(i) * step, y: geo.size.height * (1 - CGFloat(min(v / top, 1))))
            }
            ZStack {
                Path { p in
                    guard let first = points.first else { return }
                    p.move(to: CGPoint(x: first.x, y: geo.size.height))
                    points.forEach { p.addLine(to: $0) }
                    p.addLine(to: CGPoint(x: points.last!.x, y: geo.size.height))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                Path { p in p.addLines(points) }
                    .stroke(color, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
            }
        }
        .animation(.linear(duration: 0.9), value: values)
    }
}

// MARK: - Renk seçici

private struct ColorPickerCard: View {
    let onPick: () -> Void
    @ObservedObject private var picker = ColorPickerStore.shared

    var body: some View {
        WidgetCard {
            VStack(alignment: .leading, spacing: 8) {
                Button(action: onPick) {
                    HStack(spacing: 6) {
                        Image(systemName: "eyedropper.halffull")
                        Text(L("Renk seç", "Pick color")).fontWeight(.semibold)
                    }
                    .font(.system(size: 11))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(LinearGradient(colors: [.pink, .orange, .yellow, .green, .cyan, .purple],
                                               startPoint: .leading, endPoint: .trailing).opacity(0.45),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(BouncyButtonStyle(pressedScale: 0.94))
                .help(L("Ekrandan bir renk seçin; HEX kodu panoya kopyalanır", "Pick a color on screen; its HEX code is copied"))

                if picker.recent.isEmpty {
                    Text(L("Seçtiğiniz renkler burada birikir.", "Colors you pick show up here."))
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 5), spacing: 5) {
                        ForEach(picker.recent, id: \.self) { hex in
                            Button { picker.copy(hex) } label: {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color(nsColor: ColorPickerStore.color(hex)))
                                    .frame(height: 20)
                                    .overlay {
                                        if picker.justCopied == hex {
                                            Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy))
                                                .foregroundStyle(.white).shadow(radius: 2)
                                                .transition(.scale.combined(with: .opacity))
                                        }
                                    }
                                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(.white.opacity(0.2), lineWidth: 0.5))
                            }
                            .buttonStyle(BouncyButtonStyle(pressedScale: 0.85))
                            .help(L("\(hex) kopyala", "Copy \(hex)"))
                        }
                    }
                    .animation(.liquidSnappy, value: picker.recent)
                    .animation(.liquidSnappy, value: picker.justCopied)
                    if let hex = picker.justCopied ?? picker.recent.first {
                        Text(hex).font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .contentTransition(.interpolate)
                    }
                }
            }
        }
    }
}

// MARK: - Ayna

struct MirrorTab: View {
    @ObservedObject private var mirror = CameraMirror.shared

    var body: some View {
        WidgetCard {
            ZStack {
                switch mirror.status {
                case .denied:
                    VStack(spacing: 8) {
                        EmptyState(symbol: "video.slash", title: L("Kamera izni gerekli", "Camera access needed"),
                                   detail: L("Sistem Ayarları › Gizlilik › Kamera'dan BarTouch'a izin verin.",
                                             "Allow BarTouch in System Settings › Privacy › Camera."))
                        Button(L("Ayarları aç", "Open Settings")) { mirror.openPrivacySettings() }
                            .controlSize(.small)
                    }
                case .unavailable:
                    EmptyState(symbol: "video.slash", title: L("Kamera bulunamadı", "No camera found"),
                               detail: L("Bu Mac'te kullanılabilir bir kamera yok.", "There's no available camera."))
                case .idle, .running:
                    CameraPreview(session: mirror.session)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(alignment: .bottomLeading) {
                            Label(L("Yalnızca bu sekme açıkken çalışır", "Only runs while this tab is open"), systemImage: "lock.fill")
                                .font(.system(size: 9)).padding(.horizontal, 7).padding(.vertical, 3)
                                .background(.black.opacity(0.45), in: Capsule())
                                .padding(8)
                        }
                        .opacity(mirror.status == .running ? 1 : 0)
                        .animation(.easeInOut(duration: 0.4), value: mirror.status)
                }
            }
        }
        .onAppear { mirror.start() }
        .onDisappear { mirror.stop() }
    }
}

private final class PreviewView: NSView {
    let previewLayer = AVCaptureVideoPreviewLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        previewLayer.videoGravity = .resizeAspectFill
        layer?.addSublayer(previewLayer)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        previewLayer.frame = bounds
        // Ayna gibi: sağ el sağda görünsün.
        if let connection = previewLayer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
    }
}

private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        return view
    }

    func updateNSView(_ view: PreviewView, context: Context) {}
}
