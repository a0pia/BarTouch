import SwiftUI

struct LauncherTab: View {
    @ObservedObject private var launcher = AppLauncher.shared
    let onLaunch: () -> Void

    private let columns = [GridItem(.adaptive(minimum: 64), spacing: 6)]

    var body: some View {
        WidgetCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(launcher.isAdding ? L("Kısayol ekle", "Add shortcut") : L("Hızlı aç", "Quick launch"),
                          systemImage: launcher.isAdding ? "plus.app" : "square.grid.3x3")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    Spacer()
                    if launcher.isAdding {
                        Button(L("Diğer…", "Other…")) { launcher.chooseOther() }
                            .help(L("Açık olmayan bir uygulamayı seç", "Choose an app that isn’t running"))
                        Button(L("Bitti", "Done")) { launcher.isAdding = false }
                    } else if !launcher.pinned.isEmpty {
                        Button(launcher.isEditing ? L("Bitti", "Done") : L("Düzenle", "Edit")) { launcher.isEditing.toggle() }
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))

                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: columns, spacing: 8) {
                        if launcher.isAdding {
                            if launcher.running.isEmpty {
                                Text(L("Eklenecek açık uygulama yok. “Diğer…” ile seçebilirsiniz.", "No running apps to add. Use “Other…” to choose one."))
                                    .font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                            ForEach(Array(launcher.running.enumerated()), id: \.element.id) { index, app in
                                AppTile(app: app, badge: "plus.circle.fill", badgeColor: .green) {
                                    launcher.add(app.url)
                                }
                                .staggeredAppear(index, step: 0.03)
                            }
                        } else {
                            ForEach(Array(launcher.pinned.enumerated()), id: \.element.id) { index, app in
                                pinnedTile(app)
                                    .staggeredAppear(index, step: 0.03, base: 0.1)
                                    .transition(.scale.combined(with: .opacity))
                            }
                            AddTile { launcher.isEditing = false; launcher.isAdding = true; launcher.refreshRunning() }
                                .staggeredAppear(launcher.pinned.count, step: 0.03, base: 0.1)
                        }
                    }
                    .padding(.top, 4)
                    .animation(.liquid, value: launcher.pinned.map(\.id))
                    .animation(.liquid, value: launcher.isAdding)
                    .animation(.liquid, value: launcher.isEditing)
                }
            }
        }
    }

    @ViewBuilder private func pinnedTile(_ app: AppEntry) -> some View {
        if launcher.isEditing {
            VStack(spacing: 2) {
                AppTile(app: app, badge: "minus.circle.fill", badgeColor: .red) { launcher.remove(app) }
                    // Düzenleme modunda iOS'taki gibi titreşir.
                    .phaseAnimator([-2.5, 2.5]) { view, angle in
                        view.rotationEffect(.degrees(angle))
                    } animation: { _ in .easeInOut(duration: 0.13) }
                HStack(spacing: 10) {
                    Button { launcher.move(app, by: -1) } label: { Image(systemName: "chevron.left") }
                    Button { launcher.move(app, by: 1) } label: { Image(systemName: "chevron.right") }
                }
                .buttonStyle(.plain)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
            }
        } else {
            AppTile(app: app, isRunning: launcher.runningPaths.contains(app.id)) {
                launcher.launch(app)
                onLaunch()
            }
        }
    }
}

private struct AppTile: View {
    let app: AppEntry
    var isRunning = false
    var badge: String?
    var badgeColor: Color = .white
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(nsImage: app.icon)
                    .resizable()
                    .frame(width: 40, height: 40)
                    .overlay(alignment: .topTrailing) {
                        if let badge {
                            Image(systemName: badge)
                                .font(.system(size: 13))
                                .foregroundStyle(.white, badgeColor)
                                .offset(x: 4, y: -4)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                Text(app.name)
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Circle()
                    .fill(.white.opacity(isRunning ? 0.7 : 0))
                    .frame(width: 3, height: 3)
                    .shadow(color: .white, radius: isRunning ? 2 : 0)
            }
            .frame(width: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.bouncy)
        .hoverLift(1.12)
        .help(app.name)
    }
}

private struct AddTile: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(L("Ekle", "Add")).font(.system(size: 10)).foregroundStyle(.secondary)
                Spacer().frame(height: 3)
            }
            .frame(width: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.bouncy)
        .hoverLift(1.1)
        .help(L("Kısayol ekle", "Add shortcut"))
    }
}
