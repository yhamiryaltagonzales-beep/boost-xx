import Foundation
import Combine
import AppKit

struct CurvePoint: Identifiable, Equatable { let id = UUID(); var temp: Double; var pct: Double }

enum FanMode: String, CaseIterable, Identifiable {
    case auto = "Automático (macOS)", smart = "Auto inteligente", silent = "Silencioso", intensive = "Intensivo", manual = "Manual", curve = "Curva propia"
    var id: String { rawValue }
}

final class FanController: ObservableObject {
    @Published var mode: FanMode = .auto
    @Published var manualPct: Double = 30
    @Published var curve: [CurvePoint] = [CurvePoint(temp: 50, pct: 0), CurvePoint(temp: 65, pct: 20), CurvePoint(temp: 75, pct: 50), CurvePoint(temp: 85, pct: 85), CurvePoint(temp: 92, pct: 100)]
    @Published var helperActive = false
    @Published var helperMessage = ""
    private var statusTimer: Timer?
    private let cfgPath = "/var/tmp/boostxx-fan.json"
    private let statusPath = "/var/tmp/boostxx-fan-status.json"

    init() {
        statusTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.refreshStatus() }
        refreshStatus()
    }

    func refreshStatus() {
        guard let d = try? Data(contentsOf: URL(fileURLWithPath: statusPath)),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let ts = (j["ts"] as? NSNumber)?.doubleValue, Date().timeIntervalSince1970 - ts < 8 else {
            if helperActive { helperActive = false }
            return
        }
        helperActive = true
        helperMessage = (j["reason"] as? String) ?? ""
    }

    /// Pide la contraseña de administrador UNA vez y lanza el helper (solo vive mientras BOOST XX está abierto).
    func enableControl(log: @escaping (String) -> Void) {
        let helper = Bundle.main.bundlePath + "/Contents/MacOS/boostxx-helper"
        guard FileManager.default.isExecutableFile(atPath: helper) else { helperMessage = "Falta boostxx-helper en el paquete."; return }
        write(config())
        DispatchQueue.global().async {
            let src = "do shell script \"'\(helper)' daemon \(getpid()) >/dev/null 2>&1 &\" with administrator privileges"
            var err: NSDictionary?
            NSAppleScript(source: src)?.executeAndReturnError(&err)
            DispatchQueue.main.async {
                if let e = err { self.helperMessage = "No autorizado: \(e["NSAppleScriptErrorMessage"] as? String ?? "cancelado")" }
                else { log("Control de ventiladores autorizado por el usuario"); DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.refreshStatus() } }
            }
        }
    }

    func config() -> [String: Any] {
        switch mode {
        case .auto: return ["mode": "auto"]
        case .manual: return ["mode": "manual", "percent": manualPct, "guard": 95]
        case .curve: return ["mode": "curve", "curve": curve.map { [$0.temp, $0.pct] }, "guard": 95]
        case .smart: return ["mode": "curve", "curve": [[50, 0], [65, 20], [75, 50], [85, 85], [92, 100]], "guard": 95]
        case .silent: return ["mode": "curve", "curve": [[60, 0], [75, 20], [85, 35]], "guard": 88]
        case .intensive: return ["mode": "curve", "curve": [[0, 70], [60, 70], [75, 90], [85, 100]], "guard": 95]
        }
    }

    func apply() { write(config()) }
    func set(_ m: FanMode) { mode = m; apply() }

    private func write(_ cfg: [String: Any]) {
        if let d = try? JSONSerialization.data(withJSONObject: cfg) {
            try? d.write(to: URL(fileURLWithPath: cfgPath))
            chmod(cfgPath, 0o666)
        }
    }

    func applyProfile(_ p: Profile) {
        switch p { case .dj: mode = .smart; case .max: mode = .intensive; case .balanced: mode = .auto }
        apply()
    }
    func release() { mode = .auto; write(["mode": "auto"]) }
    func shutdown() { write(["mode": "auto", "quit": true]) }
}
