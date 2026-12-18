import Foundation

final class DiagLog {
    static let shared = DiagLog()
    private let lock = NSLock()
    private var lines: [String] = []
    private let io = DispatchQueue(label: "heal.diag.io")
    private let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()
    private var fileURL: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return dir.appendingPathComponent("heal_tunnel.log")
    }

    private init() {
        if let s = try? String(contentsOf: fileURL, encoding: .utf8) {
            let old = s.split(separator: "\n").map(String.init)
            lines = old.count > 3000 ? Array(old.suffix(3000)) : old
        }
    }

    func log(_ s: String) {
        let line = fmt.string(from: Date()) + " " + s
        lock.lock()
        lines.append(line)
        if lines.count > 3000 { lines.removeFirst(lines.count - 3000) }
        lock.unlock()
        io.async { [weak self] in self?.append(line) }
    }

    private func append(_ line: String) {
        guard let data = (line + "\n").data(using: .utf8) else { return }
        let url = fileURL
        if let fh = try? FileHandle(forWritingTo: url) {
            defer { try? fh.close() }
            _ = try? fh.seekToEnd()
            try? fh.write(contentsOf: data)
        } else {
            try? data.write(to: url, options: .atomic)
        }
    }

    func dump() -> String {
        lock.lock()
        defer { lock.unlock() }
        return lines.joined(separator: "\n")
    }
}
