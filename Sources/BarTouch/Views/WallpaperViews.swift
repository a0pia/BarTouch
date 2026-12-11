import SwiftUI
import AVFoundation
import ServiceManagement
import UniformTypeIdentifiers

/// Gömülü canlı duvar kağıdını yönetir: video seçme, duraklatma, pil ve girişte başlatma ayarları.
struct WallpaperTab: View {
    @ObservedObject private var wallpaper = WallpaperController.shared
    @StateObject private var loginRefresh = ViewFlag()

    var body: some View {
        HStack(spacing: 10) {
            preview
                .frame(width: 200)
                .staggeredAppear(0, step: 0.06, base: 0.08)

            WidgetCard {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Label(L("Canlı duvar kağıdı", "Live wallpaper"), systemImage: "play.rectangle.on.rectangle")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        // Kapatınca video tamamen kaldırılır ve normal duvar kağıdına dönülür.
                        Toggle(L("Açık", "On"), isOn: Binding(
                            get: { wallpaper.isEnabled }, set: { wallpaper.isEnabled = $0 }))
                            .labelsHidden()
                            .help(wallpaper.isEnabled ? L("Kapat: normal duvar kağıdına dön", "Turn off: return to normal wallpaper") : L("Canlı duvar kağıdını aç", "Turn on live wallpaper"))
                    }

                    Text(wallpaper.videoURL?.lastPathComponent ?? L("Video seçilmedi", "No video selected"))
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1).truncationMode(.middle)
                    Text(statusText)
                        .font(.system(size: 10))
                        .foregroundStyle(wallpaper.isPlaying ? .green : .secondary)
                        .lineLimit(1).truncationMode(.tail)
                        .contentTransition(.interpolate)

                    // Yer yetmezse butonlar yalnızca simgeye düşer; üst üste binmez.
                    ViewThatFits(in: .horizontal) {
                        actionButtons(compact: false)
                        actionButtons(compact: true)
                    }

                    Spacer(minLength: 0)

                    Group {
                        Toggle(L("Pildeyken duraklat", "Pause on battery"), isOn: Binding(
                            get: { wallpaper.pauseOnBattery }, set: { wallpaper.pauseOnBattery = $0 }))
                        Toggle(L("Girişte başlat", "Launch at login"), isOn: Binding(
                            get: { _ = loginRefresh.on; return SMAppService.mainApp.status == .enabled },
                            set: { setLaunchAtLogin($0) }))
                            .help(L("BarTouch'ı girişte başlat", "Open BarTouch at login"))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 11))
                .animation(.liquidSnappy, value: wallpaper.videoURL)
                .animation(.liquidSnappy, value: wallpaper.isPlaying)
                .animation(.liquidSnappy, value: wallpaper.isEnabled)
            }
            .staggeredAppear(1, step: 0.06, base: 0.08)
        }
    }

    private var statusText: String {
        if wallpaper.videoURL == nil { return L("Masaüstünde oynatılacak bir video seçin.", "Choose a video to play on the desktop.") }
        if !wallpaper.isEnabled { return L("Kapalı — normal duvar kağıdı", "Off — normal wallpaper") }
        if wallpaper.isPlaying { return L("Oynatılıyor", "Playing") }
        return wallpaper.pauseReason ?? L("Duraklatıldı", "Paused")
    }

    private var preview: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        // Boyutu Color.clear belirler; "doldur" kipindeki video karesi taşsa da yerleşimi büyütemez.
        return Color.clear.overlay {
            if wallpaper.videoURL != nil {
                // Masaüstündeki videonun kendisi; duraklayınca son karede kalır.
                ZStack {
                    if let image = wallpaper.thumbnail {
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    }
                    LivePlayerView(player: wallpaper.previewPlayer)
                }
                .transition(.blurPop)
            } else {
                Image(systemName: "film")
                    .font(.system(size: 26)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white.opacity(0.08))
            }
            if wallpaper.videoURL != nil, !wallpaper.isEnabled || wallpaper.userPaused {
                Image(systemName: wallpaper.isEnabled ? "play.fill" : "power")
                    .font(.system(size: 16, weight: .bold))
                    .frame(width: 38, height: 38)
                    .background(.black.opacity(0.45), in: Circle())
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(shape)
        .overlay(shape.stroke(.white.opacity(0.08), lineWidth: 0.8))
        .contentShape(shape)
        .onTapGesture {
            if wallpaper.videoURL == nil { chooseVideo() }
            else if !wallpaper.isEnabled { wallpaper.isEnabled = true }
            else { wallpaper.userPaused.toggle() }
        }
        .hoverLift(1.02, highlight: false)
        .animation(.liquid, value: wallpaper.thumbnail)
        .help(wallpaper.videoURL == nil ? L("Video seç", "Choose video") : !wallpaper.isEnabled ? L("Aç", "Turn on") : wallpaper.userPaused ? L("Devam ettir", "Resume") : L("Duraklat", "Pause"))
        .onAppear { wallpaper.previewVisible = true }
        .onDisappear { wallpaper.previewVisible = false }
    }

    private func actionButtons(compact: Bool) -> some View {
        HStack(spacing: 6) {
            pill(wallpaper.videoURL == nil ? L("Video Seç…", "Choose Video…") : L("Değiştir…", "Change…"), "film", compact: compact && wallpaper.videoURL != nil) {
                chooseVideo()
            }
            if wallpaper.videoURL != nil {
                if wallpaper.isEnabled {
                    pill(wallpaper.userPaused ? L("Devam", "Resume") : L("Duraklat", "Pause"),
                         wallpaper.userPaused ? "play.fill" : "pause.fill", compact: compact) {
                        wallpaper.userPaused.toggle()
                    }
                }
                pill(L("Kaldır", "Remove"), "xmark", compact: compact) { wallpaper.clearVideo() }
            }
        }
        .fixedSize()
    }

    private func pill(_ title: String, _ symbol: String, compact: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if compact {
                    Image(systemName: symbol).frame(width: 14)
                } else {
                    Label(title, systemImage: symbol)
                }
            }
            .font(.system(size: 11, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(.white.opacity(0.1), in: Capsule())
        }
        .buttonStyle(.bouncy)
        .hoverLift(1.05)
        .help(title)
    }

    private func chooseVideo() {
        let panel = NSOpenPanel()
        panel.title = L("Duvar kağıdı için video seç", "Choose a Video for the Wallpaper")
        panel.allowedContentTypes = [.movie]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated {
                let wallpaper = WallpaperController.shared
                wallpaper.userPaused = false
                wallpaper.setVideo(url)
                wallpaper.isEnabled = true
            }
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = L("Girişte başlatma ayarlanamadı", "Couldn’t set launch at login")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
        loginRefresh.on.toggle()
    }
}

/// Oynatıcıyı SwiftUI içinde gösteren katman (masaüstü penceresindeki gibi doldurarak).
private struct LivePlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> NSView {
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspectFill
        let view = NSView()
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
