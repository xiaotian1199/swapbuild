import Foundation
import UIKit
import Darwin
import NetworkExtension
import Network

final class TunnelManager {
    static let shared = TunnelManager()
    static var providerBundleId: String { (Bundle.main.bundleIdentifier ?? "com.xiaotian.heal.tool") + ".tunnel" }
    private var manager: NETunnelProviderManager?

    func start(completion: @escaping (Result<Void, Error>) -> Void) {
        NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, error in
            if let error = error { completion(.failure(error)); return }
            let m = managers?.first ?? NETunnelProviderManager()
            let proto = (m.protocolConfiguration as? NETunnelProviderProtocol) ?? NETunnelProviderProtocol()
            proto.providerBundleIdentifier = TunnelManager.providerBundleId
            proto.serverAddress = "127.0.0.1"
            proto.providerConfiguration = ["config": ToolConfig.fromDefaults().toDictionary()]
            if #available(iOS 15.0, *) {
                proto.includeAllNetworks = true
            }
            m.protocolConfiguration = proto
            m.localizedDescription = "小天助手"
            m.isEnabled = true
            m.saveToPreferences { err in
                if let err = err { completion(.failure(err)); return }
                m.loadFromPreferences { err2 in
                    if let err2 = err2 { completion(.failure(err2)); return }
                    do {
                        try m.connection.startVPNTunnel()
                        self?.manager = m
                        completion(.success(()))
                        self?.openGameWhenConnected(0)
                    } catch { completion(.failure(error)) }
                }
            }
        }
    }

    private func openGameWhenConnected(_ tries: Int) {
        NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, _ in
            let st = (managers?.first?.connection as? NETunnelProviderSession)?.status
            if st == .connected {
                self?.openGame()
            } else if tries < 60 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    self?.openGameWhenConnected(tries + 1)
                }
            } else {
                UserDefaults.standard.set("VPN 未连接，未拉起游戏", forKey: "openGameStatus")
            }
        }
    }

    func openGame() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            _ = dlopen("/System/Library/PrivateFrameworks/MobileCoreServices.framework/MobileCoreServices", RTLD_NOW)
            _ = dlopen("/System/Library/PrivateFrameworks/MobileInstallation.framework/MobileInstallation", RTLD_NOW)
            _ = dlopen("/System/Library/PrivateFrameworks/FrontBoardServices.framework/FrontBoardServices", RTLD_NOW)
            func setStatus(_ s: String) { UserDefaults.standard.set(s, forKey: "openGameStatus") }
            UIApplication.shared.isIdleTimerDisabled = false
            guard let wsClass = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type else {
                setStatus("没有 LSApplicationWorkspace 类")
                return
            }
            let ws = wsClass.perform(NSSelectorFromString("defaultWorkspace")).takeUnretainedValue() as AnyObject
            var allBids: [String] = []
            var target: String?
            func check(_ bid: String, _ name: String) {
                if target != nil { return }
                let lb = bid.lowercased()
                if name.contains("无尽冬日") || name.contains("Whiteout") || name.contains("Frozen") || lb.contains("gof") || lb.contains("wjdr") || lb.contains("whiteout") || lb.contains("frozen") {
                    target = bid
                }
            }
            for selName in ["allInstalledApplications", "allApplications"] {
                let sel = NSSelectorFromString(selName)
                if ws.responds(to: sel), let apps = ws.perform(sel)?.takeUnretainedValue() as? [AnyObject] {
                    for app in apps {
                        let name = (app.perform(NSSelectorFromString("localizedName"))?.takeUnretainedValue() as? String) ?? ""
                        let bid = (app.perform(NSSelectorFromString("bundleIdentifier"))?.takeUnretainedValue() as? String) ?? ""
                        if !bid.isEmpty { allBids.append(bid) }
                        check(bid, name)
                    }
                }
                if !allBids.isEmpty { break }
            }
            if allBids.isEmpty {
                let dflt = UnsafeMutableRawPointer(bitPattern: -2)
                if let sym = dlsym(dflt, "MobileInstallationLookup") {
                    typealias Hit = @convention(c) (UnsafeRawPointer?) -> UnsafeMutableRawPointer?
                    let f = unsafeBitCast(sym, to: Hit.self)
                    if let dictPtr = f(nil) {
                        let dict = Unmanaged<NSDictionary>.fromOpaque(dictPtr).takeRetainedValue()
                        for (k, _) in dict {
                            if let bid = k as? String { allBids.append(bid); check(bid, "") }
                        }
                    }
                }
            }
            let openSel = NSSelectorFromString("openApplicationWithBundleID:")
            if let bid = target, ws.responds(to: openSel) {
                ws.perform(openSel, with: bid)
                setStatus("已请求打开游戏")
                return
            }
            var tried: [String] = []
            if ws.responds(to: openSel) {
                for cand in ["com.centurygame.whiteoutsurvival", "com.centurygame.wos", "com.centurygame.wjdr", "com.centurygame.whitedeer", "com.centurygame.frozen", "com.centurygame.whiteout", "com.wjdr.game", "com.gof.china"] {
                    tried.append(cand)
                    ws.perform(openSel, with: cand)
                }
            }
            var schemes = ["whiteoutsurvival://", "wos://", "wjdr://", "whitedeer://", "frozen://"]
            if allBids.isEmpty {
                for s in schemes {
                    if let u = URL(string: s) { UIApplication.shared.open(u, options: [:], completionHandler: nil) }
                }
            }
            setStatus("没找到游戏")
        }
    }

    func stop(completion: @escaping () -> Void) {
        NETunnelProviderManager.loadAllFromPreferences { managers, _ in
            if let managers = managers {
                for m in managers { m.connection.stopVPNTunnel() }
            }
            completion()
        }
    }

    func queryStatus(completion: @escaping (String) -> Void) {
        NETunnelProviderManager.loadAllFromPreferences { managers, _ in
            guard let m = managers?.first else { completion("未连接"); return }
            let s: String
            switch m.connection.status {
            case .invalid: s = "无效"
            case .disconnected: s = "未连接"
            case .connecting: s = "连接中…"
            case .connected: s = "已连接"
            case .reasserting: s = "重连中…"
            case .disconnecting: s = "断开中…"
            @unknown default: s = "未知"
            }
            completion(s)
        }
    }

    func fetchLog(completion: @escaping (String) -> Void) {
        NETunnelProviderManager.loadAllFromPreferences { managers, _ in
            guard let m = managers?.first, let session = m.connection as? NETunnelProviderSession else {
                self.fetchLogViaSocket(prefix: "无VPN配置", completion: completion)
                return
            }
            self.manager = m
            let payload = (try? JSONSerialization.data(withJSONObject: ["cmd": "log"])) ?? Data()
            DispatchQueue.main.async {
                do {
                    try session.sendProviderMessage(payload) { resp in
                        if let d = resp {
                            let s = String(data: d, encoding: .utf8) ?? ""
                            completion(s.isEmpty ? "（日志为空）" : s)
                        } else {
                            self.fetchLogViaSocket(prefix: "provider消息无响应", completion: completion)
                        }
                    }
                } catch {
                    self.fetchLogViaSocket(prefix: "provider消息异常:\(error.localizedDescription)", completion: completion)
                }
            }
        }
    }

    private func fetchLogViaSocket(prefix: String, completion: @escaping (String) -> Void) {
        let q = DispatchQueue(label: "heal.log.read")
        var done = false
        let conn = NWConnection(host: NWEndpoint.Host("::1"),
                                port: NWEndpoint.Port(rawValue: 2081)!, using: .tcp)
        var buf = Data()
        func finish(_ s: String) {
            if done { return }
            done = true
            conn.cancel()
            completion("[" + prefix + "] " + s)
        }
        q.asyncAfter(deadline: .now() + 4) { finish("（诊断端口超时）") }
        conn.stateUpdateHandler = { st in
            switch st {
            case .ready:
                func read() {
                    conn.receive(minimumIncompleteLength: 1, maximumLength: 65535) { d, _, complete, err in
                        if let d = d { buf.append(d) }
                        if complete || err != nil {
                            let s = String(data: buf, encoding: .utf8) ?? ""
                            finish(s.isEmpty ? "（日志为空）" : s)
                        } else {
                            read()
                        }
                    }
                }
                read()
            case .failed(let e):
                finish("（诊断端口不可达：\(e.localizedDescription)）")
            case .waiting(let e):
                finish("（诊断端口等待：\(e.localizedDescription)）")
            default:
                break
            }
        }
        conn.start(queue: q)
    }

    func pushConfig() {
        let send: (NETunnelProviderManager) -> Void = { m in
            guard let session = m.connection as? NETunnelProviderSession else { return }
            let cfg = ToolConfig.fromDefaults().toDictionary()
            if let data = try? JSONSerialization.data(withJSONObject: cfg) {
                try? session.sendProviderMessage(data, responseHandler: nil)
            }
        }
        if let m = manager {
            send(m)
            return
        }
        NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, _ in
            if let m = managers?.first {
                self?.manager = m
                send(m)
            }
        }
    }
}
