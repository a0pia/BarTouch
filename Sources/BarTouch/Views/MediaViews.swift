import SwiftUI

struct MediaTab: View {
    var body: some View {
        HStack(spacing: 10) {
            SpotifyCard().staggeredAppear(0, step: 0.07, base: 0.08)
        }
    }
}

// MARK: - Ortak parçalar

struct IconButton: View {
    let symbol: String
    /// VoiceOver'ın okuduğu ad.
    let label: String
    var size: CGFloat = 15
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .magicSymbolReplace()
                .frame(width: size + 16, height: size + 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(.bouncy)
        .hoverLift(1.15)
        .animation(.liquidSnappy, value: symbol)
        .accessibilityLabel(label)
    }
}

/// Tıklanarak ya da sürüklenerek konum seçilebilen ilerleme çubuğu.
struct ProgressBar: View {
    let fraction: Double
    var tint: Color = .white
    /// Sürükleme sırasında anlık konum.
    var onScrub: ((Double) -> Void)?
    /// Bırakıldığında son konum.
    var onSeek: ((Double) -> Void)?

    var body: some View {
        GeometryReader { geo in
            let f = max(0, min(1, fraction))
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.15)).frame(height: 4)
                Capsule().fill(tint).frame(width: geo.size.width * f, height: 4)
                    .shadow(color: tint.opacity(0.25), radius: 1)
                    .animation(.linear(duration: 0.9), value: f)
                Circle().fill(.white)
                    .frame(width: 10, height: 10)
                    .offset(x: geo.size.width * f - 5)
                    .animation(.linear(duration: 0.9), value: f)
                    .opacity(onSeek == nil ? 0 : 1)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { onScrub?(max(0, min(1, $0.location.x / geo.size.width))) }
                .onEnded { onSeek?(max(0, min(1, $0.location.x / geo.size.width))) })
        }
        .frame(height: 12)
    }
}

struct EmptyState: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(.secondary)
                .symbolEffect(.pulse)
            Text(title).font(.system(size: 12, weight: .semibold))
            Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Spotify

private struct SpotifyCard: View {
    @ObservedObject private var spotify = SpotifyController.shared
    @ObservedObject private var artwork = ArtworkStore.shared
    @AppStorage(NotchViewModel.liveActivityKey) private var showsBar = true
    private static let spotifyGreen = Color(red: 0.12, green: 0.84, blue: 0.38)

    var body: some View {
        let palette = artwork.palette(for: spotify.track?.artworkURL)
        // Vurgu rengi kapaktan gelir; kapak yoksa Spotify yeşili.
        let green = palette?.accent ?? Self.spotifyGreen
        WidgetCard(backdrop: palette.map { p in
            AnyView(ArtworkBackdrop(palette: p, animating: spotify.track?.isPlaying == true)
                .opacity(0.42)
                .overlay(LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.45)],
                                        startPoint: .top, endPoint: .bottom))
                .id(spotify.track?.artworkURL))
        }) {
            if let t = spotify.track {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        ArtworkImage(url: t.artworkURL) {
                            Image(systemName: "music.note").foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(.white.opacity(0.1))
                        }
                        .frame(width: 54, height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .shadow(color: .black.opacity(t.isPlaying ? 0.3 : 0), radius: 3, y: 1)
                        .scaleEffect(t.isPlaying ? 1 : 0.9)
                        .animation(.liquid, value: t.isPlaying)
                        .id(t.artworkURL)
                        .transition(.blurPop)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Label("Spotify", systemImage: "music.note")
                                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(green)
                                EqualizerBars(isPlaying: t.isPlaying, color: green)
                                Spacer(minLength: 4)
                                // Kapalı çentikteki şarkı şeridini aç/kapat.
                                Text(L("Çentikte göster", "Show in notch"))
                                    .font(.system(size: 9)).foregroundStyle(.secondary)
                                FlatToggle(isOn: $showsBar)
                                    .accessibilityLabel(L("Çentikte göster", "Show in notch"))
                                    .help(L("Panel kapalıyken şarkıyı çentiğin yanında göster", "Show the current song next to the notch when the panel is closed"))
                            }
                            Text(t.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                                .id(t.name)
                                .glyphWaveTransition(fallback: .blurSlide(edge: .bottom))
                            Text(t.artist).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                                .id(t.artist)
                                .transition(.opacity)
                        }
                    }

                    let fraction = spotify.scrubFraction ?? (t.duration > 0 ? t.position / t.duration : 0)
                    VStack(spacing: 1) {
                        ProgressBar(fraction: fraction, tint: green,
                                    onScrub: { spotify.scrubFraction = $0 },
                                    onSeek: { spotify.seek(toFraction: $0); spotify.scrubFraction = nil })
                        HStack {
                            Text(formatTime(fraction * t.duration))
                            Spacer()
                            Text(formatTime(t.duration))
                        }
                        .font(.system(size: 9)).monospacedDigit().foregroundStyle(.secondary)
                    }

                    HStack(spacing: 2) {
                        IconButton(symbol: "backward.fill", label: L("Önceki şarkı", "Previous track"), size: 13) { spotify.previous() }
                        IconButton(symbol: t.isPlaying ? "pause.fill" : "play.fill", label: t.isPlaying ? L("Duraklat", "Pause") : L("Oynat", "Play"), size: 18) { spotify.playPause() }
                        IconButton(symbol: "forward.fill", label: L("Sonraki şarkı", "Next track"), size: 13) { spotify.next() }

                        Image(systemName: t.volume == 0 ? "speaker.slash.fill" : "speaker.wave.1.fill")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                            .padding(.leading, 6)
                        FlatSlider(value: Binding(get: { Double(t.volume) }, set: { spotify.setVolume(Int($0)) }),
                                   range: 0...100, step: 1, tint: green, label: L("Spotify ses seviyesi", "Spotify volume"))
                            .help(L("Spotify ses seviyesi: ", "Spotify volume: ") + percentText(t.volume))
                    }
                }
                .animation(.liquid, value: t.name)
                .animation(.easeInOut(duration: 0.6), value: palette)
            } else if spotify.permissionDenied {
                EmptyState(symbol: "lock.fill", title: L("Spotify izni gerekli", "Spotify permission required"),
                           detail: L("Sistem Ayarları › Gizlilik › Otomasyon'dan BarTouch'a Spotify izni verin.", "Allow BarTouch to control Spotify in System Settings › Privacy & Security › Automation."))
            } else {
                VStack {
                    EmptyState(symbol: "music.note", title: "Spotify",
                               detail: spotify.isRunning ? L("Şu an bir şey çalmıyor.", "Nothing is playing right now.") : L("Spotify açık değil.", "Spotify isn't open."))
                    if !spotify.isRunning {
                        Button(L("Spotify'ı aç", "Open Spotify")) { spotify.launch() }
                            .buttonStyle(.borderedProminent).tint(green).controlSize(.small)
                    }
                }
            }
        }
    }
}
