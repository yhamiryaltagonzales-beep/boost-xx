import Foundation
import Combine
import AppKit

final class MusicAnalysis: ObservableObject {
    static let exts: Set<String> = ["mp3", "wav", "flac", "aiff", "aif", "m4a", "aac", "ogg", "alac", "wma"]
    @Published var folder: URL?
    @Published var scanning = false
    @Published var fileCount = 0
    @Published var totalBytes: Int64 = 0
    @Published var byExt: [(String, Int, Int64)] = []
    @Published var dupGroups = 0
    @Published var dupBytes: Int64 = 0
    @Published var isInternal: Bool?
    @Published var readMBs: Double?
    @Published var testing = false
    @Published var notes: [String] = []
    // Supervisión de análisis en curso
    @Published var supervising = false
    @Published var samples = 0
    @Published var cpuAvg = 0.0, cpuPeak = 0.0, ramPeak = 0.0, readPeak = 0.0, readAvg = 0.0
    @Published var seconds = 0.0
    private var sumCPU = 0.0, sumRead = 0.0
    private var files: [URL] = []

    func choose() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.prompt = "Analizar carpeta"
        if p.runModal() == .OK, let u = p.url { folder = u; scan() }
    }

    func scan() {
        guard let root = folder else { return }
        scanning = true; readMBs = nil; notes = []
        DispatchQueue.global(qos: .utility).async {
            var found: [URL] = []; var total: Int64 = 0
            var ext: [String: (Int, Int64)] = [:]; var seen: [String: [Int64]] = [:]
            let keys: [URLResourceKey] = [.fileSizeKey, .isRegularFileKey]
            if let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) {
                for case let u as URL in e {
                    let x = u.pathExtension.lowercased()
                    guard MusicAnalysis.exts.contains(x), let v = try? u.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
                    let sz = Int64(v.fileSize ?? 0)
                    found.append(u); total += sz
                    let c = ext[x] ?? (0, 0); ext[x] = (c.0 + 1, c.1 + sz)
                    seen[u.lastPathComponent.lowercased() + "|\(sz)", default: []].append(sz)
                }
            }
            let dups = seen.values.filter { $0.count > 1 }
            let dupB = dups.reduce(Int64(0)) { $0 + $1.dropFirst().reduce(0, +) }
            let internal = (try? root.resourceValues(forKeys: [.volumeIsInternalKey]))?.volumeIsInternal
            DispatchQueue.main.async {
                self.files = found; self.fileCount = found.count; self.totalBytes = total
                self.byExt = ext.map { ($0.key.uppercased(), $0.value.0, $0.value.1) }.sorted { $0.2 > $1.2 }
                self.dupGroups = dups.count; self.dupBytes = dupB; self.isInternal = internal; self.scanning = false
                self.buildNotes()
            }
        }
    }

    func readTest() {
        guard !files.isEmpty else { return }
        testing = true
        let sample = Array(files.shuffled().prefix(40))
        DispatchQueue.global(qos: .userInitiated).async {
            var bytes = 0, t = 0.0
            for f in sample where bytes < 300_000_000 {
                guard let h = try? FileHandle(forReadingFrom: f) else { continue }
                _ = fcntl(h.fileDescriptor, F_NOCACHE, 1)   // evita medir la caché de RAM
                let s = DispatchTime.now().uptimeNanoseconds
                while let d = try? h.read(upToCount: 4 << 20), !d.isEmpty { bytes += d.count }
                t += Double(DispatchTime.now().uptimeNanoseconds - s) / 1e9
                try? h.close()
            }
            let mbs = t > 0 ? Double(bytes) / 1e6 / t : 0
            DispatchQueue.main.async { self.readMBs = mbs; self.testing = false; self.buildNotes() }
        }
    }

    private func buildNotes() {
        var n: [String] = []
        let cores = ProcessInfo.processInfo.activeProcessorCount
        if let i = isInternal { n.append(i ? "La biblioteca está en un disco interno." : "La biblioteca está en un disco externo: el bus USB/Thunderbolt puede limitar el análisis.") }
        if let r = readMBs {
            let secs = Double(totalBytes) / 1e6 / Swift.max(r, 1)
            n.append(String(format: "Lectura medida: %.0f MB/s. Leer toda la biblioteca llevaría como mínimo ≈ %.0f min.", r, secs / 60))
            if r < 100 { n.append("Almacenamiento lento (<100 MB/s): será el cuello de botella del análisis, no la CPU.") }
            else if r < 300 { n.append("Rendimiento de disco moderado: el análisis en paralelo puede saturar el disco.") }
            else { n.append("Disco rápido: el cuello de botella probable será la CPU.") }
        }
        if dupGroups > 0 { n.append("\(dupGroups) grupos de archivos con mismo nombre y tamaño (≈ \(ByteCountFormatter.string(fromByteCount: dupBytes, countStyle: .file))): evitar importarlos dos veces ahorra análisis. BOOST XX no los toca.") }
        n.append("Tu equipo tiene \(cores) hilos. Rekordbox/Serato deciden su propio paralelismo; revisa sus ajustes de análisis simultáneo según estas mediciones.")
        notes = n
    }

    func toggleSupervision() {
        supervising.toggle()
        if supervising { samples = 0; cpuAvg = 0; cpuPeak = 0; ramPeak = 0; readPeak = 0; readAvg = 0; seconds = 0; sumCPU = 0; sumRead = 0 }
    }

    func sample(monitor: SystemMonitor, interval: Double) {
        guard supervising else { return }
        samples += 1; seconds += interval
        sumCPU += monitor.cpu; sumRead += monitor.diskReadMBs
        cpuAvg = sumCPU / Double(samples); readAvg = sumRead / Double(samples)
        cpuPeak = Swift.max(cpuPeak, monitor.cpu); ramPeak = Swift.max(ramPeak, monitor.ramUsedGB); readPeak = Swift.max(readPeak, monitor.diskReadMBs)
    }
}
