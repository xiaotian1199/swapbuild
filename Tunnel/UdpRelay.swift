import Foundation
import Darwin

final class UdpRelay {
    private var fd: Int32 = -1
    private var running = false
    private var port: UInt16 = 0
    private let queue = DispatchQueue(label: "heal.udp")
    private var hasClient = false
    private var clientAddr = sockaddr_in6()
    private var clientLen: socklen_t = 0

    func start() -> UInt16? {
        fd = socket(AF_INET6, SOCK_DGRAM, 0)
        if fd < 0 { return nil }
        var zero: Int32 = 0
        setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &zero, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in6()
        addr.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        addr.sin6_family = sa_family_t(AF_INET6)
        addr.sin6_port = 0
        addr.sin6_addr = in6addr_any
        let r = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in6>.size))
            }
        }
        if r != 0 { close(fd); fd = -1; return nil }
        var len = socklen_t(MemoryLayout<sockaddr_in6>.size)
        _ = withUnsafeMutablePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
        }
        port = UInt16(bigEndian: addr.sin6_port)
        running = true
        queue.async { [weak self] in self?.loop() }
        return port
    }

    func stop() {
        running = false
        let f = fd
        fd = -1
        if f >= 0 { close(f) }
    }

    private func loop() {
        var buf = [UInt8](repeating: 0, count: 65535)
        while running {
            var from = sockaddr_in6()
            var flen = socklen_t(MemoryLayout<sockaddr_in6>.size)
            let n = withUnsafeMutablePointer(to: &from) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    recvfrom(fd, &buf, buf.count, 0, $0, &flen)
                }
            }
            if n <= 0 { if !running { break }; continue }
            if n >= 10 && buf[0] == 0 && buf[1] == 0 && buf[2] == 0
                && (buf[3] == 1 || buf[3] == 3 || buf[3] == 4) {
                if handleRequest(buf, n, from, flen) { continue }
            }
            handleResponse(buf, n, from)
        }
    }

    private func handleRequest(_ buf: [UInt8], _ n: Int, _ from: sockaddr_in6, _ flen: socklen_t) -> Bool {
        var off = 4
        var dst = sockaddr_in6()
        dst.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        dst.sin6_family = sa_family_t(AF_INET6)
        let atyp = buf[3]
        if atyp == 1 {
            if n < 4 + 4 + 2 { return false }
            var a = in6_addr()
            withUnsafeMutableBytes(of: &a) { m in
                for i in 0..<10 { m[i] = 0 }
                m[10] = 0xff; m[11] = 0xff
                for i in 0..<4 { m[12 + i] = buf[off + i] }
            }
            dst.sin6_addr = a
            dst.sin6_port = UInt16(bigEndian: (UInt16(buf[off + 4]) << 8) | UInt16(buf[off + 5]))
            off += 6
        } else if atyp == 4 {
            if n < 4 + 16 + 2 { return false }
            withUnsafeMutableBytes(of: &dst.sin6_addr) { m in m.copyBytes(from: buf[off..<(off + 16)]) }
            dst.sin6_port = UInt16(bigEndian: (UInt16(buf[off + 16]) << 8) | UInt16(buf[off + 17]))
            off += 18
        } else if atyp == 3 {
            if n < 5 { return false }
            let dl = Int(buf[4])
            if n < 5 + dl + 2 { return false }
            let dom = String(bytes: buf[5..<(5 + dl)], encoding: .utf8) ?? ""
            let p = (UInt16(buf[5 + dl]) << 8) | UInt16(buf[5 + dl + 1])
            off = 5 + dl + 2
            if !resolve(dom, p, &dst) { return false }
        } else {
            return false
        }
        clientAddr = from
        clientLen = flen
        hasClient = true
        let payload = Array(buf[off..<n])
        _ = withUnsafePointer(to: &dst) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(fd, payload, payload.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in6>.size))
            }
        }
        return true
    }

    private func resolve(_ host: String, _ port: UInt16, _ dst: inout sockaddr_in6) -> Bool {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_DGRAM
        var res: UnsafeMutablePointer<addrinfo>? = nil
        let r = getaddrinfo(host, String(port), &hints, &res)
        if r != 0 || res == nil { return false }
        defer { freeaddrinfo(res) }
        var cur = res
        while let c = cur {
            let ai = c.pointee
            if ai.ai_family == AF_INET {
                let sa = ai.ai_addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                var a = in6_addr()
                withUnsafeMutableBytes(of: &a) { m in
                    for i in 0..<10 { m[i] = 0 }
                    m[10] = 0xff; m[11] = 0xff
                    withUnsafeBytes(of: sa.sin_addr) { sb in
                        for i in 0..<4 { m[12 + i] = sb[i] }
                    }
                }
                dst.sin6_addr = a
                dst.sin6_port = sa.sin_port
                return true
            } else if ai.ai_family == AF_INET6 {
                let sa = ai.ai_addr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee }
                dst.sin6_addr = sa.sin6_addr
                dst.sin6_port = sa.sin6_port
                return true
            }
            cur = ai.ai_next
        }
        return false
    }

    private func handleResponse(_ buf: [UInt8], _ n: Int, _ from: sockaddr_in6) {
        if !hasClient || n <= 0 { return }
        let bytes = withUnsafeBytes(of: from.sin6_addr) { Array($0) }
        var isV4 = true
        for i in 0..<10 { if bytes[i] != 0 { isV4 = false } }
        if bytes[10] != 0xff || bytes[11] != 0xff { isV4 = false }
        var header: [UInt8]
        if isV4 {
            header = [0, 0, 0, 1] + Array(bytes[12..<16])
        } else {
            header = [0, 0, 0, 4] + bytes
        }
        let p = UInt16(bigEndian: from.sin6_port)
        header.append(UInt8(p >> 8))
        header.append(UInt8(p & 0xff))
        let packet = header + Array(buf[0..<n])
        var ca = clientAddr
        _ = withUnsafePointer(to: &ca) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(fd, packet, packet.count, 0, $0, clientLen)
            }
        }
    }
}
