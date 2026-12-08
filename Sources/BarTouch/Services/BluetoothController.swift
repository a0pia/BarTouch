import IOBluetooth

struct BluetoothDeviceInfo: Identifiable, Equatable {
    let id: String
    let name: String
    let isConnected: Bool
    let symbol: String
}

/// Eşleştirilmiş Bluetooth aygıtlarını listeler, bağlar ve bağlantılarını keser.
@MainActor
final class BluetoothController: NSObject, ObservableObject {
    static let shared = BluetoothController()

    @Published private(set) var devices: [BluetoothDeviceInfo] = []
    @Published private(set) var busy: Set<String> = []
    @Published private(set) var isPoweredOn = true

    func refresh() {
        isPoweredOn = IOBluetoothHostController.default()?.powerState == kBluetoothHCIPowerStateON
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        devices = paired
            .compactMap { d -> BluetoothDeviceInfo? in
                guard let address = d.addressString else { return nil }
                return BluetoothDeviceInfo(id: address, name: d.name ?? address,
                                           isConnected: d.isConnected(), symbol: Self.symbol(for: d))
            }
            .sorted { ($0.isConnected ? 0 : 1, $0.name) < ($1.isConnected ? 0 : 1, $1.name) }
    }

    func toggle(_ info: BluetoothDeviceInfo) {
        guard let device = IOBluetoothDevice(addressString: info.id), !busy.contains(info.id) else { return }
        if device.isConnected() {
            device.closeConnection()
            refresh()
        } else {
            busy.insert(info.id)
            // Asenkron: sonuç connectionComplete(_:status:) ile gelir.
            if device.openConnection(self) != kIOReturnSuccess {
                busy.remove(info.id)
            }
        }
    }

    @objc func connectionComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        if let address = device?.addressString { busy.remove(address) }
        refresh()
    }

    private static func symbol(for d: IOBluetoothDevice) -> String {
        let name = (d.name ?? "").lowercased()
        if name.contains("airpods max") { return "airpodsmax" }
        if name.contains("airpods pro") { return "airpodspro" }
        if name.contains("airpods") { return "airpods" }
        switch Int(d.deviceClassMajor) {
        case kBluetoothDeviceClassMajorAudio: return "headphones"
        case kBluetoothDeviceClassMajorPhone: return "iphone"
        case kBluetoothDeviceClassMajorComputer: return "laptopcomputer"
        case kBluetoothDeviceClassMajorPeripheral:
            let minor = Int(d.deviceClassMinor)
            if minor & 0x10 != 0 { return "keyboard" }
            if minor & 0x20 != 0 { return "computermouse" }
            return "gamecontroller"
        default: return "dot.radiowaves.left.and.right"
        }
    }
}
