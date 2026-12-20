import Foundation
import IOKit

// Acceso a AppleSMC (lectura de ventiladores/temperaturas; escritura solo con privilegios de administrador).
typealias SMCBytes = (UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,
                      UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8,UInt8)

struct SMCVersion { var major: UInt8 = 0; var minor: UInt8 = 0; var build: UInt8 = 0; var reserved: UInt8 = 0; var release: UInt16 = 0 }
struct SMCPLimitData { var version: UInt16 = 0; var length: UInt16 = 0; var cpuPLimit: UInt32 = 0; var gpuPLimit: UInt32 = 0; var memPLimit: UInt32 = 0 }
struct SMCKeyInfoData { var dataSize: UInt32 = 0; var dataType: UInt32 = 0; var dataAttributes: UInt8 = 0 }
struct SMCParamStruct {
    var key: UInt32 = 0
    var vers = SMCVersion()
    var pLimitData = SMCPLimitData()
    var keyInfo = SMCKeyInfoData()
    var padding: UInt16 = 0
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: SMCBytes = (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0)
}

struct FanInfo: Identifiable, Equatable {
    let id: Int
    var actual: Double
    var min: Double
    var max: Double
    var target: Double
}

func fourCC(_ s: String) -> UInt32 {
    var r: UInt32 = 0
    for c in s.utf8.prefix(4) { r = (r << 8) | UInt32(c) }
    return r
}
func fourCCString(_ v: UInt32) -> String {
    let b: [UInt8] = [UInt8((v >> 24) & 0xff), UInt8((v >> 16) & 0xff), UInt8((v >> 8) & 0xff), UInt8(v & 0xff)]
    return String(bytes: b, encoding: .ascii) ?? ""
}

final class SMC {
    private var conn: io_connect_t = 0
    private var fanCountCache: Int?

    init?() {
        guard MemoryLayout<SMCParamStruct>.stride == 80 else { return nil }
        let svc = IOServiceGetMatchingService(0, IOServiceMatching("AppleSMC"))
        guard svc != 0 else { return nil }
        defer { IOObjectRelease(svc) }
        guard IOServiceOpen(svc, mach_task_self_, 0, &conn) == kIOReturnSuccess else { return nil }
    }
    deinit { if conn != 0 { IOServiceClose(conn) } }

    private func call(_ input: inout SMCParamStruct) -> SMCParamStruct? {
        var output = SMCParamStruct()
        var outSize = MemoryLayout<SMCParamStruct>.stride
        let r = IOConnectCallStructMethod(conn, 2, &input, MemoryLayout<SMCParamStruct>.stride, &output, &outSize)
        guard r == kIOReturnSuccess, output.result == 0 else { return nil }
        return output
    }

    func keyInfo(_ key: String) -> (size: UInt32, type: String)? {
        var inp = SMCParamStruct()
        inp.key = fourCC(key); inp.data8 = 9
        guard let out = call(&inp) else { return nil }
        return (out.keyInfo.dataSize, fourCCString(out.keyInfo.dataType))
    }

    func readBytes(_ key: String) -> (type: String, bytes: [UInt8])? {
        guard let info = keyInfo(key), info.size > 0, info.size <= 32 else { return nil }
        var inp = SMCParamStruct()
        inp.key = fourCC(key); inp.data8 = 5; inp.keyInfo.dataSize = info.size
        guard let out = call(&inp) else { return nil }
        let arr: [UInt8] = withUnsafeBytes(of: out.bytes) { Array($0.prefix(Int(info.size))) }
        return (info.type, arr)
    }

    func readValue(_ key: String) -> Double? {
        guard let (type, b) = readBytes(key), !b.isEmpty else { return nil }
        switch type {
        case "fpe2": return b.count >= 2 ? Double((Int(b[0]) << 8 | Int(b[1])) >> 2) : nil
        case "flt ":
            guard b.count >= 4 else { return nil }
            var f: Float = 0
            withUnsafeMutableBytes(of: &f) { $0.copyBytes(from: b.prefix(4)) }
            return Double(f)
        case "sp78": return b.count >= 2 ? Double(Int8(bitPattern: b[0])) + Double(b[1]) / 256.0 : nil
        case "ui8 ": return Double(b[0])
        case "ui16": return b.count >= 2 ? Double(Int(b[0]) << 8 | Int(b[1])) : nil
        case "ui32": return b.count >= 4 ? Double(Int(b[0]) << 24 | Int(b[1]) << 16 | Int(b[2]) << 8 | Int(b[3])) : nil
        default: return nil
        }
    }

    func write(_ key: String, bytes: [UInt8]) -> Bool {
        guard let info = keyInfo(key), Int(info.size) == bytes.count, bytes.count <= 32 else { return false }
        var inp = SMCParamStruct()
        inp.key = fourCC(key); inp.data8 = 6; inp.keyInfo.dataSize = info.size
        withUnsafeMutableBytes(of: &inp.bytes) { p in for (i, b) in bytes.enumerated() { p[i] = b } }
        return call(&inp) != nil
    }

    func writeValue(_ key: String, _ v: Double) -> Bool {
        guard let info = keyInfo(key) else { return false }
        switch info.type {
        case "fpe2":
            let raw = UInt16(max(0, min(16383, v)) * 4)
            return write(key, bytes: [UInt8(raw >> 8), UInt8(raw & 0xff)])
        case "flt ":
            var f = Float(v); var arr = [UInt8](repeating: 0, count: 4)
            withUnsafeBytes(of: &f) { for i in 0..<4 { arr[i] = $0[i] } }
            return write(key, bytes: arr)
        case "ui8 ": return write(key, bytes: [UInt8(max(0, min(255, v)))])
        case "ui16":
            let raw = UInt16(max(0, min(65535, v)))
            return write(key, bytes: [UInt8(raw >> 8), UInt8(raw & 0xff)])
        default: return false
        }
    }

    // MARK: Ventiladores
    func fanCount() -> Int {
        if let c = fanCountCache { return c }
        let c = Int(readValue("FNum") ?? 0)
        fanCountCache = c
        return c
    }

    func readFans() -> [FanInfo] {
        (0..<fanCount()).compactMap { i in
            guard let act = readValue("F\(i)Ac") else { return nil }
            return FanInfo(id: i, actual: act, min: readValue("F\(i)Mn") ?? 0,
                           max: readValue("F\(i)Mx") ?? 0, target: readValue("F\(i)Tg") ?? 0)
        }
    }

    func readTemps() -> (cpu: Double?, gpu: Double?, battery: Double?) {
        func best(_ keys: [String]) -> Double? {
            keys.compactMap { readValue($0) }.filter { $0 > 5 && $0 < 125 }.max()
        }
        return (best(["TC0P", "TC0D", "TC0E", "TC0F", "TCXC", "TC1C"]),
                best(["TG0P", "TG0D", "TGDD", "TG1D"]),
                best(["TB0T", "TB1T"]))
    }

    /// Requiere root. Fija el objetivo de RPM de un ventilador, siempre dentro de [min, max] del fabricante.
    @discardableResult
    func setFan(index i: Int, rpm: Double) -> Bool {
        guard let mn = readValue("F\(i)Mn"), let mx = readValue("F\(i)Mx"), mx > mn else { return false }
        let target = Swift.max(mn, Swift.min(mx, rpm))
        let cur = UInt16(readValue("FS! ") ?? 0)
        _ = write("FS! ", bytes: [UInt8((cur | UInt16(1 << i)) >> 8), UInt8((cur | UInt16(1 << i)) & 0xff)])
        _ = writeValue("F\(i)Md", 1)
        return writeValue("F\(i)Tg", target)
    }

    /// Devuelve el control a macOS (protección térmica original).
    func releaseFans() {
        _ = write("FS! ", bytes: [0, 0])
        for i in 0..<fanCount() { _ = writeValue("F\(i)Md", 0) }
    }
}
