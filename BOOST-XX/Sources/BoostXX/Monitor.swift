import Foundation
import Combine
import AppKit
import IOKit
import IOKit.ps
import Darwin

struct ProcInfo: Identifiable, Equatable {
    let id: Int32
    let name: String
    let cpu: Double      // % de un núcleo
    let memMB: Double
    let uid: UInt32
    let zombie: Bool
}

struct BatteryInfo {
    var percent: Int
    var charging: Bool
    var onAC: Bool
    var watts: Double?
    var cycles: Int?
    var minutesLeft: Int?
}

final class SystemMonitor: ObservableObject {
    @Published var cpu: Double = 0
    @Published var ramUsedGB: Double = 0
    @Published var ramTotalGB: Double = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
    @Published var ramPressure: String = "Normal"
    @Published var gpu: Double? = nil
    @Published var cpuTemp: Double? = nil
    @Published var gpuTemp: Double? = nil
    @Published var fans: [FanInfo] = []
    @Published var diskReadMBs: Double = 0
    @Published var diskWriteMBs: Double = 0
    @Published var storageTotalGB: Double = 0
    @Published var storageFreeGB: Double = 0
    @Published var battery: BatteryInfo? = nil
    @Published var smcAvailable = false
    @Published var alert: String? = nil
    @Published var cpuHist: [Double] = []
    @Published var ramHist: [Double] = []
    @Published var gpuHist: [Double] = []
    @Published var tempHist: [Double] = []
    @Published var fanHist: [Double] = []
    @Published var diskHist: [Double] = []
    @Published var battHist: [Double] = []
    @Published var procs: [ProcInfo] = []

    var ramFrac: Double { ramTotalGB > 0 ? ramUsedGB / ramTotalGB : 0 }
    var storageFrac: Double { storageTotalGB > 0 ? 1 - storageFreeGB / storageTotalGB : 0 }

    private let queue = DispatchQueue(label: "boostxx.sampler", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var smc: SMC?
    private var tb = mach_timebase_info_data_t()
    private var prevTicks: (UInt32, UInt32, UInt32, UInt32)?
    private var prevDisk: (UInt64, UInt64)?
    private var prevProc: [Int32: UInt64] = [:]
    private var prevTime: UInt64 = 0
    private var tickCount = 0
    private var appActive = true
    private var lastBeep = Date.distantPast

    var interval: Double {
        get { let v = UserDefaults.standard.double(forKey: "interval"); return v > 0 ? v : 2 }
        set { UserDefaults.standard.set(newValue, forKey: "interval"); restart() }
    }
    var alertTemp: Double {
        get { let v = UserDefaults.standard.double(forKey: "alertTemp"); return v > 0 ? v : 90 }
        set { UserDefaults.standard.set(newValue, forKey: "alertTemp") }
    }

    init() {
        mach_timebase_info(&tb)
        smc = SMC()
        smcAvailable = smc != nil
        let nc = NotificationCenter.default
        nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: nil) { [weak self] _ in self?.appActive = true }
        nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: nil) { [weak self] _ in self?.appActive = false }
    }

    func start() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(200))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }
    func restart() { timer?.cancel(); timer = nil; start() }

    private func append(_ a: inout [Double], _ v: Double) { a.append(v); if a.count > 90 { a.removeFirst(a.count - 90) } }

    // MARK: Muestreo
    private func tick() {
        tickCount += 1
        if !appActive && tickCount % 3 != 0 { return }   // en segundo plano, la app consume menos
        let now = DispatchTime.now().uptimeNanoseconds
        let dt = prevTime > 0 ? Double(now - prevTime) / 1e9 : 0
        let cpuV = readCPU()
        let (used, pressure) = readRAM()
        let gpuV = readGPU()
        let disk = readDisk()
        var rMB = 0.0, wMB = 0.0
        if let p = prevDisk, dt > 0 {
            rMB = Double(disk.0 &- p.0) / 1e6 / dt; wMB = Double(disk.1 &- p.1) / 1e6 / dt
            if rMB < 0 { rMB = 0 }; if wMB < 0 { wMB = 0 }
        }
        prevDisk = disk
        let temps = smc?.readTemps() ?? (cpu: nil, gpu: nil, battery: nil)
        let fans = smc?.readFans() ?? []
        let bat = readBattery()
        var total: Double = 0, free: Double = 0
        if tickCount % 5 == 1 { (total, free) = readStorage() }
        let plist = readProcs(wall: dt)
        prevTime = now

        DispatchQueue.main.async { [weak self] in
            guard let s = self else { return }
            s.cpu = cpuV; s.ramUsedGB = used; s.ramPressure = pressure; s.gpu = gpuV
            s.cpuTemp = temps.cpu; s.gpuTemp = temps.gpu; s.fans = fans
            s.diskReadMBs = rMB; s.diskWriteMBs = wMB; s.battery = bat
            if total > 0 { s.storageTotalGB = total; s.storageFreeGB = free }
            s.append(&s.cpuHist, cpuV); s.append(&s.ramHist, s.ramFrac * 100)
            s.append(&s.gpuHist, gpuV ?? 0); s.append(&s.tempHist, temps.cpu ?? 0)
            s.append(&s.fanHist, fans.map { $0.actual }.max() ?? 0); s.append(&s.diskHist, rMB + wMB)
            s.append(&s.battHist, bat?.watts ?? 0)
            if let t = temps.cpu, t >= s.alertTemp {
                s.alert = String(format: "Temperatura elevada: %.0f °C", t)
                if Date().timeIntervalSince(s.lastBeep) > 60 { NSSound.beep(); s.lastBeep = Date() }
            } else { s.alert = nil }
            s.procs = plist
        }
    }

    private func readCPU() -> Double {
        var size = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        var info = host_cpu_load_info_data_t()
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &size) }
        }
        guard r == KERN_SUCCESS else { return 0 }
        let t = (info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3)
        defer { prevTicks = t }
        guard let p = prevTicks else { return 0 }
        let du = Double(t.0 &- p.0), ds = Double(t.1 &- p.1), di = Double(t.2 &- p.2), dn = Double(t.3 &- p.3)
        let tot = du + ds + di + dn
        return tot > 0 ? (du + ds + dn) / tot * 100 : 0
    }

    private func readRAM() -> (Double, String) {
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        var vm = vm_statistics64_data_t()
        let r = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard r == KERN_SUCCESS else { return (0, "—") }
        let page = Double(getpagesize())
        let used = (Double(vm.active_count) + Double(vm.wire_count) + Double(vm.compressor_page_count)) * page / 1_073_741_824
        var lvl: Int32 = 1; var sz = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &lvl, &sz, nil, 0)
        let p = lvl >= 4 ? "Crítica" : (lvl >= 2 ? "Alta" : "Normal")
        return (used, p)
    }

    private func forEachService(_ cls: String, _ body: ([String: Any]) -> Void) {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(0, IOServiceMatching(cls), &it) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(it) }
        var e = IOIteratorNext(it)
        while e != 0 {
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(e, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let d = props?.takeRetainedValue() as? [String: Any] { body(d) }
            IOObjectRelease(e)
            e = IOIteratorNext(it)
        }
    }

    private func readDisk() -> (UInt64, UInt64) {
        var r: UInt64 = 0, w: UInt64 = 0
        forEachService("IOBlockStorageDriver") { d in
            if let s = d["Statistics"] as? [String: Any] {
                r &+= (s["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
                w &+= (s["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            }
        }
        return (r, w)
    }

    private func readGPU() -> Double? {
        var best: Double? = nil
        forEachService("IOAccelerator") { d in
            if let s = d["PerformanceStatistics"] as? [String: Any],
               let v = (s["Device Utilization %"] as? NSNumber) ?? (s["GPU Activity(%)"] as? NSNumber) {
                best = Swift.max(best ?? 0, v.doubleValue)
            }
        }
        return best
    }

    private func readStorage() -> (Double, Double) {
        let u = URL(fileURLWithPath: "/")
        guard let v = try? u.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) else { return (0, 0) }
        let t = Double(v.volumeTotalCapacity ?? 0) / 1e9
        let f = Double(v.volumeAvailableCapacityForImportantUsage ?? 0) / 1e9
        return (t, f)
    }

    private func readBattery() -> BatteryInfo? {
        guard let snapU = IOPSCopyPowerSourcesInfo(), let listU = IOPSCopyPowerSourcesList(snapU.takeUnretainedValue()) else { return nil }
        let snap = snapU.takeRetainedValue()
        let list = listU.takeRetainedValue() as [CFTypeRef]
        for ps in list {
            guard let dU = IOPSGetPowerSourceDescription(snap, ps),
                  let d = dU.takeUnretainedValue() as? [String: Any],
                  (d["Type"] as? String) == "InternalBattery" else { continue }
            var b = BatteryInfo(percent: (d["Current Capacity"] as? Int) ?? 0,
                                charging: (d["Is Charging"] as? Bool) ?? false,
                                onAC: (d["Power Source State"] as? String) == "AC Power",
                                watts: nil, cycles: nil, minutesLeft: nil)
            if let m = d["Time to Empty"] as? Int, m > 0 { b.minutesLeft = m }
            forEachService("AppleSmartBattery") { p in
                if let a = (p["Amperage"] as? NSNumber)?.int64Value, let v = (p["Voltage"] as? NSNumber)?.int64Value {
                    b.watts = abs(Double(a)) * Double(v) / 1_000_000
                }
                if let c = (p["CycleCount"] as? NSNumber)?.intValue { b.cycles = c }
            }
            return b
        }
        return nil
    }

    private func readProcs(wall: Double) -> [ProcInfo] {
        let n = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard n > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(n) / MemoryLayout<pid_t>.size + 32)
        let bytes = proc_listpids(UInt32(PROC_ALL_PIDS), 0, &pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        let count = Int(bytes) / MemoryLayout<pid_t>.size
        var out: [ProcInfo] = []
        var newPrev: [Int32: UInt64] = [:]
        for pid in pids.prefix(count) where pid > 0 {
            var bsd = proc_bsdinfo()
            let rb = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, Int32(MemoryLayout<proc_bsdinfo>.size))
            guard rb == Int32(MemoryLayout<proc_bsdinfo>.size) else { continue }
            var nameBuf = [CChar](repeating: 0, count: 256)
            proc_name(pid, &nameBuf, UInt32(nameBuf.count))
            let name = String(cString: nameBuf)
            if bsd.pbi_status == 5 {
                out.append(ProcInfo(id: pid, name: name.isEmpty ? "(zombie)" : name, cpu: 0, memMB: 0, uid: bsd.pbi_uid, zombie: true)); continue
            }
            var ti = proc_taskinfo()
            let rt = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &ti, Int32(MemoryLayout<proc_taskinfo>.size))
            guard rt == Int32(MemoryLayout<proc_taskinfo>.size) else { continue }
            let cpuTime = ti.pti_total_user &+ ti.pti_total_system
            newPrev[pid] = cpuTime
            var pct = 0.0
            if let p = prevProc[pid], wall > 0, cpuTime >= p {
                let ns = Double(cpuTime - p) * Double(tb.numer) / Double(tb.denom)
                pct = ns / (wall * 1e9) * 100
            }
            out.append(ProcInfo(id: pid, name: name, cpu: pct, memMB: Double(ti.pti_resident_size) / 1_048_576, uid: bsd.pbi_uid, zombie: false))
        }
        prevProc = newPrev
        return out
    }
}
