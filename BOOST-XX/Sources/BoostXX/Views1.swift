import SwiftUI
import AppKit

struct DashboardView: View {
    @EnvironmentObject var m: SystemMonitor
    @EnvironmentObject var o: Optimizer
    @EnvironmentObject var f: FanController
    @EnvironmentObject var dj: DJMode

    var general: (String, Color) {
        if (m.cpuTemp ?? 0) >= m.alertTemp || m.ramPressure == "Crítica" { return ("ATENCIÓN · temperatura o memoria críticas", .red) }
        if m.cpu > 85 || m.ramPressure == "Alta" { return ("CARGA ALTA", .orange) }
        return ("SISTEMA ESTABLE", .green)
    }

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 4) {
                Text("BOOST XX").font(.system(size: 34, weight: .heavy)).kerning(5).foregroundColor(.white)
                Text("MAC PERFORMANCE OPTIMIZER").font(.system(size: 11, weight: .medium)).kerning(3).foregroundColor(T.blue)
            }
            if let a = m.alert { Banner(text: a, color: .red) }
            HStack(spacing: 28) {
                GaugeRing(value: m.cpu / 100, title: "CPU", text: pctText(m.cpu), color: heat(m.cpu, warn: 70, bad: 90))
                GaugeRing(value: m.ramFrac, title: "RAM", text: pctText(m.ramFrac * 100), color: heat(m.ramFrac * 100, warn: 75, bad: 90))
                GaugeRing(value: (m.cpuTemp ?? 0) / 105, title: "TEMPERATURE", text: m.cpuTemp.map { "\(Int($0))°" } ?? "—", color: heat(m.cpuTemp ?? 0))
                GaugeRing(value: m.storageFrac, title: "STORAGE", text: pctText(m.storageFrac * 100), color: heat(m.storageFrac * 100, warn: 80, bad: 92))
            }.padding(.vertical, 6)

            VStack(spacing: 10) {
                Button(action: { o.active ? o.deactivate() : o.diagnose() }) {
                    Text(o.busy ? "OPTIMIZANDO…" : (o.active ? "BOOST ACTIVO · DESACTIVAR" : "ACTIVATE BOOST"))
                }.buttonStyle(BoostButtonStyle(on: o.active)).disabled(o.busy)
                if o.busy || !o.status.isEmpty { HStack { ProgressView().scaleEffect(0.6); Text(o.status).font(.system(size: 11)).foregroundColor(T.dim) } }
            }

            HStack(alignment: .top, spacing: 14) {
                Card("DJ Performance · perfil") {
                    Picker("", selection: $o.profile) { ForEach(Profile.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(MenuPickerStyle()).labelsHidden()
                    Text(o.profile.blurb).font(.system(size: 11)).foregroundColor(T.dim)
                    Row(a: "DJ Session", b: dj.session ? "ACTIVA" : "inactiva")
                }
                Card("Aplicaciones prioritarias") {
                    let names = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier.map(o.priorityApps.contains) ?? false }.compactMap { $0.localizedName }
                    if names.isEmpty && dj.apps.isEmpty { Text("Ninguna. Elígelas en XX Performance.").font(.system(size: 11)).foregroundColor(T.dim) }
                    ForEach(Array(Set(names + dj.apps.map { $0.name })).sorted(), id: \.self) { Text("● " + $0).font(.system(size: 12)) }
                }
                Card("Ventiladores") {
                    if m.fans.isEmpty { Text(m.smcAvailable ? "Sin ventiladores detectados" : "SMC no accesible").font(.system(size: 11)).foregroundColor(T.dim) }
                    ForEach(m.fans) { Row(a: "Ventilador \($0.id + 1)", b: "\(Int($0.actual)) rpm") }
                    Row(a: "Control", b: f.helperActive ? f.mode.rawValue : "solo lectura")
                }
                Card("Procesos activos") {
                    ForEach(m.procs.sorted { $0.cpu > $1.cpu }.prefix(4)) { Row(a: $0.name, b: String(format: "%.0f%%", $0.cpu)) }
                }
            }

            HStack(alignment: .top, spacing: 14) {
                Card("Estado general") {
                    HStack { Circle().fill(general.1).frame(width: 9, height: 9); Text(general.0).font(.system(size: 12, weight: .semibold)) }
                    Row(a: "RAM", b: "\(fmtGB(m.ramUsedGB)) / \(fmtGB(m.ramTotalGB)) · presión \(m.ramPressure)")
                    Row(a: "Disco E/S", b: String(format: "%.0f ↓ / %.0f ↑ MB/s", m.diskReadMBs, m.diskWriteMBs))
                    if let b = m.battery { Row(a: "Batería", b: "\(b.percent) % · \(b.onAC ? "red" : "batería")") }
                }
                Card("Optimizaciones activas") {
                    ForEach(Array(o.activeItems.enumerated()), id: \.offset) { _, it in
                        HStack(spacing: 8) { Image(systemName: it.1 ? "checkmark.circle.fill" : "circle").foregroundColor(it.1 ? .green : T.dim); Text(it.0).font(.system(size: 12)) }
                    }
                }
            }
            BenchCard()
        }
        .sheet(isPresented: $o.showPlan) { PlanSheet() }
    }
}

struct PlanSheet: View {
    @EnvironmentObject var o: Optimizer
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Plan de optimización").font(.system(size: 18, weight: .bold))
            Text("Perfil \(o.profile.rawValue). BOOST XX no cierra nada. Solo propone bajar a prioridad de fondo estos procesos (reversible). Desmarca los que no quieras tocar.").font(.system(size: 12)).foregroundColor(T.dim)
            if o.candidates.isEmpty { Banner(text: "No hay procesos secundarios que molesten ahora mismo. Se aplicará solo el perfil (suspensión/ventilación).", color: T.blue) }
            ScrollView { VStack(spacing: 6) {
                ForEach(o.candidates.indices, id: \.self) { i in
                    HStack {
                        Toggle("", isOn: $o.candidates[i].selected).labelsHidden()
                        VStack(alignment: .leading) { Text(o.candidates[i].name).font(.system(size: 13, weight: .medium)); Text(o.candidates[i].reason).font(.system(size: 10)).foregroundColor(T.dim) }
                        Spacer()
                        Text(String(format: "%.0f%% CPU · %.0f MB", o.candidates[i].cpu, o.candidates[i].memMB)).font(.system(size: 11)).monospacedDigit().foregroundColor(T.dim)
                    }.padding(8).background(RoundedRectangle(cornerRadius: 8).fill(T.panel2))
                }
            } }.frame(height: 220)
            Toggle("Medir rendimiento antes y después (≈ 12 s, usa CPU brevemente)", isOn: $o.measure).font(.system(size: 12))
            HStack { Spacer()
                Button("Cancelar") { o.showPlan = false }.buttonStyle(SoftButtonStyle(tint: .gray))
                Button("Aplicar") { o.activate() }.buttonStyle(SoftButtonStyle())
            }
        }.padding(24).frame(width: 600).background(T.bg)
    }
}

struct BenchCard: View {
    @EnvironmentObject var o: Optimizer
    func delta(_ a: Double, _ b: Double, lowerIsBetter: Bool = true) -> String {
        guard a > 0 else { return "—" }
        let d = (b - a) / a * 100
        return String(format: "%+.1f %%", d) + (abs(d) < 5 ? " (dentro del ruido)" : (((d < 0) == lowerIsBetter) ? " ✓" : " ✗"))
    }
    var body: some View {
        if let a = o.before, let b = o.after {
            Card("Prueba real antes / después") {
                Row(a: "CPU ocupada por otros procesos", b: String(format: "%.1f %% → %.1f %%", a.cpuBusy, b.cpuBusy))
                Row(a: "Test 1 hilo (menos ms = mejor)", b: String(format: "%.0f → %.0f ms · %@", a.singleMs, b.singleMs, delta(a.singleMs, b.singleMs)))
                Row(a: "Test multihilo", b: String(format: "%.0f → %.0f ms · %@", a.multiMs, b.multiMs, delta(a.multiMs, b.multiMs)))
                Row(a: "RAM en uso", b: String(format: "%.2f → %.2f GB", a.ramGB, b.ramGB))
                Text("Resultados medidos, no estimados. Variaciones menores del 5 % son ruido normal de medición.").font(.system(size: 10)).foregroundColor(T.dim)
            }
        }
    }
}

struct PerformanceView: View {
    @EnvironmentObject var m: SystemMonitor
    @EnvironmentObject var o: Optimizer
    @State private var apps: [NSRunningApplication] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("XX Performance").font(.system(size: 24, weight: .bold))
            Card("Perfiles") {
                ForEach(Profile.allCases) { p in
                    Button(action: { o.profile = p }) {
                        HStack { Image(systemName: o.profile == p ? "largecircle.fill.circle" : "circle").foregroundColor(T.blue)
                            VStack(alignment: .leading) { Text(p.rawValue).font(.system(size: 13, weight: .semibold)); Text(p.blurb).font(.system(size: 11)).foregroundColor(T.dim) }; Spacer() }
                    }.buttonStyle(PlainButtonStyle())
                }
            }
            Card("Aplicaciones prioritarias (nunca se tocan)") {
                ForEach(apps, id: \.processIdentifier) { app in
                    let id = app.bundleIdentifier ?? ""
                    Toggle(isOn: Binding(get: { o.priorityApps.contains(id) }, set: { on in if on { o.priorityApps.insert(id) } else { o.priorityApps.remove(id) } })) {
                        Text(app.localizedName ?? id).font(.system(size: 12))
                    }
                }
            }
            Card("Procesos que más consumen") {
                ForEach(m.procs.sorted { $0.cpu > $1.cpu }.prefix(8)) { p in
                    Row(a: p.name, b: String(format: "%.0f%% · %.0f MB", p.cpu, p.memMB))
                }
            }
            Card("Registro de optimizaciones") {
                if o.log.isEmpty { Text("Sin entradas").foregroundColor(T.dim).font(.system(size: 11)) }
                ForEach(o.log.prefix(12)) { Row(a: $0.text, b: timeString($0.date)) }
            }
        }
        .onAppear { apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.processIdentifier != getpid() } }
    }
}

private let timeFmt: DateFormatter = { let f = DateFormatter(); f.timeStyle = .medium; f.dateStyle = .none; return f }()
func timeString(_ d: Date) -> String { timeFmt.string(from: d) }
