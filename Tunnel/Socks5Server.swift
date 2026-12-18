import Foundation
import Network
import Darwin

final class Socks5Server {
    private let port: UInt16
    private let queue = DispatchQueue(label: "heal.socks5")
    private var listener: NWListener?
    private var gameProxies: [GameProxy] = []

    init(port: UInt16) { self.port = port }

    func start() throws {
        let params = NWParameters.tcp
        let l = try NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!)
        l.stateUpdateHandler = { state in
            DiagLog.shared.log("socks5 listener state=\(state)")
        }
        l.newConnectionHandler = { [weak self] conn in
            self?.handle(conn)
        }
        l.start(queue: queue)
        listener = l
        DiagLog.shared.log("socks5 listen port=\(port)")
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(_ client: NWConnection) {
        DiagLog.shared.log("socks5 accept")
        client.start(queue: queue)
        readExact(client, 2) { [weak self] data in
            guard let self = self, let d = data, d.count == 2, d[0] == 5 else { client.cancel(); return }
            let n = Int(d[1])
            self.readExact(client, n) { methods in
                guard let m = methods, m.contains(0) else { client.cancel(); return }
                client.send(content: Data([5, 0]), completion: .contentProcessed { _ in })
                self.readExact(client, 4) { head in
                    guard let h = head, h.count == 4, h[0] == 5 else { client.cancel(); return }
                    let cmd = h[1]
                    let atyp = h[3]
                    self.readAddress(client, atyp: atyp) { host in
                        guard let host = host else { client.cancel(); return }
                        self.readExact(client, 2) { pb in
                            guard let pb = pb, pb.count == 2 else { client.cancel(); return }
                            let p = Int(pb[0]) << 8 | Int(pb[1])
                            DiagLog.shared.log("socks5 req cmd=\(cmd) host=\(host) port=\(p)")
                            if cmd == 1 {
                                self.connectUpstream(client: client, host: host, port: p)
                            } else if cmd == 3 {
                                self.udpAssociate(client)
                            } else {
                                client.send(content: Data([5, 7, 0, 1, 0, 0, 0, 0, 0, 0]),
                                            completion: .contentProcessed { _ in client.cancel() })
                            }
                        }
                    }
                }
            }
        }
    }

    private func udpAssociate(_ client: NWConnection) {
        let relay = UdpRelay()
        guard let port = relay.start() else {
            client.send(content: Data([5, 1, 0, 1, 0, 0, 0, 0, 0, 0]),
                        completion: .contentProcessed { _ in client.cancel() })
            return
        }
        DiagLog.shared.log("udp associate port=\(port)")
        var reply: [UInt8] = [5, 0, 0, 4]
        var loop = in6addr_loopback
        withUnsafeBytes(of: &loop) { reply += Array($0) }
        reply.append(UInt8(port >> 8))
        reply.append(UInt8(port & 0xff))
        client.send(content: Data(reply), completion: .contentProcessed { _ in
            func waitClose() {
                client.receive(minimumIncompleteLength: 1, maximumLength: 16) { _, _, isComplete, err in
                    if isComplete || err != nil {
                        relay.stop()
                    } else {
                        waitClose()
                    }
                }
            }
            waitClose()
        })
    }

    private func readExact(_ conn: NWConnection, _ n: Int, _ completion: @escaping (Data?) -> Void) {
        readInto(conn, Data(), n, completion)
    }

    private func readInto(_ conn: NWConnection, _ acc: Data, _ n: Int, _ completion: @escaping (Data?) -> Void) {
        if acc.count >= n {
            completion(Data(acc.prefix(n)))
            return
        }
        conn.receive(minimumIncompleteLength: 1, maximumLength: n - acc.count) { [weak self] data, _, isComplete, error in
            guard let self = self else { completion(nil); return }
            var a = acc
            if let d = data { a.append(d) }
            if a.count >= n {
                completion(Data(a.prefix(n)))
                return
            }
            if isComplete || error != nil {
                completion(nil)
                return
            }
            self.readInto(conn, a, n, completion)
        }
    }

    private func readAddress(_ conn: NWConnection, atyp: UInt8, _ completion: @escaping (String?) -> Void) {
        switch atyp {
        case 1:
            readExact(conn, 4) { d in
                guard let d = d, d.count == 4 else { completion(nil); return }
                completion("\(d[0]).\(d[1]).\(d[2]).\(d[3])")
            }
        case 3:
            readExact(conn, 1) { l in
                guard let l = l, l.count == 1 else { completion(nil); return }
                self.readExact(conn, Int(l[0])) { d in
                    guard let d = d else { completion(nil); return }
                    completion(String(data: d, encoding: .utf8))
                }
            }
        case 4:
            readExact(conn, 16) { d in
                guard let d = d, d.count == 16 else { completion(nil); return }
                var out = [UInt8](repeating: 0, count: 64)
                let r = d.withUnsafeBytes { inet_ntop(AF_INET6, $0.baseAddress, &out, socklen_t(out.count)) }
                completion(r != nil ? String(cString: out) : nil)
            }
        default:
            completion(nil)
        }
    }

    private func connectUpstream(client: NWConnection, host: String, port: Int) {
        guard let nport = UInt16(exactly: port) else {
            client.cancel()
            return
        }
        let up = NWConnection(host: NWEndpoint.Host(host),
                              port: NWEndpoint.Port(rawValue: nport)!,
                              using: .tcp)
        var finished = false
        let timer = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            if !finished {
                finished = true
                up.cancel()
                client.cancel()
            }
        }
        queue.asyncAfter(deadline: .now() + 10, execute: timer)
        up.stateUpdateHandler = { [weak self] state in
            guard let self = self else { return }
            switch state {
            case .ready:
                if finished { return }
                finished = true
                timer.cancel()
                DiagLog.shared.log("upstream ready \(host):\(port)")
                client.send(content: Data([5, 0, 0, 1, 0, 0, 0, 0, 0, 0]),
                            completion: .contentProcessed { _ in
                    if port == 30101, let c2s = GameSchemaStore.c2s, let s2c = GameSchemaStore.s2c {
                        DiagLog.shared.log("game connection detected \(host):\(port)")
                        let gp = GameProxy(client: client, upstream: up, c2s: c2s, s2c: s2c)
                        self.gameProxies.append(gp)
                        gp.start()
                    } else {
                        self.relay(client, up)
                    }
                })
            case .failed, .waiting, .cancelled:
                if !finished {
                    finished = true
                    timer.cancel()
                    DiagLog.shared.log("upstream fail state=\(state) \(host):\(port)")
                    client.send(content: Data([5, 5, 0, 1, 0, 0, 0, 0, 0, 0]),
                                completion: .contentProcessed { _ in client.cancel() })
                }
            default:
                break
            }
        }
        up.start(queue: queue)
    }

    private func relay(_ a: NWConnection, _ b: NWConnection) {
        pump(a, b)
        pump(b, a)
    }

    private func pump(_ from: NWConnection, _ to: NWConnection) {
        from.receive(minimumIncompleteLength: 1, maximumLength: 65535) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if let d = data, !d.isEmpty {
                to.send(content: d, completion: .contentProcessed { err in
                    if err != nil {
                        from.cancel()
                        to.cancel()
                    }
                })
            }
            if isComplete || error != nil {
                from.cancel()
                to.cancel()
                return
            }
            self.pump(from, to)
        }
    }
}
