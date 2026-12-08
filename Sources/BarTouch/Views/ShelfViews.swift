import SwiftUI

struct ShelfTab: View {
    /// Panelin üzerine şu an dosya sürükleniyor.
    let isTargeted: Bool
    @ObservedObject private var shelf = ShelfStore.shared

    var body: some View {
        WidgetCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Label(L("Dosya rafı", "File shelf"), systemImage: "tray.full")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    Text("\(shelf.items.count)").font(.system(size: 11)).foregroundStyle(.tertiary)
                        .contentTransition(.numericText(value: Double(shelf.items.count)))
                    Spacer()
                    if !shelf.items.isEmpty {
                        headerButton("square.and.arrow.up", L("Hepsini AirDrop ile gönder", "AirDrop all")) { shelf.airDrop(shelf.items) }
                        headerButton("folder", L("Finder'da göster", "Show in Finder")) { shelf.reveal(shelf.items) }
                        Button(L("Temizle", "Clear")) { withAnimation(.liquid) { shelf.clear() } }
                            .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary)
                            .help(L("Raftaki dosyaları listeden kaldır (dosyalar silinmez)",
                                    "Remove files from the shelf (files aren't deleted)"))
                    }
                }

                if shelf.items.isEmpty {
                    dropZone
                } else {
                    // Sığıyorsa düz satır, sığmıyorsa yatay kaydırma.
                    ViewThatFits(in: .horizontal) {
                        tiles
                        ScrollView(.horizontal, showsIndicators: false) { tiles }
                    }
                }
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.glow.opacity(isTargeted ? 0.9 : 0),
                              style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                .animation(.liquidSnappy, value: isTargeted)
                .allowsHitTesting(false)
        }
    }

    private var tiles: some View {
        HStack(spacing: 8) {
            ForEach(Array(shelf.items.enumerated()), id: \.element.id) { index, item in
                ShelfTile(item: item, isNew: shelf.recentlyAdded.contains(item.id))
                    .staggeredAppear(min(index, 8), step: 0.03, base: 0.08)
                    .transition(.blurPop)
            }
            addTile
        }
        .padding(.vertical, 2)
        .animation(.liquid, value: shelf.items.map(\.id))
    }

    private var dropZone: some View {
        VStack(spacing: 6) {
            Image(systemName: isTargeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                .font(.system(size: 26))
                .foregroundStyle(isTargeted ? Theme.glow : .secondary)
                .magicSymbolReplace()
                .symbolEffect(.bounce, value: isTargeted)
            Text(isTargeted ? L("Bırakın", "Drop it") : L("Dosyaları çentiğe sürükleyin", "Drag files onto the notch"))
                .font(.system(size: 12, weight: .semibold))
            Text(L("Raftan başka bir pencereye sürükleyerek alın ya da AirDrop ile gönderin.",
                   "Drag them out into another window later, or send them with AirDrop."))
                .font(.system(size: 10)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.white.opacity(0.15), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
        .animation(.liquidSnappy, value: isTargeted)
    }

    private var addTile: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(.white.opacity(isTargeted ? 0.5 : 0.15), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            .overlay(Image(systemName: "plus").foregroundStyle(.secondary))
            .frame(width: 70, height: 96)
            .scaleEffect(isTargeted ? 1.06 : 1)
            .animation(.liquidSnappy, value: isTargeted)
            .help(L("Eklemek için dosya sürükleyin", "Drag files here to add"))
    }

    private func headerButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11)).frame(width: 20, height: 16)
        }
        .buttonStyle(.bouncy).foregroundStyle(.secondary).help(help)
    }
}

private struct ShelfTile: View {
    let item: ShelfItem
    let isNew: Bool
    @StateObject private var hovering = ViewFlag()
    private var shelf: ShelfStore { .shared }

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: ImageCache.icon(forPath: item.path))
                .resizable().aspectRatio(contentMode: .fit)
                .frame(width: 44, height: 44)
                .opacity(item.exists ? 1 : 0.35)
            Text(item.name)
                .font(.system(size: 10)).lineLimit(2).multilineTextAlignment(.center)
                .truncationMode(.middle)
                .frame(height: 26, alignment: .top)
        }
        .padding(6)
        .frame(width: 70, height: 96)
        .background(.white.opacity(isNew ? 0.16 : hovering.on ? 0.1 : 0.05),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if hovering.on {
                Button { withAnimation(.liquid) { shelf.remove(item) } } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 13))
                        .symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.6))
                }
                .buttonStyle(.plain)
                .offset(x: 4, y: -4)
                .transition(.scale.combined(with: .opacity))
                .help(L("Raftan kaldır", "Remove from shelf"))
            }
        }
        .scaleEffect(isNew ? 1.05 : 1)
        .animation(.liquidSnappy, value: isNew)
        .animation(.liquidSnappy, value: hovering.on)
        .onHover { hovering.on = $0 }
        .onTapGesture(count: 2) { shelf.open(item) }
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .help(L("\(item.name)\nSürükleyerek taşıyın · çift tıklayınca açılır", "\(item.name)\nDrag to move · double-click to open"))
        .contextMenu {
            Button(L("Aç", "Open")) { shelf.open(item) }
            Button(L("Finder'da göster", "Show in Finder")) { shelf.reveal([item]) }
            Button("AirDrop") { shelf.airDrop([item]) }
            Divider()
            Button(L("Raftan kaldır", "Remove from shelf")) { shelf.remove(item) }
        }
    }
}
