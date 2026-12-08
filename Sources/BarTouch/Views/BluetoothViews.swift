import SwiftUI

struct BluetoothTab: View {
    @ObservedObject private var bluetooth = BluetoothController.shared

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        WidgetCard {
            if !bluetooth.isPoweredOn {
                EmptyState(symbol: "antenna.radiowaves.left.and.right.slash", title: L("Bluetooth kapalı", "Bluetooth is off"),
                           detail: L("Denetim Merkezi'nden Bluetooth'u açın.", "Turn on Bluetooth in Control Center."))
            } else if bluetooth.devices.isEmpty {
                EmptyState(symbol: "dot.radiowaves.left.and.right", title: L("Eşleştirilmiş aygıt yok", "No paired devices"),
                           detail: L("Yeni aygıtları Sistem Ayarları › Bluetooth'tan eşleştirin.", "Pair new devices in System Settings › Bluetooth."))
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(Array(bluetooth.devices.enumerated()), id: \.element.id) { index, device in
                            DeviceRow(device: device, isBusy: bluetooth.busy.contains(device.id)) {
                                bluetooth.toggle(device)
                            }
                            .staggeredAppear(index, step: 0.04, base: 0.08)
                        }
                    }
                }
            }
        }
    }
}

private struct DeviceRow: View {
    let device: BluetoothDeviceInfo
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: device.symbol)
                .font(.system(size: 14))
                .frame(width: 28, height: 28)
                .background(device.isConnected ? Theme.deep.opacity(0.7) : .white.opacity(0.08), in: Circle())
                .symbolEffect(.variableColor.iterative, isActive: isBusy)
                .overlay {
                    // Bağlıyken dışa doğru yayılan halka.
                    if device.isConnected {
                        Circle()
                            .stroke(Theme.glow, lineWidth: 1)
                            .keyframeAnimator(initialValue: 0.0, repeating: true) { view, p in
                                view.scaleEffect(1 + 0.5 * p).opacity(1 - p)
                            } keyframes: { _ in
                                CubicKeyframe(1.0, duration: 1.6)
                                LinearKeyframe(1.0, duration: 0.8)
                            }
                    }
                }

            VStack(alignment: .leading, spacing: 1) {
                Text(device.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Text(isBusy ? L("Bağlanıyor…", "Connecting…") : device.isConnected ? L("Bağlı", "Connected") : L("Bağlı değil", "Not connected"))
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }

            Spacer(minLength: 4)

            if isBusy {
                ProgressView().controlSize(.small)
            } else {
                Button(device.isConnected ? L("Kes", "Disconnect") : L("Bağlan", "Connect"), action: action)
                    .buttonStyle(.bordered).controlSize(.small)
            }
        }
        .padding(8)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .animation(.liquidSnappy, value: device.isConnected)
        .animation(.liquidSnappy, value: isBusy)
        .hoverLift(1.02, highlight: false)
    }
}
