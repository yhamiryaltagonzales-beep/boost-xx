import Foundation
import Combine
import AppKit
import IOKit.pwr_mgt

enum Profile: String, CaseIterable, Identifiable {
    case dj = "DJ PERFORMANCE", max = "MAXIMUM PERFORMANCE", balanced = "BALANCED"
    var id: String { rawValue }
    var blurb: String {
        switch self {
        case .dj: return "Prioridad a audio y análisis; evita suspensión; ventilación progresiva."
        case .max: return "Tareas exigentes: reduce más procesos secundarios; ventilación intensiva."
        case .balanced: return "Rendimiento, temperatura y consumo equilibrados; ventilación de macOS."
        }
    }
}

struct LogEntry: Codable, Identifiable { var id = UUID(); var date = Date(); var text: String }
struct Candidate: Identifiable { let id: Int32; let name: String; let cpu: Double; let memMB: Double; let reason: String; var selected: Bool }
struct Bench { var cpuBusy: Double; var singleMs: Double; var multiMs: Double; var ramGB: Double }

private var benchSink: UInt64 = 0
private func spin(_ n: Int) -> UInt64 {
    var x: UInt64 = 88172645463325252, s: UInt64 = 0
    for _ in 0..<n { x ^= x << 13; x ^= x >> 7; x ^= x << 17; s &+= x }
    return s
}

final class Optimizer: ObservableObject {
    static let djTokens = ["rekordbox", "serato", "traktor", "virtualdj", "djay", "mixxx", "engine dj", "resolume", "ableton"]
    static let protectedTokens = ["kernel", "windowserver", "launchd", "loginwindow", "finder", "dock", "systemuiserver", "controlcenter",
                                  "coreservices", "distnoted", "cfprefsd", "bluetooth", "hidd", "usbd", "airplay", "sharingd", "notification",
                                  "audio", "coreaudio", "spotify", "boost", "tccd", "securityd", "opendirectoryd", "powerd", "thermald"]

    @Published var profile: Profile { didSet { UserDefaults.standard.set(profile.rawValue, forKey: "profile") } }
    @Published var active = false
    @Published var candidates: [Candidate] = []
    @Published var showPlan = false
    @Published var measure = true
    @Published var busy = false
    @Published var status = ""
    @Published var applied: [(pid: Int32, name: String)] = []
    @Published var sleepBlocked = false
    @Published var priorityApps: Set<String> { didSet { UserDefaults.standard.set(Array(priorityApps), forKey: "prio") } }
    @Published var before: Bench?
    @Published var after: Bench?
    @Published var log: [LogEntry] = []

    private var assertions: [IOPMAssertionID] = []
    private let monitor: SystemMonitor
    private let fan: FanController
    private let logURL: URL

    init(monitor: SystemMonitor, fan: FanController) {
        self.monitor = monitor; self.fan = fan
        profile = Profile(rawValue: UserDefaults.standard.string(forKey: "profile") ?? "") ?? .dj
        priorityApps = Set(UserDefaults.standard.stringArray(forKey: "prio") ?? [])
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("BoostXX")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        logURL = dir.appendingPathComponent("log.json")
        if let d = try? Data(contentsOf: logURL), let l = try? JSONDecoder().decode([LogEntry].self, from: d) { log = l }
    }

    func addLog(_ t: String) {
        DispatchQueue.main.async {
            self.log.insert(LogEntry(text: t), at: 0)
            if self.log.count > 300 { self.log.removeLast(self.log.count - 300) }
            if let d = try? JSONEncoder().encode(self.log) { try? d.write(to: self.logURL) }
        }
    }

    // MARK: Diagnóstico
    func isProtected(_ name: String) -> Bool {
        let n = name.lowercased()
        if Optimizer.protectedTokens.contains(where: { n.contains($0) }) { return true }
        if Optimizer.djTokens.contains(where: { n.contains($0) }) { return true }
        return priorityNames().contains(where: { !$0.isEmpty && n.contains($0) })
    }
    private func priorityNames() -> [String] {
        NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier.map(priorityApps.contains) ?? false }.compactMap { $0.localizedName?.lowercased() }
    }

    func diagnose() {
        let me = getuid()
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let threshold: Double = profile == .balanced ? 8 : 3
        var out: [Candidate] = []
        var guiPids = Set<Int32>()
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guiPids.insert(app.processIdentifier)
            let name = app.localizedName ?? "?"
            guard app.processIdentifier != front, app.processIdentifier != getpid(), !isProtected(name), !isProtected(app.bundleIdentifier ?? ""),
                  let p = monitor.procs.first(where: { $0.id == app.processIdentifier }), p.cpu >= threshold, p.uid == me else { continue }
            out.append(Candidate(id: p.id, name: name, cpu: p.cpu, memMB: p.memMB, reason: "App en segundo plano con consumo de CPU", selected: true))
        }
        for p in monitor.procs where p.uid == me && !p.zombie && p.cpu >= Swift.max(threshold, 10) && !guiPids.contains(p.id) && p.id != getpid() && !isProtected(p.name) {
            out.append(Candidate(id: p.id, name: p.name, cpu: p.cpu, memMB: p.memMB, reason: "Proceso auxiliar de usuario", selected: true))
        }
        candidates = Array(out.sorted { $0.cpu > $1.cpu }.prefix(12))
        measure = true
        showPlan = true
    }

    // MARK: Aplicar / revertir
    func activate() {
        showPlan = false; busy = true
        if measure {
            status = "Midiendo rendimiento inicial…"
            runBenchmark { b in
                self.before = b; self.after = nil
                self.applyActions()
                self.status = "Esperando estabilización (4 s)…"
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                    self.status = "Midiendo rendimiento final…"
                    self.runBenchmark { b2 in self.after = b2; self.busy = false; self.status = "" }
                }
            }
        } else { applyActions(); busy = false; status = "" }
    }

    private func applyActions() {
        applied = []
        for c in candidates where c.selected {
            // PRIO_DARWIN_PROCESS=4, PRIO_DARWIN_BG=0x1000: política de fondo reversible (CPU/E-S de menor prioridad).
            if setpriority(4, id_t(c.id), 0x1000) == 0 {
                applied.append((c.id, c.name)); addLog("Prioridad de fondo aplicada a \(c.name) (PID \(c.id))")
            } else { addLog("No se pudo ajustar \(c.name): \(String(cString: strerror(errno)))") }
        }
        if profile == .dj { blockSleep() }
        fan.applyProfile(profile)
        addLog("Boost activado · perfil \(profile.rawValue) · \(applied.count) procesos ajustados" + (fan.helperActive ? " · ventilación: \(fan.mode.rawValue)" : " · ventilación: solo monitorización"))
        active = true
    }

    func deactivate() {
        for a in applied where kill(a.pid, 0) == 0 { _ = setpriority(4, id_t(a.pid), 0) }
        addLog("Boost desactivado: restauradas \(applied.count) prioridades")
        applied = []
        unblockSleep(); fan.release(); active = false
    }

    func blockSleep() {
        guard assertions.isEmpty else { return }
        for type in [kIOPMAssertionTypePreventUserIdleSystemSleep, kIOPMAssertionTypePreventUserIdleDisplaySleep] {
            var id: IOPMAssertionID = 0
            if IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "BOOST XX – sesión DJ" as CFString, &id) == kIOReturnSuccess { assertions.append(id) }
        }
        sleepBlocked = !assertions.isEmpty
        if sleepBlocked { addLog("Suspensión de sistema y pantalla bloqueada durante la sesión") }
    }
    func unblockSleep() {
        guard !assertions.isEmpty else { return }
        assertions.forEach { IOPMAssertionRelease($0) }
        assertions = []; sleepBlocked = false
        addLog("Suspensión del sistema restaurada")
    }

    func fanApplyDJ() { fan.applyProfile(.dj) }
    func fanReleaseIfIdle() { fan.release() }

    func shutdown() { if active { deactivate() } else { unblockSleep() }; fan.shutdown() }

    var activeItems: [(String, Bool)] {
        [("Perfil \(profile.rawValue)", active),
         ("Procesos en segundo plano: \(applied.count)", !applied.isEmpty),
         ("Prevención de suspensión", sleepBlocked),
         ("Control de ventiladores: \(fan.helperActive ? fan.mode.rawValue : "solo lectura")", fan.helperActive && fan.mode != .auto),
         ("Supervisión en tiempo real", true)]
    }

    // MARK: Benchmark real (antes/después)
    func runBenchmark(_ done: @escaping (Bench) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var samples: [Double] = []
            for _ in 0..<3 { samples.append(self.monitor.cpu); Thread.sleep(forTimeInterval: 1) }
            let n = 120_000_000
            let t0 = DispatchTime.now().uptimeNanoseconds
            benchSink &+= spin(n)
            let t1 = DispatchTime.now().uptimeNanoseconds
            let cores = ProcessInfo.processInfo.activeProcessorCount
            DispatchQueue.concurrentPerform(iterations: cores) { _ in _ = spin(n / 2) }
            let t2 = DispatchTime.now().uptimeNanoseconds
            let b = Bench(cpuBusy: samples.reduce(0, +) / Double(samples.count), singleMs: Double(t1 - t0) / 1e6,
                          multiMs: Double(t2 - t1) / 1e6, ramGB: self.monitor.ramUsedGB)
            DispatchQueue.main.async { done(b) }
        }
    }
}
