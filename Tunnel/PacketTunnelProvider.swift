import Foundation
import NetworkExtension
import Tun2SocksKit

final class PacketTunnelProvider: NEPacketTunnelProvider {
    private let socksPort: UInt16 = 2080
    private var socksServer: Socks5Server?
    private var diagServer: DiagServer?

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        Guard.antiDebug()
        DiagLog.shared.log("startTunnel")
        if let proto = protocolConfiguration as? NETunnelProviderProtocol,
           let dict = proto.providerConfiguration?["config"] as? [String: Any] {
            GLOBAL_CONFIG = ToolConfig.fromDictionary(dict)
            DiagLog.shared.log("config loaded heal=\(GLOBAL_CONFIG.healEnabled) train=\(GLOBAL_CONFIG.trainEnabled) useDiamond=\(GLOBAL_CONFIG.useDiamond) march=\(GLOBAL_CONFIG.marchSpeedEnabled)")
        }
        if let c2s = SprotoParser.load(bundle: Bundle.main, name: "game_proto_c2s.spb") {
            DiagLog.shared.log("c2s schema types=\(c2s.types.count) protocols=\(c2s.protocols.count)")
            if let pr = c2s.protoByName("req_barrack_train_soldier") {
                let fs = (pr.request?.fields ?? []).map { "\($0.name):\($0.type)@\($0.tag)" }.joined(separator: ",")
                DiagLog.shared.log("proto \(pr.name)=\(pr.number) req=\(pr.request?.name ?? "-") [\(fs)]")
                if let reqTy = pr.request {
                    let body = SprotoCodec.encode(reqTy, ["soldier_id": Int64(11000), "soldier_num": Int64(200), "immediate": false])
                    let back = SprotoCodec.decode(reqTy, body, 0)
                    DiagLog.shared.log("codec req len=\(body.count) back=\(back)")
                } else {
                    DiagLog.shared.log("codec req skipped: request type nil")
                }
                if let respTy = pr.response {
                    let r2 = SprotoCodec.encode(respTy, ["code": Int64(0), "barrack": ["bid": Int64(321)]])
                    let back2 = SprotoCodec.decode(respTy, r2, 0)
                    DiagLog.shared.log("codec resp len=\(r2.count) back=\(back2)")
                } else {
                    DiagLog.shared.log("codec resp skipped: response type nil")
                }
            } else {
                DiagLog.shared.log("codec req skipped: proto not found")
            }
        } else {
            DiagLog.shared.log("c2s schema load failed")
        }
        if let s2c = SprotoParser.load(bundle: Bundle.main, name: "game_proto_s2c.spb") {
            DiagLog.shared.log("s2c schema types=\(s2c.types.count) protocols=\(s2c.protocols.count)")
        } else {
            DiagLog.shared.log("s2c schema load failed")
        }
        let ds = DiagServer()
        ds.start()
        diagServer = ds
        do {
            let srv = Socks5Server(port: socksPort)
            try srv.start()
            socksServer = srv
            DiagLog.shared.log("socks5 server started port=\(socksPort)")
        } catch {
            DiagLog.shared.log("socks5 start error: \(error)")
            completionHandler(error)
            return
        }

        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        let ipv4 = NEIPv4Settings(addresses: ["198.18.0.1"], subnetMasks: ["255.255.0.0"])
        ipv4.includedRoutes = [NEIPv4Route.default()]
        ipv4.excludedRoutes = [
            NEIPv4Route(destinationAddress: "127.0.0.0", subnetMask: "255.0.0.0"),
            NEIPv4Route(destinationAddress: "10.0.0.0", subnetMask: "255.0.0.0"),
            NEIPv4Route(destinationAddress: "172.16.0.0", subnetMask: "255.240.0.0"),
            NEIPv4Route(destinationAddress: "192.168.0.0", subnetMask: "255.255.0.0"),
            NEIPv4Route(destinationAddress: "169.254.0.0", subnetMask: "255.255.0.0"),
            NEIPv4Route(destinationAddress: "223.5.5.5", subnetMask: "255.255.255.255"),
            NEIPv4Route(destinationAddress: "223.6.6.6", subnetMask: "255.255.255.255"),
            NEIPv4Route(destinationAddress: "119.29.29.29", subnetMask: "255.255.255.255")
        ]
        settings.ipv4Settings = ipv4
        settings.dnsSettings = NEDNSSettings(servers: ["223.5.5.5", "119.29.29.29"])
        settings.mtu = 9000

        setTunnelNetworkSettings(settings) { error in
            if let error = error {
                DiagLog.shared.log("setTunnelNetworkSettings error: \(error)")
                completionHandler(error)
                return
            }
            DiagLog.shared.log("network settings applied")
            let yaml = """
            tunnel:
              mtu: 9000
              ipv4: 198.18.0.1
            socks5:
              port: 2080
              address: '::1'
              udp: 'udp'
            misc:
              task-stack-size: 24576
              tcp-buffer-size: 4096
              max-session-count: 768
              connect-timeout: 5000
              read-write-timeout: 60000
              log-file: stderr
              log-level: error
              limit-nofile: 65535
            """
            Socks5Tunnel.run(withConfig: .string(content: yaml)) { code in
                DiagLog.shared.log("tun2socks exited code=\(code)")
            }
            DiagLog.shared.log("tun2socks run started")
            completionHandler(nil)
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        DiagLog.shared.log("stopTunnel reason=\(reason.rawValue)")
        Socks5Tunnel.quit()
        socksServer?.stop()
        socksServer = nil
        completionHandler()
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        DiagLog.shared.log("handleAppMessage len=\(messageData.count)")
        if let dict = try? JSONSerialization.jsonObject(with: messageData) as? [String: Any] {
            if (dict["cmd"] as? String) == "log" {
                completionHandler?(Data(DiagLog.shared.dump().utf8))
                return
            }
            GLOBAL_CONFIG = ToolConfig.fromDictionary(dict)
            DiagLog.shared.log("config updated heal=\(GLOBAL_CONFIG.healEnabled) train=\(GLOBAL_CONFIG.trainEnabled) march=\(GLOBAL_CONFIG.marchSpeedEnabled)")
        }
        completionHandler?(Data("ok".utf8))
    }
}
