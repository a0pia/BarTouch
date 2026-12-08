import Darwin
import Foundation
import IOKit

/// CPU, GPU, bellek ve ağ hızı. İzin gerektirmez.
/// Yalnızca kullanıcı "Göster"e bastığında ölçülür; sekmeden çıkınca ya da panel kapanınca durur
/// ve geçmiş verisi bırakılır.
@MainActor
final class SystemStats: ObservableObject {
    static let shared = SystemStats()

    /// Ölçüm açık mı (kullanıcı istedi mi).
    @Published private(set) var isMonitoring = false
    /// 0…1
    @Published private(set) var cpu: Double = 0
    /// 0…1 (GPU kullanımı; okunamazsa nil)
    @Published private(set) var gpu: Double?
    /// 0…1
    @Published private(set) var memory: Double = 0
    @Published private(set) var memoryUsed: Double = 0
    let memoryTotal = Double(ProcessInfo.processInfo.physicalMemory)
    /// Bayt/sn
    @Published private(set) var download: Double = 0
    @Published private(set) var upload: Double = 0
    /// Son 40 örnek (grafikler için).
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var gpuHistory: [Double] = []
    @Published private(set) var netHistory: [Double] = []
    private let historyLength = 40

    private var lastTicks: (used: UInt64, total: UInt64)?
    private var lastNet: (rx: UInt64, tx: UInt64, date: Date)?
    private var lastSample = Date.distantPast

    func start() {
        guard !isMonitoring else { return }
        cpuHistory = Array(repeating: 0, count: historyLength)
        gpuHistory = Array(repeating: 0, count: historyLength)
        netHistory = Array(repeating: 0, count: historyLength)
        lastSample = .distantPast
        isMonitoring = true
        sample()
    }

    /// Ölçümü durdurur ve biriken verileri bırakır.
    func stop() {
        guard isMonitoring else { return }
        isMonitoring = false
        cpuHistory = []
        gpuHistory = []
        netHistory = []
        lastTicks = nil
        lastNet = nil
        cpu = 0
        gpu = nil
        download = 0
        upload = 0
    }

    func sample() {
        guard isMonitoring else { return }
        let now = Date()
        // Sekme değişiminde art arda çağrılabilir; çok sık örneklemek ölçümü bozar.
        guard now.timeIntervalSince(lastSample) > 0.5 else { return }
        lastSample = now
        sampleCPU()
        sampleGPU()
        sampleMemory()
        sampleNetwork(now)
    }

    private func sampleCPU() {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let user = UInt64(info.cpu_ticks.0), system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2), nice = UInt64(info.cpu_ticks.3)
        let used = user + system + nice, total = used + idle
        if let last = lastTicks, total > last.total {
            cpu = Double(used - last.used) / Double(total - last.total)
            push(&cpuHistory, cpu)
        }
        lastTicks = (used, total)
    }

    /// Apple Silicon ve çoğu GPU'da IOAccelerator'ın "Device Utilization %" değeri.
    private func sampleGPU() {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        var utilization: Double?
        var service = IOIteratorNext(iterator)
        while service != 0 {
            if let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any],
               let value = stats["Device Utilization %"] as? NSNumber {
                utilization = max(utilization ?? 0, value.doubleValue / 100)
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        gpu = utilization
        if let utilization { push(&gpuHistory, utilization) }
    }

    private func sampleMemory() {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let page = Double(vm_kernel_page_size)
        // Etkinlik Monitörü'ndeki "Kullanılan bellek": uygulama + kalıcı + sıkıştırılmış.
        let app = Double(stats.internal_page_count) - Double(stats.purgeable_count)
        let used = (app + Double(stats.wire_count) + Double(stats.compressor_page_count)) * page
        memoryUsed = used
        memory = min(1, used / memoryTotal)
    }

    private func sampleNetwork(_ now: Date) {
        var rx: UInt64 = 0, tx: UInt64 = 0
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return }
        defer { freeifaddrs(list) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let ifa = cursor {
            defer { cursor = ifa.pointee.ifa_next }
            guard let addr = ifa.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
                  let data = ifa.pointee.ifa_data else { continue }
            let name = String(cString: ifa.pointee.ifa_name)
            guard !name.hasPrefix("lo") else { continue }
            let stats = data.assumingMemoryBound(to: if_data.self).pointee
            rx += UInt64(stats.ifi_ibytes)
            tx += UInt64(stats.ifi_obytes)
        }
        if let last = lastNet, rx >= last.rx, tx >= last.tx {
            let dt = max(0.1, now.timeIntervalSince(last.date))
            download = Double(rx - last.rx) / dt
            upload = Double(tx - last.tx) / dt
            push(&netHistory, download + upload)
        }
        lastNet = (rx, tx, now)
    }

    private func push(_ history: inout [Double], _ value: Double) {
        history.append(value)
        if history.count > historyLength { history.removeFirst(history.count - historyLength) }
    }

    static func formatRate(_ bytesPerSecond: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .binary) + L("/sn", "/s")
    }

    static func formatBytes(_ bytes: Double) -> String {
        String(format: "%.1f GB", bytes / 1_073_741_824)
    }
}
