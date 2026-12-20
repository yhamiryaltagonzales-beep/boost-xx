import Foundation
import Combine
import AppKit

struct CleanItem: Identifiable { let id = UUID(); let url: URL; let name: String; let bytes: Int64; let category: String; var selected: Bool }
struct StartupItem: Identifiable { let id = UUID(); let label: String; let program: String; let source: String; let url: URL? }

final class Cleaner: ObservableObject {
    @Published var items: [CleanItem] = []
    @Published var scanning = false
    @Published var startup: [StartupItem] = []
    @Published var loginItems: [String] = []
    @Published var stuck: [ProcInfo] = []
    @Published var message = ""
    @Published var freeGB: Double = 0
    @Published var totalGB: Double = 0
    private var hot: [Int32: Int] = [:]
    private var logger: ((String) -> Void)?
    func bind(log: @escaping (String) -> Void) { logger = log }

    // Nunca se tocan: bibliotecas/ajustes de programas DJ ni componentes del sistema.
    static let protectedTokens = ["rekordbox", "pioneer", "serato", "traktor", "native instruments", "virtualdj", "djay", "mixxx", "engine dj",
                                  "com.apple.", "apple", "keychain", "cloudkit", "icloud", "google/chrome/default"]

    var selectedBytes: Int64 { items.filter { $0.selected }.reduce(0) { $0 + $1.bytes } }

    func scan() {
        scanning = true; message = ""
        DispatchQueue.global(qos: .utility).async {
            let fm = FileManager.default
            let home = fm.homeDirectoryForCurrentUser
            var found: [CleanItem] = []
            func add(_ dir: URL, _ cat: String, minAgeDays: Double? = nil) {
                guard let kids = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: []) else { return }
                for k in kids {
                    let low = k.lastPathComponent.lowercased()
                    if Cleaner.protectedTokens.contains(where: { low.contains($0) }) { continue }
                    if let age = minAgeDays, let m = (try? k.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
                       Date().timeIntervalSince(m) < age * 86400 { continue }
                    let size = Cleaner.size(of: k)
                    if size >= 512 * 1024 { found.append(CleanItem(url: k, name: k.lastPathComponent, bytes: size, category: cat, selected: false)) }
                }
            }
            add(home.appendingPathComponent("Library/Caches"), "Caché de apps")
            add(home.appendingPathComponent("Library/Logs"), "Registros")
            add(home.appendingPathComponent("Library/Developer/Xcode/DerivedData"), "Compilaciones Xcode")
            add(URL(fileURLWithPath: NSTemporaryDirectory()), "Temporales (+3 días)", minAgeDays: 3)

            var startupItems: [StartupItem] = []
            for dir in [home.appendingPathComponent("Library/LaunchAgents"), URL(fileURLWithPath: "/Library/LaunchAgents")] {
                guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
                for f in files where f.pathExtension == "plist" {
                    guard let d = NSDictionary(contentsOf: f) as? [String: Any] else { continue }
                    let prog = (d["Program"] as? String) ?? (d["ProgramArguments"] as? [String])?.first ?? "?"
                    startupItems.append(StartupItem(label: (d["Label"] as? String) ?? f.lastPathComponent, program: prog, source: dir.path, url: f))
                }
            }
            var fg = 0.0, tg = 0.0
            if let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
                tg = Double(v.volumeTotalCapacity ?? 0) / 1e9; fg = Double(v.volumeAvailableCapacityForImportantUsage ?? 0) / 1e9
            }
            DispatchQueue.main.async {
                self.items = found.sorted { $0.bytes > $1.bytes }
                self.startup = startupItems; self.freeGB = fg; self.totalGB = tg; self.scanning = false
            }
        }
    }

    static func size(of url: URL) -> Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }) else { return 0 }
        var total: Int64 = 0
        for case let f as URL in e {
            if let v = try? f.resourceValues(forKeys: Set(keys)), v.isRegularFile == true { total += Int64(v.totalFileAllocatedSize ?? 0) }
        }
        return total
    }

    /// Mueve a la Papelera (recuperable). Solo se llama tras confirmación explícita del usuario.
    func cleanSelected() {
        let sel = items.filter { $0.selected }
        var moved: Int64 = 0, ok = 0, fail = 0
        for i in sel {
            do { try FileManager.default.trashItem(at: i.url, resultingItemURL: nil); moved += i.bytes; ok += 1 }
            catch { fail += 1 }
        }
        items.removeAll { it in sel.contains { $0.id == it.id } }
        message = "Movidos \(ok) elementos a la Papelera (\(ByteCountFormatter.string(fromByteCount: moved, countStyle: .file)))" + (fail > 0 ? " · \(fail) no se pudieron mover" : "") + ". Vacía la Papelera para liberar el espacio."
        logger?(message)
    }

    func readLoginItems() {
        DispatchQueue.global().async {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", "tell application \"System Events\" to get the name of every login item"]
            let pipe = Pipe(); p.standardOutput = pipe; p.standardError = Pipe()
            try? p.run(); p.waitUntilExit()
            let s = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let names = s.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: ", ").filter { !$0.isEmpty }
            DispatchQueue.main.async { self.loginItems = names; if names.isEmpty { self.message = "Sin elementos de inicio de sesión (o permiso de Automatización denegado)." } }
        }
    }

    func openLoginSettings() {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let s = v.majorVersion >= 13 ? "x-apple.systempreferences:com.apple.LoginItems-Settings.extension" : "x-apple.systempreferences:com.apple.preferences.users"
        if let u = URL(string: s) { NSWorkspace.shared.open(u) }
    }

    func track(procs: [ProcInfo]) {
        var next: [Int32: Int] = [:]
        for p in procs where p.cpu > 95 { next[p.id] = (hot[p.id] ?? 0) + 1 }
        hot = next
        stuck = procs.filter { $0.zombie || (hot[$0.id] ?? 0) >= 10 }
    }

    var recommendations: [String] {
        var r: [String] = []
        if totalGB > 0 && freeGB / totalGB < 0.15 { r.append("Menos del 15 % libre: libera espacio para evitar ralentizaciones del SSD.") }
        if selectedBytes == 0 && !items.isEmpty { r.append("Hay \(ByteCountFormatter.string(fromByteCount: items.reduce(0) { $0 + $1.bytes }, countStyle: .file)) en cachés y registros revisables.") }
        if startup.count > 8 { r.append("\(startup.count) agentes de inicio: revisa los que no necesites.") }
        if !stuck.isEmpty { r.append("\(stuck.count) procesos bloqueados o saturados detectados.") }
        if r.isEmpty { r.append("Sin recomendaciones: el sistema está en buen estado.") }
        return r
    }
}
