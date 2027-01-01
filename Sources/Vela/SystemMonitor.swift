import Foundation
import IOKit
import IOKit.ps

struct BatteryInfo: Equatable {
    var hasBattery = false
    var percent = 0
    var isCharging = false
    var isPluggedIn = false
    var isFull = false
    var minutes: Int?        // temps restant (sur batterie) ou avant charge complète
    var health: Int?         // % de la capacité d'origine
    var cycles: Int?
    /// Branché : puissance qui entre dans la batterie (W), puissance du chargeur (W) et vitesse de charge (% par heure).
    var chargeWatts: Int?
    var adapterWatts: Int?
    var chargeRate: Int?
}

/// Batterie, processeur, mémoire et disque. Ne mesure que lorsque la page est affichée.
/// Toutes les valeurs sont regroupées et arrondies : la vue n'est mise à jour que si quelque chose change.
@MainActor
final class SystemMonitor: ObservableObject {
    struct Stats: Equatable {
        var battery = BatteryInfo()
        var cpu: Double = 0
        var memoryUsed: Double = 0
        /// Pression mémoire comme dans le Moniteur d'activité : 0...1 (part de mémoire non disponible) et niveau 1/2/4.
        var pressure: Double = 0
        var pressureLevel = 1
        var memoryTotalGB: Double = 0
        var memoryUsedGB: Double = 0
        var diskUsed: Double = 0
        var diskFreeGB: Double = 0
        var diskTotalGB: Double = 0
        var cpuHistory: [Double] = []
        var memoryHistory: [Double] = []
        var pressureHistory: [Double] = []
        var thermal = tr("Normal")
    }

    @Published private(set) var stats = Stats()

    var battery: BatteryInfo { stats.battery }
    var cpu: Double { stats.cpu }
    var memoryUsed: Double { stats.memoryUsed }
    var pressure: Double { stats.pressure }
    var pressureLevel: Int { stats.pressureLevel }
    var memoryTotalGB: Double { stats.memoryTotalGB }
    var memoryUsedGB: Double { stats.memoryUsedGB }
    var diskUsed: Double { stats.diskUsed }
    var diskFreeGB: Double { stats.diskFreeGB }
    var diskTotalGB: Double { stats.diskTotalGB }
    var cpuHistory: [Double] { stats.cpuHistory }
    var memoryHistory: [Double] { stats.memoryHistory }
    var pressureHistory: [Double] { stats.pressureHistory }
    var thermal: String { stats.thermal }

    /// Conservé pour compatibilité : l'historique est maintenant toujours tenu pendant que la page est ouverte.
    var trackHistory = false

    private var timer: Timer?
    private var lastTicks: (user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)?
    private var smart: (cycles: Int?, health: Int?)?
    private var smartDate = Date.distantPast

    func start() {
        refresh()
        timer?.invalidate()
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        t.tolerance = 0.4
        RunLoop.main.add(t, forMode: .common)
        timer = t
        // La charge du processeur se mesure entre deux lectures : la deuxième vient vite, pour ne pas laisser un tiret.
        let mine = ObjectIdentifier(t)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            MainActor.assumeIsolated { if let self, self.timer.map(ObjectIdentifier.init) == mine { self.refresh() } }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        lastTicks = nil
    }

    private func refresh() {
        var n = stats
        n.battery = Self.readBattery()
        // Cycles et santé changent très lentement : on ne les relit qu'une fois par minute.
        if n.battery.hasBattery {
            if smart == nil || Date().timeIntervalSince(smartDate) > 60 {
                smart = Self.readSmartBattery()
                smartDate = Date()
            }
            n.battery.cycles = smart?.cycles
            n.battery.health = smart?.health
            if n.battery.isPluggedIn { Self.readPower(into: &n.battery) }
        }
        if let c = readCPU() {
            n.cpu = (c * 100).rounded() / 100
            n.cpuHistory = Array((n.cpuHistory + [c]).suffix(40))
        }
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: n.thermal = tr("Normal")
        case .fair: n.thermal = tr("Fair")
        case .serious: n.thermal = tr("Serious")
        case .critical: n.thermal = tr("Critical")
        @unknown default: n.thermal = "—"
        }
        readMemory(into: &n)
        readDisk(into: &n)
        // Historique (40 mesures, soit environ 80 s) pour les courbes ; mesuré seulement page ouverte.
        n.memoryHistory = Array((n.memoryHistory + [n.memoryUsed]).suffix(40))
        n.pressureHistory = Array((n.pressureHistory + [n.pressure]).suffix(40))
        if n != stats { stats = n }
    }

    // MARK: Batterie

    static func readBattery() -> BatteryInfo {
        var info = BatteryInfo()
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return info }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            info.hasBattery = true
            let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = d[kIOPSMaxCapacityKey] as? Int ?? 100
            info.percent = max > 0 ? Int((Double(cur) / Double(max) * 100).rounded()) : cur
            info.isCharging = d[kIOPSIsChargingKey] as? Bool ?? false
            info.isPluggedIn = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            info.isFull = d[kIOPSIsChargedKey] as? Bool ?? false
            let key = info.isPluggedIn ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
            if let m = d[key] as? Int, m > 0 { info.minutes = m }
        }
        return info
    }

    /// Puissance de charge, lue dans le registre de la batterie (tension × courant), et puissance du chargeur.
    private static func readPower(into info: inout BatteryInfo) {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard svc != 0 else { return }
        defer { IOObjectRelease(svc) }
        func value(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(svc, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        if let adapter = value("AdapterDetails") as? [String: Any], let w = adapter["Watts"] as? Int, w > 0 {
            info.adapterWatts = w
        }
        // Le courant est négatif sur batterie ; il ne compte qu'en charge.
        guard info.isCharging, let mA = value("InstantAmperage") as? Int ?? value("Amperage") as? Int, mA > 0,
              let mV = value("Voltage") as? Int, mV > 0 else { return }
        info.chargeWatts = Int((Double(mA) * Double(mV) / 1_000_000).rounded())
        let full = (value("BatteryData") as? [String: Any])?["FullChargeCapacity"] as? Int
            ?? value("AppleRawMaxCapacity") as? Int
        if let full, full > 0 { info.chargeRate = Int((Double(mA) / Double(full) * 100).rounded()) }
    }

    private static func readSmartBattery() -> (cycles: Int?, health: Int?) {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard svc != 0 else { return (nil, nil) }
        defer { IOObjectRelease(svc) }
        func int(_ key: String) -> Int? {
            IORegistryEntryCreateCFProperty(svc, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int
        }
        var health: Int?
        if let design = int("DesignCapacity"), design > 0, let raw = int("AppleRawMaxCapacity") ?? int("MaxCapacity"), raw > 100 {
            health = Swift.min(100, Int((Double(raw) / Double(design) * 100).rounded()))
        } else if let m = int("MaxCapacity"), (1...100).contains(m) {
            health = m   // certains Mac donnent directement un pourcentage
        }
        return (int("CycleCount"), health)
    }

    // MARK: Processeur, mémoire, disque

    /// Chaque appel à `mach_host_self` prend une référence de plus : une seule suffit.
    private static let host = mach_host_self()

    private func readCPU() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(Self.host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard r == KERN_SUCCESS else { return nil }
        let t = (user: info.cpu_ticks.0, system: info.cpu_ticks.1, idle: info.cpu_ticks.2, nice: info.cpu_ticks.3)
        defer { lastTicks = t }
        guard let p = lastTicks else { return nil }
        let du = Double(t.user &- p.user), ds = Double(t.system &- p.system)
        let di = Double(t.idle &- p.idle), dn = Double(t.nice &- p.nice)
        let total = du + ds + di + dn
        return total > 0 ? (du + ds + dn) / total : nil
    }

    private func readMemory(into n: inout Stats) {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(Self.host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard r == KERN_SUCCESS else { return }
        var size = vm_size_t()
        guard host_page_size(Self.host, &size) == KERN_SUCCESS else { return }
        let page = Double(size)
        let used = (Double(stats.active_count) + Double(stats.wire_count) + Double(stats.compressor_page_count)) * page
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        n.memoryTotalGB = total / 1_073_741_824
        n.memoryUsedGB = ((used / 1_073_741_824) * 10).rounded() / 10
        n.memoryUsed = (Swift.min(1, used / total) * 100).rounded() / 100
        // Mêmes sources que `memory_pressure` : pourcentage de mémoire disponible et niveau d'alerte du noyau.
        if let level = Self.sysctlInt("kern.memorystatus_level") {
            n.pressure = Double(Swift.max(0, Swift.min(100, 100 - level))) / 100
        }
        n.pressureLevel = Self.sysctlInt("kern.memorystatus_vm_pressure_level") ?? 1
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var v: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname(name, &v, &size, nil, 0) == 0 ? Int(v) : nil
    }

    private func readDisk(into n: inout Stats) {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let total = v.volumeTotalCapacity, let free = v.volumeAvailableCapacityForImportantUsage, total > 0 else { return }
        n.diskFreeGB = (Double(free) / 1_000_000_000).rounded()
        n.diskTotalGB = (Double(total) / 1_000_000_000).rounded()
        n.diskUsed = ((1 - Double(free) / Double(total)) * 100).rounded() / 100
    }
}
