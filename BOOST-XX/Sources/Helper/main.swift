import Foundation
import Darwin

// boostxx-helper: se ejecuta como root (el usuario lo autoriza con contraseña) y aplica la configuración de ventiladores
// que BOOST XX escribe en /var/tmp/boostxx-fan.json. Siempre respeta min/max del fabricante, libera el control a macOS
// ante temperaturas altas y al cerrarse la app.
let cfgPath = "/var/tmp/boostxx-fan.json"
let statusPath = "/var/tmp/boostxx-fan-status.json"

guard let smc = SMC() else { print("SMC no disponible"); exit(2) }

func releaseAndExit(_ code: Int32) -> Never {
    smc.releaseFans()
    try? FileManager.default.removeItem(atPath: statusPath)
    exit(code)
}

let args = CommandLine.arguments
if args.count >= 2 && args[1] == "status" {
    print("fans:", smc.readFans(), "temps:", smc.readTemps())
    exit(0)
}
guard args.count >= 3, args[1] == "daemon", let ppid = Int32(args[2]) else {
    print("uso: boostxx-helper status | daemon <pid-de-la-app>")
    exit(1)
}
guard getuid() == 0 else { print("Se requieren privilegios de administrador"); exit(3) }

signal(SIGTERM) { _ in releaseAndExit(0) }
signal(SIGINT) { _ in releaseAndExit(0) }

if let d = try? Data(contentsOf: URL(fileURLWithPath: statusPath)),
   let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
   let pid = (j["pid"] as? NSNumber)?.int32Value, pid != getpid(), kill(pid, 0) == 0,
   let ts = (j["ts"] as? NSNumber)?.doubleValue, Date().timeIntervalSince1970 - ts < 6 {
    print("Ya hay un helper activo"); exit(0)
}

func interpolate(_ pts: [[Double]], _ t: Double) -> Double {
    let s = pts.filter { $0.count == 2 }.sorted { $0[0] < $1[0] }
    guard let first = s.first, let last = s.last else { return 0 }
    if t <= first[0] { return first[1] }
    if t >= last[0] { return last[1] }
    for i in 1..<s.count where t <= s[i][0] {
        let a = s[i - 1], b = s[i]
        let f = (t - a[0]) / Swift.max(b[0] - a[0], 0.001)
        return a[1] + f * (b[1] - a[1])
    }
    return last[1]
}

while true {
    if kill(ppid, 0) != 0 { break }
    var cfg: [String: Any] = [:]
    if let d = try? Data(contentsOf: URL(fileURLWithPath: cfgPath)),
       let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { cfg = j }
    if (cfg["quit"] as? Bool) == true { break }

    let mode = cfg["mode"] as? String ?? "auto"
    let guardT = Swift.max(70, Swift.min(100, (cfg["guard"] as? NSNumber)?.doubleValue ?? 95))
    let t = smc.readTemps().cpu ?? 0
    let fans = smc.readFans()
    var reason = "ok"
    var pct: Double? = nil

    if t >= guardT { smc.releaseFans(); reason = "protección térmica: control devuelto a macOS" }
    else if mode == "manual" { pct = (cfg["percent"] as? NSNumber)?.doubleValue ?? 0 }
    else if mode == "curve" {
        let raw = (cfg["curve"] as? [[NSNumber]]) ?? []
        pct = interpolate(raw.map { $0.map { $0.doubleValue } }, t)
    } else { smc.releaseFans(); reason = "automático (macOS)" }

    var applied: Double = 0
    if let p = pct {
        let c = Swift.max(0, Swift.min(100, p))
        for f in fans where f.max > f.min {
            let rpm = f.min + (f.max - f.min) * c / 100
            smc.setFan(index: f.id, rpm: rpm); applied = rpm
        }
        reason = "control activo (\(Int(c)) %)"
    }
    let st: [String: Any] = ["pid": Int(getpid()), "ts": Date().timeIntervalSince1970, "mode": mode,
                             "reason": reason, "rpm": applied, "temp": t]
    if let d = try? JSONSerialization.data(withJSONObject: st) {
        try? d.write(to: URL(fileURLWithPath: statusPath))
        chmod(statusPath, 0o644)
    }
    sleep(2)
}
releaseAndExit(0)
