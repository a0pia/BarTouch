import ApplicationServices
import SwiftUI

/// Arama kutusunun metni (`@State` bu araç zincirinde derlenmediği için).
final class ClipSearch: ObservableObject {
    @Published var query = ""
}

struct ClipboardTab: View {
    /// Öğeye tıklanınca (yapıştırma açıksa) panelin kapanması için.
    var onPaste: () -> Void = {}
    @ObservedObject private var history = ClipboardHistory.shared
    @StateObject private var search = ClipSearch()

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        WidgetCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(L("Pano geçmişi", "Clipboard history"), systemImage: "doc.on.clipboard")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    Text("\(history.items.count)").font(.system(size: 11)).foregroundStyle(.tertiary)
                    TextField(L("Ara", "Search"), text: $search.query)
                        .textFieldStyle(.plain).font(.system(size: 11))
                        .padding(.horizontal, 8).frame(width: 130, height: 20)
                        .background(.white.opacity(0.08), in: Capsule())
                        .accessibilityLabel(L("Panoda ara", "Search clipboard"))
                    Spacer()
                    if history.items.contains(where: { !$0.isPinned }) {
                        Button(L("Temizle", "Clear")) { history.clear() }
                            .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary)
                            .help(L("Sabitlenmemiş öğeleri sil", "Delete unpinned items"))
                    }
                }

                if history.items.isEmpty {
                    EmptyState(symbol: "doc.on.clipboard", title: L("Henüz bir şey kopyalanmadı", "Nothing copied yet"),
                               detail: L("⌘C ile kopyaladığınız metin, görsel ve dosyalar burada görünür.", "Text, images and files you copy with ⌘C appear here."))
                } else {
                    let items = ClipboardHistory.filter(history.sortedItems, query: search.query)
                    ScrollView(showsIndicators: false) {
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                ClipRow(item: item, justCopied: history.justCopiedID == item.id, onPaste: onPaste)
                                    .staggeredAppear(min(index, 8), step: 0.03, base: 0.08)
                                    .transition(.blurPop)
                            }
                        }
                        .animation(.liquid, value: items.map(\.id))
                        .animation(.liquidSnappy, value: history.justCopiedID)
                    }
                }
            }
        }
    }
}

private struct ClipRow: View {
    let item: ClipItem
    let justCopied: Bool
    let onPaste: () -> Void
    @StateObject private var hovering = ViewFlag()
    /// Gizle'ye basıldığında fare zaten satırın üzerindedir; içerik o an açık kalırsa gizleme çalışmıyor
    /// gibi görünür. Fare satırdan çıkıp yeniden gelene kadar içerik kapalı tutulur.
    @StateObject private var revealArmed = ViewFlag()
    private var history: ClipboardHistory { .shared }

    /// Gizli öğenin içeriği yalnızca (gizledikten sonra) yeniden üzerine gelince netleşir.
    private var hidesContent: Bool { item.isSecret && !(hovering.on && revealArmed.on) }

    var body: some View {
        HStack(spacing: 8) {
            // Yalnızca içerik kısmı tıklanınca kopyalar; sağdaki düğmeler kendi işini yapar.
            HStack(spacing: 8) {
                thumbnail
                    .frame(width: 34, height: 34)
                    .blur(radius: hidesContent && item.kind != .file ? 5 : 0)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.preview)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .blur(radius: hidesContent ? 4.5 : 0)
                    Text(justCopied ? L("Kopyalandı ✓", "Copied ✓") : item.date.formatted(.relative(presentation: .named).locale(appLocale)))
                        .contentTransition(.interpolate)
                        .font(.system(size: 9))
                        .foregroundStyle(justCopied ? .green : .secondary)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                history.copy(item)
                if AppSettings.shared.clipboardPastes, AXIsProcessTrusted() {
                    onPaste()
                    ClipboardHistory.pasteIntoFrontApp()
                }
            }
            .help(L("Tekrar kopyalamak için tıklayın", "Click to copy again"))

            VStack(spacing: 0) {
                Button { history.togglePin(item) } label: {
                    Image(systemName: item.isPinned ? "pin.fill" : "pin")
                        .foregroundStyle(item.isPinned ? .yellow : .secondary)
                        .contentTransition(.symbolEffect(.replace))
                        .rotationEffect(.degrees(item.isPinned ? 0 : 35))
                        .frame(width: 18, height: 15)
                        .contentShape(Rectangle())
                }
                .help(item.isPinned ? L("Sabitlemeyi kaldır", "Unpin") : L("Sabitle", "Pin"))
                .accessibilityLabel(item.isPinned ? L("Sabitlemeyi kaldır", "Unpin") : L("Sabitle", "Pin"))
                Button {
                    // Gizlerken içerik hemen kapansın; görmek için fare çıkıp tekrar gelmeli.
                    if !item.isSecret { revealArmed.on = false }
                    history.toggleSecret(item)
                } label: {
                    Image(systemName: item.isSecret ? "eye.slash.fill" : "eye")
                        .foregroundStyle(item.isSecret ? Theme.glow : .secondary)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 18, height: 15)
                        .contentShape(Rectangle())
                }
                .help(item.isSecret ? L("Gizlemeyi kaldır", "Unhide") : L("Gizle (görmek için üzerine gelin; yeniden başlatınca silinir)", "Hide (hover to reveal; removed on restart)"))
                .accessibilityLabel(item.isSecret ? L("Gizlemeyi kaldır", "Unhide") : L("Gizle", "Hide"))
                Button { history.remove(item) } label: {
                    Image(systemName: "xmark").foregroundStyle(.secondary)
                        .frame(width: 18, height: 15)
                        .contentShape(Rectangle())
                }
                .help(L("Sil", "Delete"))
                .accessibilityLabel(L("Sil", "Delete"))
            }
            .buttonStyle(.plain)
            .font(.system(size: 10, weight: .semibold))
        }
        .padding(7)
        .background(justCopied ? Color.green.opacity(0.18) : .white.opacity(item.isPinned ? 0.09 : 0.06),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            if item.isPinned {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(.yellow.opacity(0.35), lineWidth: 0.8)
            }
        }
        // Üzerine gelme tek yerden izlenir (iki ayrı onHover'dan biri yok sayılabiliyordu).
        .scaleEffect(justCopied ? 1.03 : hovering.on ? 1.02 : 1)
        .animation(.liquidSnappy, value: hidesContent)
        .animation(.liquidSnappy, value: item.isPinned)
        .animation(.liquidSnappy, value: hovering.on)
        .onHover { inside in
            hovering.on = inside
            if !inside { revealArmed.on = true }
        }
        .onAppear { revealArmed.on = true }
        .contextMenu {
            Button(item.isPinned ? L("Sabitlemeyi kaldır", "Unpin") : L("Sabitle", "Pin")) { history.togglePin(item) }
            Button(item.isSecret ? L("Gizlemeyi kaldır", "Unhide") : L("Gizle", "Hide")) {
                if !item.isSecret { revealArmed.on = false }
                history.toggleSecret(item)
            }
            Divider()
            Button(L("Sil", "Delete")) { history.remove(item) }
        }
    }

    @ViewBuilder private var thumbnail: some View {
        if item.kind == .image, let data = item.imageData,
           let image = ImageCache.thumbnail(key: item.id.uuidString, data: data, maxPixel: 72) {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else if item.kind == .file, let path = item.filePaths?.first {
            Image(nsImage: ImageCache.icon(forPath: path)).resizable()
        } else {
            Image(systemName: item.symbol)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white.opacity(0.08))
        }
    }
}

/// Kopyalama anında kapalı çentiğin altında beliren kısa önizleme.
struct ClipboardPeek: View {
    let item: ClipItem

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "doc.on.clipboard.fill").foregroundStyle(.green)
                .keyframeAnimator(initialValue: 1.0, repeating: true) { view, s in
                    view.scaleEffect(s).offset(y: (1 - s) * 6)
                } keyframes: { _ in
                    SpringKeyframe(1.35, duration: 0.18)
                    SpringKeyframe(1.0, duration: 0.4, spring: .bouncy)
                    LinearKeyframe(1.0, duration: 2)
                }
            // Gizli işaretli içerik (şifre vb.) yeniden kopyalanınca çentikte okunmasın.
            Text(item.preview).lineLimit(1).truncationMode(.tail)
                .blur(radius: item.isSecret ? 4 : 0)
                .shimmer(period: 1.6)
        }
        .font(.system(size: 11, weight: .medium))
        .padding(.horizontal, 18)
        .padding(.bottom, 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}
