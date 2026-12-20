import SwiftUI
import AppKit

struct DJView: View {
    @EnvironmentObject var m: SystemMonitor
    @EnvironmentObject var dj: DJMode
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("DJ Mode").font(.system(size: 24, weight: .bold))
            Card("DJ Session") {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(dj.session ? "Sesión activa" : "Sesión inactiva").font(.system(size: 15, weight: .semibold))
                        Text("Bloquea la suspensión, marca como prioritarios los programas DJ abiertos y supervisa sobrecargas. No cierra ninguna aplicación.").font(.system(size: 11)).foregroundColor(T.dim)
                    }
                    Spacer()
                    Button(dj.session ? "Finalizar" : "Iniciar DJ SESSION") { dj.toggleSession(monitor: m) }.buttonStyle(SoftButtonStyle(tint: dj.session ? .green : T.blue))
                }
            }
            ForEach(dj.warnings, id: \.self) { Banner(text: $0) }
            Card("Programas DJ detectados") {
                if dj.apps.isEmpty { Text("Ninguno abierto (Rekordbox, Serato, Traktor, VirtualDJ, djay, Mixxx, Resolume, Ableton…)").font(.system(size: 11)).foregroundColor(T.dim) }
                ForEach(dj.apps) { a in Row(a: a.name, b: String(format: "CPU %.0f%% · RAM %.0f MB", a.cpu, a.memMB)) }
                if dj.analysisLikely { Banner(text: "Posible análisis musical en curso (CPU alta + lectura de disco sostenida). Estimación heurística.", color: T.blue) }
            }
            HStack(alignment: .top, spacing: 14) {
                Card("CPU total") { Sparkline(values: m.cpuHist, maxValue: 100).frame(height: 70); Text(pctText(m.cpu)).font(.system(size: 20, weight: .semibold)) }
                Card("Cuellos de botella") {
                    if dj.bottlenecks.isEmpty { Text("Ninguno detectado").font(.system(size: 12)).foregroundColor(.green) }
                    ForEach(dj.bottlenecks, id: \.self) { Text("• " + $0).font(.system(size: 12)) }
                }
            }
        }
    }
}

struct AnalysisView: View {
    @EnvironmentObject var a: MusicAnalysis
    @EnvironmentObject var m: SystemMonitor
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Smart Analysis").font(.system(size: 24, weight: .bold))
            Text("Solo lectura: BOOST XX no modifica archivos, metadatos ni bases de datos de Rekordbox/Serato.").font(.system(size: 11)).foregroundColor(T.dim)
            Card("Biblioteca") {
                HStack {
                    Button("Elegir carpeta de música…") { a.choose() }.buttonStyle(SoftButtonStyle())
                    Button(a.testing ? "Midiendo…" : "Test de lectura del disco") { a.readTest() }.buttonStyle(SoftButtonStyle()).disabled(a.fileCount == 0 || a.testing)
                    if a.scanning || a.testing { ProgressView().scaleEffect(0.6) }
                }
                if let f = a.folder { Row(a: "Carpeta", b: f.lastPathComponent) }
                if a.fileCount > 0 {
                    Row(a: "Archivos de audio", b: "\(a.fileCount)")
                    Row(a: "Tamaño total", b: ByteCountFormatter.string(fromByteCount: a.totalBytes, countStyle: .file))
                    ForEach(a.byExt, id: \.0) { Row(a: $0.0, b: "\($0.1) · " + ByteCountFormatter.string(fromByteCount: $0.2, countStyle: .file)) }
                    if let r = a.readMBs { Row(a: "Lectura medida", b: String(format: "%.0f MB/s", r)) }
                }
            }
            if !a.notes.isEmpty { Card("Diagnóstico") { ForEach(a.notes, id: \.self) { Text("• " + $0).font(.system(size: 12)) } } }
            Card("Supervisar un análisis en curso") {
                HStack {
                    Button(a.supervising ? "Detener supervisión" : "Iniciar supervisión") { a.toggleSupervision() }.buttonStyle(SoftButtonStyle(tint: a.supervising ? .red : T.blue))
                    Text("Inicia esto y lanza el análisis en tu programa DJ.").font(.system(size: 11)).foregroundColor(T.dim)
                }
                if a.samples > 0 {
                    Row(a: "Duración", b: String(format: "%.0f s", a.seconds))
                    Row(a: "CPU media / pico", b: String(format: "%.0f %% / %.0f %%", a.cpuAvg, a.cpuPeak))
                    Row(a: "RAM pico", b: fmtGB(a.ramPeak))
                    Row(a: "Lectura disco media / pico", b: String(format: "%.0f / %.0f MB/s", a.readAvg, a.readPeak))
                }
            }
        }
    }
}

struct FanView: View {
    @EnvironmentObject var m: SystemMonitor
    @EnvironmentObject var f: FanController
    @EnvironmentObject var o: Optimizer
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Fan Control").font(.system(size: 24, weight: .bold))
            if let a = m.alert { Banner(text: a, color: .red) }
            HStack(spacing: 24) {
                ForEach(m.fans) { fan in
                    GaugeRing(value: fan.max > 0 ? fan.actual / fan.max : 0, title: "FAN \(fan.id + 1)", text: "\(Int(fan.actual))")
                }
                GaugeRing(value: (m.cpuTemp ?? 0) / 105, title: "CPU °C", text: m.cpuTemp.map { "\(Int($0))" } ?? "—", color: heat(m.cpuTemp ?? 0))
                GaugeRing(value: (m.gpuTemp ?? 0) / 105, title: "GPU °C", text: m.gpuTemp.map { "\(Int($0))" } ?? "N/D", color: heat(m.gpuTemp ?? 0))
            }
            if !m.smcAvailable { Banner(text: "No se puede acceder al SMC en este equipo/versión de macOS: solo supervisión.") }
            else if m.fans.isEmpty { Banner(text: "macOS no expone ventiladores en este equipo: solo supervisión de temperatura.") }
            Card("Control") {
                if f.helperActive {
                    HStack { Circle().fill(Color.green).frame(width: 8, height: 8); Text("Control activo · \(f.helperMessage)").font(.system(size: 12)) }
                } else {
                    Text("Para escribir velocidades se necesita autorización de administrador (una vez por sesión). Sin ella, BOOST XX solo supervisa. La protección térmica original nunca se desactiva: si la CPU supera el límite, el control vuelve a macOS.").font(.system(size: 11)).foregroundColor(T.dim)
                    Button("Habilitar control de ventiladores…") { f.enableControl { o.addLog($0) } }.buttonStyle(SoftButtonStyle()).disabled(m.fans.isEmpty)
                    if !f.helperMessage.isEmpty { Text(f.helperMessage).font(.system(size: 11)).foregroundColor(.orange) }
                }
                Picker("", selection: Binding(get: { f.mode }, set: { f.set($0) })) { ForEach(FanMode.allCases) { Text($0.rawValue).tag($0) } }.labelsHidden()
                if f.mode == .manual {
                    HStack { Text("0 %").font(.system(size: 10)); Slider(value: $f.manualPct, in: 0...100, step: 5, onEditingChanged: { editing in if !editing { f.apply() } }); Text("100 %").font(.system(size: 10)) }
                    Text("Potencia \(Int(f.manualPct)) %: 0 % = RPM mínimo del fabricante, 100 % = RPM máximo seguro.").font(.system(size: 10)).foregroundColor(T.dim)
                }
            }
            if f.mode == .curve {
                Card("Curva de ventilación (temperatura → potencia)") {
                    Sparkline(values: f.curve.map { $0.pct }, maxValue: 100).frame(height: 70)
                    ForEach(f.curve.indices, id: \.self) { i in
                        HStack { Text("\(Int(f.curve[i].temp)) °C").frame(width: 60, alignment: .leading).font(.system(size: 12)).monospacedDigit()
                            Slider(value: $f.curve[i].pct, in: 0...100, step: 5, onEditingChanged: { e in if !e { f.apply() } })
                            Text("\(Int(f.curve[i].pct)) %").frame(width: 46).font(.system(size: 12)).monospacedDigit() }
                    }
                }
            }
            Card("Alerta de temperatura") {
                HStack { Text("Avisar a partir de \(Int(m.alertTemp)) °C").font(.system(size: 12))
                    Slider(value: Binding(get: { m.alertTemp }, set: { m.alertTemp = $0; m.objectWillChange.send() }), in: 70...100, step: 1) }
            }
        }
    }
}

struct MonitorView: View {
    @EnvironmentObject var m: SystemMonitor
    @State private var byMem = false
    func tile(_ t: String, _ v: String, _ h: [Double], mx: Double? = nil, c: Color = T.blue) -> some View {
        Card(t) { Text(v).font(.system(size: 18, weight: .semibold, design: .rounded)).monospacedDigit(); Sparkline(values: h, maxValue: mx, color: c).frame(height: 50) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("System Monitor").font(.system(size: 24, weight: .bold))
            HStack(spacing: 14) {
                tile("CPU", pctText(m.cpu), m.cpuHist, mx: 100)
                tile("RAM", "\(fmtGB(m.ramUsedGB)) / \(fmtGB(m.ramTotalGB))", m.ramHist, mx: 100)
                tile("GPU", m.gpu.map { pctText($0) } ?? "N/D", m.gpuHist, mx: 100)
            }
            HStack(spacing: 14) {
                tile("Temperatura", m.cpuTemp.map { String(format: "%.0f °C", $0) } ?? "N/D", m.tempHist, mx: 110, c: heat(m.cpuTemp ?? 0))
                tile("Ventilador", m.fans.isEmpty ? "N/D" : m.fans.map { "\(Int($0.actual)) rpm" }.joined(separator: " · "), m.fanHist)
                tile("SSD", String(format: "%.0f ↓ %.0f ↑ MB/s", m.diskReadMBs, m.diskWriteMBs), m.diskHist)
            }
            Card("Batería") {
                if let b = m.battery {
                    Row(a: "Estado", b: "\(b.percent) % · \(b.charging ? "cargando" : (b.onAC ? "conectado" : "descargando"))")
                    if let w = b.watts { Row(a: "Consumo", b: String(format: "%.1f W", w)) }
                    if let c = b.cycles { Row(a: "Ciclos", b: "\(c)") }
                    Sparkline(values: m.battHist).frame(height: 40)
                } else { Text("Sin batería detectada").font(.system(size: 12)).foregroundColor(T.dim) }
            }
            Card("Procesos") {
                Picker("", selection: $byMem) { Text("Por CPU").tag(false); Text("Por memoria").tag(true) }.pickerStyle(SegmentedPickerStyle()).frame(width: 220)
                ForEach(m.procs.sorted { byMem ? $0.memMB > $1.memMB : $0.cpu > $1.cpu }.prefix(15)) { p in
                    Row(a: "\(p.name)  (\(p.id))", b: String(format: "%.1f%% · %.0f MB", p.cpu, p.memMB))
                }
            }
        }
    }
}

struct CleanerView: View {
    @EnvironmentObject var c: Cleaner
    @EnvironmentObject var m: SystemMonitor
    @State private var confirm = false
    @State private var quitTarget: ProcInfo?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Text("Smart Cleaner").font(.system(size: 24, weight: .bold)); Spacer()
                Button(c.scanning ? "Analizando…" : "Analizar") { c.scan() }.buttonStyle(SoftButtonStyle()).disabled(c.scanning) }
            Card("Recomendaciones") { ForEach(c.recommendations, id: \.self) { Text("• " + $0).font(.system(size: 12)) } }
            if c.totalGB > 0 { Card("Espacio") { Row(a: "Libre", b: String(format: "%.0f GB de %.0f GB", c.freeGB, c.totalGB)) } }
            Card("Cachés, registros y temporales") {
                Text("Se excluyen siempre bibliotecas y ajustes de programas DJ, archivos personales y componentes del sistema. Los elementos se mueven a la Papelera (recuperables).").font(.system(size: 10)).foregroundColor(T.dim)
                if c.items.isEmpty { Text("Pulsa Analizar").font(.system(size: 12)).foregroundColor(T.dim) }
                ForEach(c.items.indices, id: \.self) { i in
                    Toggle(isOn: $c.items[i].selected) {
                        HStack { VStack(alignment: .leading) { Text(c.items[i].name).font(.system(size: 12)); Text(c.items[i].category).font(.system(size: 10)).foregroundColor(T.dim) }
                            Spacer(); Text(ByteCountFormatter.string(fromByteCount: c.items[i].bytes, countStyle: .file)).font(.system(size: 12)).monospacedDigit() }
                    }
                }
                if c.selectedBytes > 0 { Button("Mover \(ByteCountFormatter.string(fromByteCount: c.selectedBytes, countStyle: .file)) a la Papelera…") { confirm = true }.buttonStyle(SoftButtonStyle(tint: .orange)) }
                if !c.message.isEmpty { Text(c.message).font(.system(size: 11)).foregroundColor(.green) }
            }
            Card("Aplicaciones de inicio") {
                HStack { Button("Leer Login Items") { c.readLoginItems() }.buttonStyle(SoftButtonStyle()); Button("Abrir Ajustes del Sistema") { c.openLoginSettings() }.buttonStyle(SoftButtonStyle(tint: .gray)) }
                ForEach(c.loginItems, id: \.self) { Text("● " + $0).font(.system(size: 12)) }
                ForEach(c.startup) { s in Row(a: s.label, b: URL(fileURLWithPath: s.source).lastPathComponent) }
            }
            Card("Procesos bloqueados o saturados") {
                if c.stuck.isEmpty { Text("Ninguno").font(.system(size: 12)).foregroundColor(.green) }
                ForEach(c.stuck) { p in
                    HStack { Text("\(p.name) (\(p.id)) · \(p.zombie ? "zombie" : String(format: "%.0f%% CPU sostenida", p.cpu))").font(.system(size: 12)); Spacer()
                        if !p.zombie, NSRunningApplication(processIdentifier: p.id) != nil { Button("Pedir cierre…") { quitTarget = p }.buttonStyle(SoftButtonStyle(tint: .orange)) } }
                }
            }
        }
        .alert(isPresented: $confirm) {
            Alert(title: Text("¿Mover a la Papelera?"), message: Text("Se moverán los elementos seleccionados (\(ByteCountFormatter.string(fromByteCount: c.selectedBytes, countStyle: .file))). Podrás recuperarlos desde la Papelera."),
                  primaryButton: .destructive(Text("Mover")) { c.cleanSelected() }, secondaryButton: .cancel(Text("Cancelar")))
        }
        .sheet(item: Binding(get: { quitTarget.map { QuitTarget(p: $0) } }, set: { if $0 == nil { quitTarget = nil } })) { t in
            VStack(spacing: 14) {
                Text("Pedir a \(t.p.name) que se cierre").font(.system(size: 16, weight: .bold))
                Text("Se enviará una petición de cierre normal; la app podría pedirte guardar cambios. No se fuerza nada.").font(.system(size: 12)).foregroundColor(T.dim)
                HStack { Button("Cancelar") { quitTarget = nil }.buttonStyle(SoftButtonStyle(tint: .gray))
                    Button("Pedir cierre") { NSRunningApplication(processIdentifier: t.p.id)?.terminate(); quitTarget = nil }.buttonStyle(SoftButtonStyle(tint: .orange)) }
            }.padding(24).frame(width: 420).background(T.bg)
        }
    }
}
struct QuitTarget: Identifiable, Equatable { let p: ProcInfo; var id: Int32 { p.id } }

struct SettingsView: View {
    @EnvironmentObject var m: SystemMonitor
    @EnvironmentObject var o: Optimizer
    @EnvironmentObject var f: FanController
    static func hw() -> String { var s = 0; sysctlbyname("hw.model", nil, &s, nil, 0); var b = [CChar](repeating: 0, count: s); sysctlbyname("hw.model", &b, &s, nil, 0); return String(cString: b) }
    var body: some View {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        VStack(alignment: .leading, spacing: 16) {
            Text("Settings").font(.system(size: 24, weight: .bold))
            Card("Muestreo") {
                Picker("Intervalo", selection: Binding(get: { m.interval }, set: { m.interval = $0; m.objectWillChange.send() })) {
                    Text("1 s").tag(1.0); Text("2 s").tag(2.0); Text("5 s").tag(5.0)
                }.pickerStyle(SegmentedPickerStyle()).frame(width: 220)
                Text("Con la ventana en segundo plano BOOST XX muestrea 3 veces más despacio para gastar menos.").font(.system(size: 10)).foregroundColor(T.dim)
            }
            Card("Compatibilidad de este equipo") {
                Row(a: "Modelo", b: SettingsView.hw())
                Row(a: "macOS", b: "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)" + (v.majorVersion < 11 ? "  ⚠︎ requiere 11 o superior" : ""))
                Row(a: "Procesador", b: "\(ProcessInfo.processInfo.activeProcessorCount) hilos · \(fmtGB(m.ramTotalGB)) RAM")
                Row(a: "SMC (temperaturas/ventiladores)", b: m.smcAvailable ? "accesible" : "no accesible")
                Row(a: "Ventiladores detectados", b: "\(m.fans.count)")
                Row(a: "Temperatura CPU", b: m.cpuTemp != nil ? "disponible" : "no disponible")
                Row(a: "GPU", b: m.gpu != nil ? "disponible" : "no disponible")
                Row(a: "Batería", b: m.battery != nil ? "disponible" : "no disponible")
                Row(a: "Escritura de ventiladores", b: f.helperActive ? "autorizada" : "requiere autorización")
            }
            Card("Revertir") {
                Button("Revertir toda la configuración") { o.deactivate() }.buttonStyle(SoftButtonStyle(tint: .orange))
                Text("Restaura prioridades de procesos, suspensión y ventiladores.").font(.system(size: 10)).foregroundColor(T.dim)
            }
            Card("Registro") { ForEach(o.log.prefix(30)) { Row(a: $0.text, b: timeString($0.date)) } }
        }
    }
}
