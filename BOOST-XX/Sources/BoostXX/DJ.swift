import Foundation
import Combine
import AppKit

struct DJApp: Identifiable { var id: String { token }; let token: String; let name: String; var cpu: Double; var memMB: Double; var bundle: String?; var pid: Int32 }

final class DJMode: ObservableObject {
    @Published var apps: [DJApp] = []
    @Published var session = false
    @Published var warnings: [String] = []
    @Published var bottlenecks: [String] = []
    @Published var analysisLikely = false
    private var overload = 0
    private var optimizer: Optimizer?
    func bind(_ o: Optimizer) { optimizer = o }

    func update(procs: [ProcInfo], monitor: SystemMonitor) {
        var found: [DJApp] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            let n = (app.localizedName ?? "").lowercased(), b = (app.bundleIdentifier ?? "").lowercased()
            guard let tok = Optimizer.djTokens.first(where: { n.contains($0) || b.contains($0) }) else { continue }
            let rel = procs.filter { $0.name.lowercased().contains(tok) || $0.id == app.processIdentifier }
            found.append(DJApp(token: tok, name: app.localizedName ?? tok, cpu: rel.reduce(0) { $0 + $1.cpu },
                               memMB: rel.reduce(0) { $0 + $1.memMB }, bundle: app.bundleIdentifier, pid: app.processIdentifier))
        }
        apps = found

        overload = monitor.cpu > 90 ? overload + 1 : 0
        var w: [String] = []
        if overload >= 3 { w.append("CPU saturada de forma sostenida: riesgo de cortes de audio. Cierra apps no esenciales (BOOST XX no lo hace solo).") }
        if let t = monitor.cpuTemp, t >= monitor.alertTemp { w.append(String(format: "Temperatura %.0f °C: posible reducción de frecuencia (thermal throttling).", t)) }
        if session, let b = monitor.battery, !b.onAC { w.append("Funcionas con batería durante una sesión: conecta el cargador.") }
        if session && found.isEmpty { w.append("DJ Session activa, pero no se detecta ningún programa DJ abierto.") }
        warnings = w

        var bn: [String] = []
        if monitor.cpu > 85 { bn.append("CPU: uso total \(Int(monitor.cpu)) %.") }
        if monitor.ramFrac > 0.9 || monitor.ramPressure != "Normal" { bn.append("RAM: presión \(monitor.ramPressure.lowercased()), \(String(format: "%.1f", monitor.ramUsedGB)) de \(String(format: "%.0f", monitor.ramTotalGB)) GB en uso.") }
        if monitor.diskReadMBs + monitor.diskWriteMBs > 150 { bn.append(String(format: "Disco: %.0f MB/s de E/S sostenida.", monitor.diskReadMBs + monitor.diskWriteMBs)) }
        if monitor.storageTotalGB > 0 && monitor.storageFreeGB / monitor.storageTotalGB < 0.1 { bn.append("Almacenamiento: menos del 10 % libre.") }
        if let t = monitor.cpuTemp, t > 85 { bn.append(String(format: "Térmico: CPU a %.0f °C.", t)) }
        bottlenecks = bn
        // Heurística: app DJ con CPU alta + lectura de disco sostenida = análisis probable.
        analysisLikely = found.contains { $0.cpu > 60 } && monitor.diskReadMBs > 5
    }

    func toggleSession(monitor: SystemMonitor) {
        guard let o = optimizer else { return }
        session.toggle()
        if session {
            o.profile = .dj
            for a in apps { if let b = a.bundle { o.priorityApps.insert(b) } }
            o.blockSleep()
            o.fanApplyDJ()
            o.addLog("DJ Session iniciada (\(apps.map { $0.name }.joined(separator: ", ")))")
        } else {
            o.unblockSleep()
            if !o.active { o.fanReleaseIfIdle() }
            o.addLog("DJ Session finalizada")
        }
    }
}
