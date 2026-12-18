import Foundation
import Darwin
import MachO

enum Guard {
    private static var lastCheck: Double = 0

    static func antiDebug() {
        let bid = Bundle.main.bundleIdentifier ?? ""
        if !(bid.hasPrefix("com.xiaotian.heal.tool") || bid.hasPrefix("com.xiaotian.heal.login")) { exit(0) }
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        let ok = mib.withUnsafeMutableBufferPointer { p in
            sysctl(p.baseAddress, 3, &info, &size, nil, 0)
        }
        if ok == 0 && (info.kp_proc.p_flag & P_TRACED) != 0 {
            exit(0)
        }
        // 注入库检测（Frida / Substrate / Substitute / Cycript）
        let n = _dyld_image_count()
        for i in 0..<n {
            if let name = _dyld_get_image_name(i) {
                let s = String(cString: name).lowercased()
                if s.contains("frida") || s.contains("substrate") || s.contains("substitute") || s.contains("cycript") || s.contains("libhooker") {
                    exit(0)
                }
            }
        }
        // 环境变量线索
        for key in ["DYLD_INSERT_LIBRARIES", "FRIDA_AGENT_PATH"] {
            if ProcessInfo.processInfo.environment[key] != nil { exit(0) }
        }
    }

    static func periodic() {
        let now = Date().timeIntervalSince1970
        if now - lastCheck >= 2.0 {
            lastCheck = now
            antiDebug()
        }
    }
}
