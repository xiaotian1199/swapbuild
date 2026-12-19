import Foundation
import Network

final class GameBarrack {
    var bid = 0
    var soldierId: Int64 = 0
    var num: Int64 = 0
    var finishTs: Int64 = 0
    var needClaim = false
    var lastSpeed: Double = 0
}

final class GameProxy {
    private let client: NWConnection
    private let upstream: NWConnection
    private let c2s: SprotoSchema
    private let s2c: SprotoSchema
    private let pkgC2s: SprotoType?
    private let pkgS2c: SprotoType?
    private let q = DispatchQueue(label: "heal.game")
    private var c2sBuf: [UInt8] = []
    private var s2cBuf: [UInt8] = []
    private var xorKey: [UInt8] = []
    private var rc4C2s: RC4State?
    private var rc4S2c: RC4State?
    private var cryptMethod = 0
    private var timer: DispatchSourceTimer?
    private var closed = false
    private var logBudget = 60
    private var nextSession = 1000000000
    private var pending: [Int: String] = [:]
    private var wounded: [Int64: Int64] = [:]
    private var healFinish: Int64 = 0
    private var healQid: Int64 = 0
    private var healHelpAsked = false
    private var lastAskHelpAt: Double = 0
    private var lastHealSpeedAt: Double = 0
    private var healSpeedBlockedUntil: Double = 0
    private var healTimerScheduled = false
    private var lastQLogQid: Int64 = -1
    private var lastQLogHelp: Int64 = -1
    private var lastClientSyncAt: Double = 0
    private var barracks: [Int: GameBarrack] = [:]
    private var inventory: [Int64: Int64] = [:]
    private var invKnown = false
    private var roster: [Int: Int64] = [1: 11000, 2: 21000, 3: 31000]
    private var lastHealAt: Double = 0
    private var lastTrainAt: Double = 0
    private var lastSpeedAt: Double = 0
    private var lastClaimAt: Double = 0
    private var trainAwaiting: [Int: Double] = [:]
    private var nextTrainType = 1
    private let speedDur: [Int64: Int64] = [200301: 60, 200302: 300, 200303: 3600, 200305: 28800]
    private var gameInitSeen = false
    private var lastInjectAt: Double = 0
    private var loginReady = false
    private var clientSessions: [Int: String] = [:]
    private var pendingItems: [Int: [[Int64]]] = [:]
    private var pendingSpeedBid: [Int: Int] = [:]
    private var pendingAt: [Int: Double] = [:]
    private var speedBlockedUntil: [Int: Double] = [:]
    private var trainBlockedUntil: [Int: Double] = [:]
    private var pendingTrainType: [Int: Int] = [:]
    private var selfUid: Int64 = 0
    private var marchEnd: [Int64: Int64] = [:]
    private var marchOwner: [Int64: Int64] = [:]
    private var marchSped: Set<Int64> = []
    private var marchSpeedBlockedUntil: [Int64: Double] = [:]
    private var pendingMarch: [Int: Int64] = [:]
    private var pendingBuyMarch: [Int: Int64] = [:]
    private var pendingBuyCount: [Int: Int] = [:]
    private var buyInFlight = false
    private var lastBuyAt: Double = 0
    private var buyFallbackOne = false
    private var marchNextAllowedAt: [Int64: Double] = [:]
    private var marchAttemptAt: [Int64: Double] = [:]
    private var marchServerGap: Double = 0.18
    private var homeKid: Int64 = 0
    private var cityKid: Int64 = 0
    private var lastMoveCmd = 0
    private var pendingMoveCity: ToolConfig? = nil
    private var pendingMoveAt: Double = 0
    private var capitalPoint: (Int64, Int64)? = nil
    private var flagPoints: [String: (Int64, Int64)] = [:]
    private var marchEndpoint: [Int64: (Int64, Int64)] = [:]
    private var swapNoHead = false
    private var swapDefenseAt: Double = 0
    private var swapWatchAt: Double = 0
    private var swapLastSpeed: [Int64: Double] = [:]
    private var swapTargetMissLogged: Double = 0
    private var recentNames: [Int: String] = [:]
    private var recentAt: [Int: Double] = [:]
    private var marchLastSpeed: [Int64: Double] = [:]
    private var marchFreqStreak: [Int64: Int] = [:]
    private var marchNoUidLogged = false
    private var marchSendLogAt: Double = 0

    init(client: NWConnection, upstream: NWConnection, c2s: SprotoSchema, s2c: SprotoSchema) {
        self.client = client
        self.upstream = upstream
        self.c2s = c2s
        self.s2c = s2c
        self.pkgC2s = c2s.type("package")
        self.pkgS2c = s2c.type("package")
    }

    func start() {
        DiagLog.shared.log("game proxy start")
        let t = DispatchSource.makeTimerSource(queue: q)
        t.schedule(deadline: .now() + 0.02, repeating: 0.02)
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
        readLoop(client, fromClient: true)
        readLoop(upstream, fromClient: false)
    }

    private func readLoop(_ conn: NWConnection, fromClient: Bool) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65535) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if let d = data, !d.isEmpty {
                self.q.async {
                    if fromClient { self.c2sBuf.append(contentsOf: d) } else { self.s2cBuf.append(contentsOf: d) }
                    self.process(fromClient: fromClient)
                }
            }
            if isComplete || error != nil {
                self.q.async { self.close() }
                return
            }
            self.readLoop(conn, fromClient: fromClient)
        }
    }

    private func close() {
        if closed { return }
        closed = true
        timer?.cancel()
        timer = nil
        client.cancel()
        upstream.cancel()
        DiagLog.shared.log("game proxy closed")
    }

    private func process(fromClient: Bool) {
        while true {
            var buf = fromClient ? c2sBuf : s2cBuf
            if buf.count < 2 { break }
            let len = (Int(buf[0]) << 8) | Int(buf[1])
            if len < 0 || len > 4 * 1024 * 1024 || buf.count < 2 + len { break }
            let frame = Array(buf[2..<(2 + len)])
            let rest = Array(buf[(2 + len)...])
            if fromClient { c2sBuf = rest } else { s2cBuf = rest }
            var useFrame = frame
            if fromClient, let nf = rewriteLoginAuth(frame) { useFrame = nf }
            let len2 = useFrame.count
            var raw: [UInt8] = [UInt8((len2 >> 8) & 0xff), UInt8(len2 & 0xff)]
            raw += useFrame
            let dst = fromClient ? upstream : client
            dst.send(content: Data(raw), completion: .contentProcessed { _ in })
            handleFrame(frame, fromClient: fromClient)
        }
    }

    private func rewriteLoginAuth(_ frame: [UInt8]) -> [UInt8]? {
        guard GLOBAL_CONFIG.switchEnabled, let saved = TokenStore.load(), let pkgTy = pkgC2s else { return nil }
        let unpacked = SprotoFrame.unpack(frame)
        let pkg = SprotoCodec.decodeMsg(pkgTy, unpacked, 0)
        let type = Int(SprotoCodec.toInt(pkg.map["type"] ?? Int64(0)))
        let session = SprotoCodec.toInt(pkg.map["session"] ?? Int64(0))
        let ud = (pkg.map["ud"] as? [String: Any]) ?? [:]
        let method = Int(SprotoCodec.toInt(ud["crypt_method"] ?? Int64(0)))
        if method != 0 { return nil }
        guard let proto = c2s.protoByNumber(type), proto.name == "loginauth", let rt = proto.request else { return nil }
        let body = pkg.end < unpacked.count ? Array(unpacked[pkg.end...]) : []
        var fields = body.isEmpty ? [String: Any]() : SprotoCodec.decode(rt, body, 0)
        // 仅替换 account / sdkToken，其余（ts、sign、device 等）用本次实时请求的
        if let a = saved["account"] { fields["account"] = a }
        if let tk = saved["sdkToken"] { fields["sdkToken"] = tk }
        let newBody = SprotoCodec.encode(rt, fields)
        var pmap: [String: Any] = ["type": Int64(proto.number), "session": session]
        var msg = SprotoCodec.encode(pkgTy, pmap)
        msg += newBody
        let packed = SprotoFrame.pack(msg)
        DiagLog.shared.log("loginauth rewritten account=\(SprotoCodec.toInt(fields["account"] ?? Int64(0)))")
        return packed
    }

    private func handleFrame(_ frame: [UInt8], fromClient: Bool) {
        let schema = fromClient ? c2s : s2c
        guard let pt = fromClient ? pkgC2s : pkgS2c else { return }
        let unpacked = SprotoFrame.unpack(frame)
        let pkg = SprotoCodec.decodeMsg(pt, unpacked, 0)
        let type = Int(SprotoCodec.toInt(pkg.map["type"] ?? Int64(0)))
        let session = Int(SprotoCodec.toInt(pkg.map["session"] ?? Int64(0)))
        let ud = (pkg.map["ud"] as? [String: Any]) ?? [:]
        let method = Int(SprotoCodec.toInt(ud["crypt_method"] ?? Int64(0)))
        let body: [UInt8] = pkg.end < unpacked.count ? Array(unpacked[pkg.end...]) : []
        var plain = body
        if method == 1 {
            plain = SprotoFrame.xorCrypt(body, key: xorKey)
        } else if method == 2 {
            let cl = ud["crypt_length"] != nil ? Int(SprotoCodec.toInt(ud["crypt_length"]!)) : body.count
            if fromClient { plain = rc4C2s?.process(body, maxLen: cl) ?? body }
            else { plain = rc4S2c?.process(body, maxLen: cl) ?? body }
        }
        if fromClient {
            if let p = c2s.protoByNumber(type), let rt = p.request, !plain.isEmpty {
                let m = SprotoCodec.decode(rt, plain, 0)
                let line = "c2s \(p.name) s=\(session) method=\(method) \(prefix("\(m)", 300))"
                if p.name == "loginauth" {
                    if let d = try? JSONSerialization.data(withJSONObject: m), let js = String(data: d, encoding: .utf8) {
                        DiagLog.shared.log("c2s loginauth s=\(session) JSON:\(js)")
                    } else {
                        DiagLog.shared.log("c2s loginauth s=\(session) \(m)")
                    }
                } else if p.name.contains("hospital") || p.name.contains("barrack") || p.name.contains("queue") || p.name.contains("fort") || p.name.contains("watch") || p.name.contains("alliance_building") || p.name.contains("capital") {
                    DiagLog.shared.log(line)
                } else {
                    budgetLog(line)
                }
                if session > 0 && session < 1000000000 && clientSessions.count < 2048 {
                    clientSessions[session] = p.name
                }
                if p.name == "req_hospital_heal_soldier" {
                    let hx = frame.prefix(90).map { String(format: "%02x", $0) }.joined()
                    DiagLog.shared.log("c2s raw hex=\(hx)")
                }
            } else {
                budgetLog("c2s type=\(type) s=\(session) len=\(plain.count)")
            }
            return
        }
        if type == 0 {
            if let pname = pending.removeValue(forKey: session), let p = c2s.protoByName(pname), let rt = p.response {
                let rm = plain.isEmpty ? [String: Any]() : SprotoCodec.decode(rt, plain, 0)
                let pbid = pendingSpeedBid.removeValue(forKey: session)
                if pname == "req_barrack_speed_up" || pname == "req_hospital_speed_up" {
                    let code = SprotoCodec.toInt(rm["code"] ?? Int64(-1))
                    if code == 0 {
                        if let its = pendingItems.removeValue(forKey: session) {
                            for it in its {
                                let id = it[0]; let c = it[1]
                                let cur = inventory[id] ?? 0
                                inventory[id] = max(0, cur - c)
                            }
                        }
                    } else {
                        pendingItems.removeValue(forKey: session)
                        if let b = pbid { speedBlockedUntil[b] = Date().timeIntervalSince1970 + 300 }
                        if pname == "req_hospital_speed_up" {
                            healSpeedBlockedUntil = Date().timeIntervalSince1970 + 300
                            DiagLog.shared.log("hospital speed_up refused code=\(code), pause 5min")
                        }
                    }
                }
                onResponse(pname, rm, session)
                if pname != "req_barrack_speed_up" { tick() }
            } else if session >= 1000000000 {
                var extra = ""
                if let nm = recentNames[session], let rp = c2s.protoByName(nm), let rt = rp.response {
                    let rm = plain.isEmpty ? [String: Any]() : SprotoCodec.decode(rt, plain, 0)
                    extra = " \(nm) \(prefix("\(rm)", 140))"
                }
                DiagLog.shared.log("resp unmatched s=\(session) type=\(type) len=\(plain.count)\(extra)")
            } else if let nm = clientSessions.removeValue(forKey: session) {
                if nm.contains("hospital") || nm.contains("barrack") || nm.contains("queue") || nm == "loginauth" || nm == "req_world_march",
                   let rp = c2s.protoByName(nm), let rt = rp.response {
                    let rm = plain.isEmpty ? [String: Any]() : SprotoCodec.decode(rt, plain, 0)
                    DiagLog.shared.log("client-resp \(nm) s=\(session) \(prefix("\(rm)", 260))")
                    if nm == "loginauth" {
                        let u = SprotoCodec.toInt(rm["uid"] ?? Int64(0))
                        if u > 0 { selfUid = u }
                    }
                    if nm == "req_world_march", let mi = rm["march_info"] as? [String: Any] {
                        let mid = SprotoCodec.toInt(mi["id"] ?? Int64(0))
                        updateMarch(mi, ownerF: selfUid)
                        if mid > 0 { marchOwner[mid] = selfUid }
                        DiagLog.shared.log("own march from 5701 resp id=\(mid) self=\(selfUid)")
                        tick()
                    }
                }
            }
            return
        }
        var p = s2c.protoByNumber(type)
        if p == nil { p = c2s.protoByNumber(type) }
        if let p = p {
            var m: [String: Any] = [:]
            if let rt = p.request, !plain.isEmpty { m = SprotoCodec.decode(rt, plain, 0) }
            if let k = m["secret_key"] as? [UInt8], !k.isEmpty {
                xorKey = k
                rc4C2s = RC4State(key: k)
                rc4S2c = RC4State(key: k)
                DiagLog.shared.log("game key installed len=\(k.count)")
            }
            if let cm = m["crypt_method"] { cryptMethod = Int(SprotoCodec.toInt(cm)) }
            if p.name == "notify_game_init" { gameInitSeen = true }
            budgetLog("s2c \(p.name) s=\(session) \(prefix("\(m)", 160))")
            onNotify(p.name, m)
            tick()
        } else {
            budgetLog("s2c unknown type=\(type) len=\(plain.count)")
        }
    }

    private func parseWounds(_ obj: Any?) -> [Int64: Int64] {
        var out: [Int64: Int64] = [:]
        func item(_ d: [String: Any]) {
            var k = SprotoCodec.toInt(d["k"] ?? Int64(0))
            if k <= 0 { k = SprotoCodec.toInt(d["id"] ?? Int64(0)) }
            var v = SprotoCodec.toInt(d["v"] ?? Int64(0))
            if v <= 0 { v = SprotoCodec.toInt(d["count"] ?? Int64(0)) }
            if k > 0 && v > 0 { out[k] = v }
        }
        if let arr = obj as? [Any] {
            for x in arr { if let d = x as? [String: Any] { item(d) } }
        } else if let map = obj as? [String: Any] {
            var handled = false
            for (_, v) in map {
                if let d = v as? [String: Any], d["k"] != nil || d["id"] != nil { handled = true; break }
            }
            if handled {
                for (_, v) in map { if let d = v as? [String: Any] { item(d) } }
            } else {
                for (k, v) in map {
                    if let id = Int64(k), id > 0 {
                        let c = SprotoCodec.toInt(v)
                        if c > 0 { out[id] = c }
                    }
                }
            }
        }
        return out
    }

    private func parseQueue(_ obj: Any?) {
        var list: [[String: Any]] = []
        if let arr = obj as? [Any] {
            for x in arr { if let d = x as? [String: Any] { list.append(d) } }
        } else if let dict = obj as? [String: Any] {
            for (_, v) in dict { if let d = v as? [String: Any] { list.append(d) } }
        }
        for d in list {
            let qid = SprotoCodec.toInt(d["qid"] ?? Int64(0))
            if qid <= 0 { continue }
            let base = d["base"] as? [String: Any] ?? [:]
            let qtype = SprotoCodec.toInt(base["qtype"] ?? Int64(0))
            if qtype != 6 && (healQid <= 0 || qid != healQid) { continue }
            healQid = qid
            let hid = SprotoCodec.toInt(d["help_id"] ?? Int64(0))
            healHelpAsked = hid > 0
            if qid != lastQLogQid || hid != lastQLogHelp {
                lastQLogQid = qid
                lastQLogHelp = hid
                DiagLog.shared.log("heal queue qid=\(qid) qtype=\(qtype) help_id=\(hid)")
            }
        }
    }

    private func parseMapObj(_ d: [String: Any]) {
        guard let pt = d["point"] as? [String: Any] else { return }
        let px = SprotoCodec.toInt(pt["x"] ?? Int64(0))
        let py = SprotoCodec.toInt(pt["y"] ?? Int64(0))
        if px <= 0 || py <= 0 { return }
        if d["map_capital"] != nil { capitalPoint = (px, py) }
        if let fl = d["map_alliance_flag"] as? [String: Any] {
            let ab = (fl["abbr"] as? String) ?? ""
            if !ab.isEmpty { flagPoints[ab] = (px, py) }
        }
    }

    private func swapHeadSet(_ c: ToolConfig) -> Set<Int64> {
        var out = Set<Int64>()
        for tok in c.swapHeads.split(whereSeparator: { ",，;； \n\t".contains($0) }) {
            if let v = Int64(String(tok)) { out.insert(v) }
        }
        return out
    }

    private func swapTargetPoint(_ c: ToolConfig) -> (Int64, Int64)? {
        if c.swapTargetType == 0 {
            if c.swapX > 0 && c.swapY > 0 { return (Int64(c.swapX), Int64(c.swapY)) }
            return nil
        } else if c.swapTargetType == 1 {
            return capitalPoint
        } else if c.swapTargetType == 2 {
            if c.swapX > 0 && c.swapY > 0 { return (Int64(c.swapX), Int64(c.swapY)) }
            let ab = c.swapFlagAbbr.trimmingCharacters(in: .whitespacesAndNewlines)
            if !ab.isEmpty, let pt = flagPoints[ab] { return pt }
            return nil
        }
        return nil
    }

    private func evaluateDefense(_ marches: Any?, captain: Int64) {
        let now = Date().timeIntervalSince1970
        var owners = Set<Int64>()
        if let arr = marches as? [Any] {
            for x in arr {
                if let d = x as? [String: Any] {
                    let o = SprotoCodec.toInt(d["owner"] ?? Int64(0))
                    if o > 0 { owners.insert(o) }
                }
            }
        }
        if captain > 0 { owners.insert(captain) }
        let heads = swapHeadSet(GLOBAL_CONFIG)
        if heads.isEmpty {
            swapNoHead = false
            swapDefenseAt = now
            DiagLog.shared.log("swap defense owners=\(owners.count) headsEmpty=true")
            return
        }
        let found = !owners.isDisjoint(with: heads)
        swapNoHead = !found
        swapDefenseAt = now
        DiagLog.shared.log("swap defense owners=\(owners.map { String($0) }.joined(separator: ",")) headsFound=\(found)")
    }

    private func handleFortDefenses(_ m: [String: Any]) {
        let cap = SprotoCodec.toInt(m["captain"] ?? Int64(0))
        evaluateDefense(m["marches"], captain: cap)
    }

    private func swapTick(now: Double, _ c: ToolConfig) {
        guard let tp = swapTargetPoint(c) else {
            if now - swapTargetMissLogged >= 10 {
                swapTargetMissLogged = now
                DiagLog.shared.log("swap target not resolved type=\(c.swapTargetType) x=\(c.swapX) y=\(c.swapY) abbr=\(c.swapFlagAbbr) capitalKnown=\(capitalPoint != nil) flags=\(flagPoints.count)")
            }
            return
        }
        if now - swapWatchAt >= 1.2 {
            swapWatchAt = now
            let pt: [String: Any] = ["x": tp.0, "y": tp.1]
            let kid = cityKid > 0 ? cityKid : homeKid
            var sentOne = false
            if c.swapTargetType == 2 {
                if let s = sendRequest("req_world_alliance_building_watch", ["point": pt, "full_data": true]) {
                    recentNames[s] = "req_world_alliance_building_watch"
                    sentOne = true
                    DiagLog.shared.log("swap building_watch send point=\(tp.0),\(tp.1)")
                }
            } else {
                if let s = sendRequest("req_world_fort_info", ["point": pt, "kid": kid]) {
                    recentNames[s] = "req_world_fort_info"
                    sentOne = true
                    DiagLog.shared.log("swap fort_info send point=\(tp.0),\(tp.1) kid=\(kid)")
                }
            }
            if sentOne {
                lastInjectAt = 0
                _ = sendRequest("watch_world_fort_defenses", ["point": pt])
            } else if now - swapTargetMissLogged >= 5 {
                swapTargetMissLogged = now
                DiagLog.shared.log("swap query send skipped pending=\(pending.count) ready=\(loginReady) init=\(gameInitSeen)")
            }
        }
        if swapDefenseAt > 0, now - swapDefenseAt <= 6, swapNoHead {
            for (mid, end) in marchEnd {
                if end <= Int64(now) { continue }
                if (marchOwner[mid] ?? 0) != selfUid { continue }
                guard let ep = marchEndpoint[mid], ep.0 == tp.0, ep.1 == tp.1 else { continue }
                let gap = max(0.05, Double(c.marchSpeedIntervalMs) / 1000.0, marchServerGap)
                if let ls = swapLastSpeed[mid], now - ls < gap { continue }
                if sendRequest("req_world_march_speedup", ["id": mid, "itemid": Int64(301901), "owner": selfUid]) != nil {
                    swapLastSpeed[mid] = now
                    DiagLog.shared.log("swap speed 301901 id=\(mid)")
                }
            }
        } else if swapDefenseAt == 0, now - swapTargetMissLogged >= 5 {
            swapTargetMissLogged = now
            DiagLog.shared.log("swap waiting for defense data point=\(tp.0),\(tp.1)")
        }
    }

    private func mergeWounds(_ obj: Any?) {
        guard let arr = obj as? [Any] else { return }
        for x in arr {
            if let d = x as? [String: Any] {
                var k = SprotoCodec.toInt(d["k"] ?? Int64(0))
                if k <= 0 { k = SprotoCodec.toInt(d["id"] ?? Int64(0)) }
                var v = SprotoCodec.toInt(d["v"] ?? Int64(0))
                if v <= 0 { v = SprotoCodec.toInt(d["count"] ?? Int64(0)) }
                if k > 0 {
                    if v > 0 { wounded[k] = v } else { wounded.removeValue(forKey: k) }
                }
            }
        }
        DiagLog.shared.log("mergeWounds total=\(wounded.values.reduce(0, +)) types=\(wounded.count)")
    }

    private func onNotify(_ name: String, _ m: [String: Any]) {
        let now = Date().timeIntervalSince1970
        if name.contains("fort") || name.contains("watch") || name.contains("alliance_building") {
            DiagLog.shared.log("s2c \(name) \(prefix("\(m)", 300))")
        }
        if name == "notify_base_info", let k = m["kid"] {
            let v = SprotoCodec.toInt(k)
            if v > 0 { homeKid = v }
        }
        if name.hasPrefix("notify_world_"), let k = m["kid"] {
            let v = SprotoCodec.toInt(k)
            if v > 0 { cityKid = v }
        }
        if name == "notify_world_player_jump_info", let jk = m["jump_kid"] {
            let v = SprotoCodec.toInt(jk)
            if v > 0 { cityKid = v }
        }
        switch name {
        case "notify_barrack_init", "notify_hospital_init", "notify_soldier_init", "notify_backpack_init":
            if !loginReady {
                loginReady = true
                DiagLog.shared.log("game login data ready (\(name))")
            }
        default:
            break
        }
        switch name {
        case "notify_hospital_init", "notify_hospital_wound_soldiers":
            if m["wound_soldiers"] != nil {
                wounded = parseWounds(m["wound_soldiers"])
                if !wounded.isEmpty { DiagLog.shared.log("wounded total=\(wounded.values.reduce(0, +))") }
            }
            if name == "notify_hospital_init", let hd = m["heal_data"] as? [String: Any] {
                healFinish = SprotoCodec.toInt(hd["finish_ts"] ?? Int64(0))
            }
        case "notify_hospital_heal_finish", "notify_hospital_cancel_heal":
            healFinish = 0
            healQid = 0
            healHelpAsked = false
        case "notify_queue_info", "notify_queue_update":
            parseQueue(m["queue_map"])
        case "notify_queue_cancel":
            if let q = m["qid"] {
                let qid = SprotoCodec.toInt(q)
                if qid <= 0 || qid == healQid {
                    healQid = 0
                    healHelpAsked = false
                }
            }
        case "notify_hospital_heal_speed_up":
            if let fts = m["finish_ts"] { healFinish = SprotoCodec.toInt(fts) }
        case "notify_barrack_init":
            if let arr = m["data"] as? [Any] {
                for x in arr { if let d = x as? [String: Any] { updateBarrack(d) } }
            }
        case "notify_barrack_speed_up":
            let bid = Int(SprotoCodec.toInt(m["bid"] ?? Int64(0)))
            if bid > 0, let b = barracks[bid] {
                if let fts = m["finish_ts"] { b.finishTs = SprotoCodec.toInt(fts) }
            }
        case "notify_barrack_train_finish":
            let bid = Int(SprotoCodec.toInt(m["bid"] ?? Int64(0)))
            if bid > 0 {
                let b = getBarrack(bid)
                let autoRecruit: Bool
                if let bb = m["auto_recruit"] as? Bool { autoRecruit = bb }
                else { autoRecruit = SprotoCodec.toInt(m["auto_recruit"] ?? Int64(0)) != 0 }
                b.finishTs = 0
                b.needClaim = !autoRecruit
                trainAwaiting.removeAll()
                if !autoRecruit { lastClaimAt = 0 }
                DiagLog.shared.log("barrack finish bid=\(bid) auto=\(autoRecruit)")
            }
        case "notify_soldier_init":
            if let arr = m["soldier"] as? [Any] {
                for x in arr {
                    if let d = x as? [String: Any] {
                        let id = SprotoCodec.toInt(d["id"] ?? Int64(0))
                        if id > 0 { noteRoster(id) }
                    }
                }
            }
        case "notify_backpack_init":
            inventory.removeAll()
            if let arr = m["data"] as? [Any] {
                for x in arr {
                    if let d = x as? [String: Any] {
                        let id = SprotoCodec.toInt(d["id"] ?? Int64(0))
                        if id > 0 { inventory[id] = SprotoCodec.toInt(d["count"] ?? Int64(0)) }
                    }
                }
            }
            invKnown = true
            DiagLog.shared.log("backpack init items=\(inventory.count) 200301=\(inventory[200301] ?? -1) 301901=\(inventory[301901] ?? 0)")
        case "notify_backpack_update":
            let typ = (m["type"] as? String) ?? ""
            if let arr = m["data"] as? [Any] {
                for x in arr {
                    if let d = x as? [String: Any] {
                        let id = SprotoCodec.toInt(d["id"] ?? Int64(0))
                        let c = SprotoCodec.toInt(d["count"] ?? Int64(0))
                        if id > 0 {
                            let cur = inventory[id] ?? 0
                            if typ == "del" { inventory[id] = max(0, cur - c) }
                            else if typ == "add" { inventory[id] = cur + c }
                            if id == 301901 {
                                DiagLog.shared.log("item301901 update typ=\(typ) delta=\(c) now=\(inventory[id] ?? 0)")
                            }
                        }
                    }
                }
            }
        case "notify_world_player_init":
            if let mi = m["march_info"] as? [String: Any] {
                let mid = SprotoCodec.toInt(mi["id"] ?? Int64(0))
                updateMarch(mi, ownerF: selfUid)
                if mid > 0 && selfUid > 0 { marchOwner[mid] = selfUid }
            }
        case "notify_world_marchs":
            if let arr = m["datalist"] as? [Any] {
                marchEnd.removeAll()
                marchOwner.removeAll()
                marchSped.removeAll()
                for x in arr { if let d = x as? [String: Any] { updateMarch(d) } }
            }
            if let arr = m["dellist"] as? [Any] {
                for x in arr {
                    if let d = x as? [String: Any] {
                        let id = SprotoCodec.toInt(d["id"] ?? Int64(0))
                        if id > 0 {
                            marchEnd.removeValue(forKey: id)
                            marchOwner.removeValue(forKey: id)
                            marchSped.remove(id)
                        }
                    }
                }
            }
        case "notify_world_march_add":
            if let d = m["march"] as? [String: Any] { updateMarch(d) }
        case "notify_world_march_update":
            if let d = m["change"] as? [String: Any] {
                updateMarch(d,
                            idF: SprotoCodec.toInt(m["id"] ?? Int64(0)),
                            ownerF: SprotoCodec.toInt(m["owner"] ?? Int64(0)))
            }
        case "notify_world_march_del":
            let id = SprotoCodec.toInt(m["id"] ?? Int64(0))
            if id > 0 {
                marchEnd.removeValue(forKey: id)
                marchOwner.removeValue(forKey: id)
                marchSped.remove(id)
            }
        case "notify_world_mapobjs":
            if let arr = m["datalist"] as? [Any] {
                for x in arr { if let d = x as? [String: Any] { parseMapObj(d) } }
            }
        case "notify_world_mapobj_add":
            if let d = m["obj"] as? [String: Any] { parseMapObj(d) }
        case "notify_world_mapobj_update":
            if let d = m["change"] as? [String: Any] { parseMapObj(d) }
        case "notify_world_fort_defenses":
            handleFortDefenses(m)
        case "notify_alliance_building_watch_all", "notify_alliance_building_watch_update":
            var ownersArr: [Any] = []
            if let arr = m["marches"] as? [Any] {
                for x in arr {
                    if let d = x as? [String: Any], let pi = d["playerinfo"] as? [String: Any], let uv = pi["uid"] {
                        ownersArr.append(["owner": uv])
                    }
                }
            }
            evaluateDefense(ownersArr, captain: 0)
        default:
            break
        }
    }

    private func updateMarch(_ d: [String: Any], idF: Int64 = 0, ownerF: Int64 = 0) {
        var id = SprotoCodec.toInt(d["id"] ?? idF)
        if id <= 0 { id = idF }
        if id <= 0 { return }
        if let o = d["owner"] {
            let ov = SprotoCodec.toInt(o)
            if ov > 0 { marchOwner[id] = ov }
        } else if ownerF > 0 {
            marchOwner[id] = ownerF
        }
        if let e = d["endtime"] {
            marchEnd[id] = SprotoCodec.toInt(e)
        }
        if let ep = d["endpoint"] as? [String: Any] {
            let ex = SprotoCodec.toInt(ep["x"] ?? Int64(0))
            let ey = SprotoCodec.toInt(ep["y"] ?? Int64(0))
            if ex > 0 || ey > 0 { marchEndpoint[id] = (ex, ey) }
        }
        DiagLog.shared.log("march track id=\(id) owner=\(marchOwner[id] ?? 0) end=\(marchEnd[id] ?? 0) self=\(selfUid)")
    }

    private func speedMarches() {
        let now = Date().timeIntervalSince1970
        let nowSec = Int64(now)
        if selfUid <= 0 {
            if !marchEnd.isEmpty && !marchNoUidLogged {
                marchNoUidLogged = true
                DiagLog.shared.log("march speed skipped: self uid unknown, marches=\(marchEnd.count)")
            }
            return
        }
        if !GLOBAL_CONFIG.marchSpeedEnabled { return }
        let gap = max(0.0, Double(GLOBAL_CONFIG.marchSpeedIntervalMs) / 1000.0)
        for (id, end) in marchEnd {
            if end <= nowSec {
                marchLastSpeed.removeValue(forKey: id)
                marchNextAllowedAt.removeValue(forKey: id)
                continue
            }
            let owner = marchOwner[id] ?? 0
            if owner != selfUid { continue }
            if let na = marchNextAllowedAt[id], now < na { continue }
            if let bl = marchSpeedBlockedUntil[id], now < bl { continue }
            let itemCount = inventory[301901] ?? 0
            if itemCount <= 0 {
                guard GLOBAL_CONFIG.marchSpeedUseDiamond else {
                    if now - marchSendLogAt >= 5 {
                        marchSendLogAt = now
                        DiagLog.shared.log("march skip: no item 301901 id=\(id) diamond=off")
                    }
                    continue
                }
                if buyInFlight || now - lastBuyAt < max(gap, 0.02) { continue }
                let batch = buyFallbackOne ? 1 : 5
                if let s = sendRequest("req_shop_quick_buy", ["id": Int64(301901), "count": Int64(batch), "use": false]) {
                    buyInFlight = true
                    lastBuyAt = now
                    pendingBuyMarch[s] = id
                    pendingBuyCount[s] = batch
                    marchNextAllowedAt[id] = now + gap
                    DiagLog.shared.log("march diamond buy id=\(id) item=301901 count=\(batch)")
                }
                continue
            }
            if sendRequest("req_world_march_speedup", ["id": id, "itemid": Int64(301901), "owner": owner]) != nil {
                inventory[301901] = max(0, itemCount - 1)
                marchAttemptAt[id] = now
                marchLastSpeed[id] = now
                marchNextAllowedAt[id] = now + max(gap, marchServerGap)
                DiagLog.shared.log("march speed 301901 id=\(id) owner=\(owner) leftItem=\(inventory[301901] ?? 0) serverGap=\(String(format: "%.3f", marchServerGap))")
            } else if now - marchSendLogAt >= 5 {
                marchSendLogAt = now
                DiagLog.shared.log("march speed send skipped id=\(id) owner=\(owner) self=\(selfUid) ready=\(loginReady) init=\(gameInitSeen) key=\(xorKey.isEmpty) pending=\(pending.count)")
            }
        }
    }

    private func performMoveCity(_ c: ToolConfig) -> Bool {
        let x = Int64(c.moveCityX), y = Int64(c.moveCityY)
        let kid = Int64(c.moveCityKid)
        if x <= 0 || y <= 0 {
            DiagLog.shared.log("movecity skip: invalid point \(x),\(y)")
            return true
        }
        var mode = c.moveCityMode
        if mode == 0 {
            if cityKid > 0 && kid == cityKid { mode = 1 }
            else if homeKid > 0 && kid == homeKid { mode = 2 }
            else if kid <= 0 { mode = 1 }
            else { mode = 3 }
        }
        let pt: [String: Any] = ["x": x, "y": y]
        if mode == 1 {
            guard sendRequest("req_world_move_city", ["point": pt]) != nil else { return false }
            DiagLog.shared.log("movecity send req_world_move_city point=\(x),\(y) cityKid=\(cityKid) homeKid=\(homeKid)")
        } else if mode == 2 {
            guard sendRequest("req_world_gohome_to_point", ["point": pt]) != nil else { return false }
            DiagLog.shared.log("movecity send req_world_gohome_to_point point=\(x),\(y) homeKid=\(homeKid)")
        } else {
            if kid <= 0 {
                DiagLog.shared.log("movecity skip: cross mode without kid")
                return true
            }
            guard sendRequest("req_world_wormhole_jumping_to_point", ["kid": kid, "point": pt]) != nil else { return false }
            DiagLog.shared.log("movecity send req_world_wormhole_jumping_to_point kid=\(kid) point=\(x),\(y)")
        }
        return true
    }

    private func onResponse(_ name: String, _ m: [String: Any], _ session: Int) {
        let code = SprotoCodec.toInt(m["code"] ?? Int64(-1))
        DiagLog.shared.log("resp \(name) code=\(code) \(prefix("\(m)", 140))")
        switch name {
        case "req_hospital_heal_soldier":
            if code == 0 { healHelpAsked = false }
            if m["wound_soldiers"] != nil { mergeWounds(m["wound_soldiers"]) }
            if let hd = m["heal_data"] as? [String: Any] { healFinish = SprotoCodec.toInt(hd["finish_ts"] ?? Int64(0)) }
        case "req_barrack_train_soldier":
            trainAwaiting.removeAll()
            let tt = pendingTrainType.removeValue(forKey: session) ?? 0
            if code == 0 {
                if let bd = m["barrack"] as? [String: Any] { _ = updateBarrack(bd) }
            } else {
                let now = Date().timeIntervalSince1970
                if tt > 0 {
                    if code == 2101 { trainBlockedUntil[tt] = now + 5.0 }
                    else { trainBlockedUntil[tt] = now + 0.3 }
                }
                if code == 2101 {
                    let bids = barracks.values.map { Int64($0.bid) }
                    if !bids.isEmpty && now - lastClaimAt >= 1.5 {
                        lastClaimAt = now
                        _ = sendRequest("req_barrack_recruit_soldier", ["arr_bid": bids])
                    }
                }
            }
        case "req_barrack_recruit_soldier":
            trainAwaiting.removeAll()
            if code == 0 { trainBlockedUntil.removeAll() }
            if let arr = m["map_result"] as? [Any] {
                for x in arr {
                    if let d = x as? [String: Any] {
                        let bid = Int(SprotoCodec.toInt(d["bid"] ?? Int64(0)))
                        if bid > 0 {
                            let rcode = SprotoCodec.toInt(d["code"] ?? Int64(0))
                            if rcode != 0 {
                                DiagLog.shared.log("recruit item bid=\(bid) code=\(rcode), retry soon")
                                lastClaimAt = 0
                                continue
                            }
                            let b = getBarrack(bid)
                            b.needClaim = false
                            b.finishTs = 0
                            let sid = SprotoCodec.toInt(d["soldier_id"] ?? Int64(0))
                            if sid > 0 { b.soldierId = sid; noteRoster(sid) }
                            let tt = typeOf(b.soldierId)
                            if tt > 0 { trainBlockedUntil.removeValue(forKey: tt) }
                        }
                    }
                }
            }
        case "req_barrack_speed_up":
            if code != 0 { DiagLog.shared.log("speed_up fail code=\(code)") }
        case "req_queue_ask_for_help":
            if code == 0 || code == 75 { healHelpAsked = true }
            else { lastAskHelpAt = Date().timeIntervalSince1970 }
        case "req_world_move_city", "req_world_gohome_to_point", "req_world_wormhole_jumping_to_point":
            DiagLog.shared.log("movecity resp \(name) code=\(code) \(prefix("\(m)", 140))")
        case "req_world_fort_info":
            if code == 0 {
                let cap = SprotoCodec.toInt(m["captain"] ?? Int64(0))
                evaluateDefense(m["marches"], captain: cap)
            } else {
                swapDefenseAt = 0
                DiagLog.shared.log("swap fort_info error code=\(code) (data unknown)")
            }
        case "req_world_alliance_building_detail":
            if code == 0 {
                var ownersArr: [Any] = []
                if let arr = m["marches"] as? [Any] {
                    for x in arr {
                        if let d = x as? [String: Any], let pi = d["playerinfo"] as? [String: Any] {
                            if let uv = pi["uid"] { ownersArr.append(["owner": uv]) }
                        }
                    }
                }
                evaluateDefense(ownersArr, captain: 0)
            } else {
                swapDefenseAt = 0
                DiagLog.shared.log("swap building_detail error code=\(code) (data unknown)")
            }
        case "req_world_march_speedup":
            if let mid = pendingMarch.removeValue(forKey: session) {
                let nowT = Date().timeIntervalSince1970
                let gap = max(0.02, Double(GLOBAL_CONFIG.marchSpeedIntervalMs) / 1000.0)
                if code == 0 {
                    marchFreqStreak.removeValue(forKey: mid)
                    marchServerGap = max(0.10, marchServerGap * 0.96)
                } else if code == 8671 {
                    inventory[301901] = (inventory[301901] ?? 0) + 1
                    marchServerGap = min(0.60, max(0.12, marchServerGap * 1.15))
                    let at = marchAttemptAt[mid] ?? nowT
                    let nextAt = at + max(gap, marchServerGap)
                    marchNextAllowedAt[mid] = max(nextAt, nowT + 0.03)
                    marchLastSpeed.removeValue(forKey: mid)
                    DiagLog.shared.log("march speedup 8671 id=\(mid) serverGap=\(String(format: "%.3f", marchServerGap))")
                } else if code == 2807 {
                    inventory[301901] = 0
                    marchLastSpeed.removeValue(forKey: mid)
                    marchNextAllowedAt[mid] = nowT + max(0.2, gap)
                    DiagLog.shared.log("march no item (2807) id=\(mid) diamond=\(GLOBAL_CONFIG.marchSpeedUseDiamond)")
                } else if code == 8675 {
                    inventory[301901] = (inventory[301901] ?? 0) + 1
                    marchEnd.removeValue(forKey: mid)
                    marchLastSpeed.removeValue(forKey: mid)
                    DiagLog.shared.log("march speedup 8675 ended id=\(mid)")
                } else {
                    inventory[301901] = (inventory[301901] ?? 0) + 1
                    marchLastSpeed.removeValue(forKey: mid)
                    marchFreqStreak.removeValue(forKey: mid)
                    marchNextAllowedAt[mid] = nowT + 60.0
                    DiagLog.shared.log("march speedup fail code=\(code) id=\(mid) wait 60s")
                }
            }
        case "req_shop_quick_buy":
            buyInFlight = false
            let nowB = Date().timeIntervalSince1970
            let bmid = pendingBuyMarch.removeValue(forKey: session) ?? 0
            let bcnt = pendingBuyCount.removeValue(forKey: session) ?? 1
            if code == 0 {
                inventory[301901] = (inventory[301901] ?? 0) + Int64(bcnt)
                buyFallbackOne = false
                DiagLog.shared.log("march diamond buy ok id=\(bmid) item=301901 x\(bcnt) count=\(inventory[301901] ?? 0)")
            } else if bcnt > 1 {
                buyFallbackOne = true
                if bmid > 0 { marchNextAllowedAt[bmid] = nowB + 0.1 }
                lastBuyAt = 0
                DiagLog.shared.log("march diamond buy x\(bcnt) fail code=\(code), fallback to 1")
            } else {
                if bmid > 0 {
                    marchNextAllowedAt[bmid] = nowB + 60.0
                }
                DiagLog.shared.log("march diamond buy fail code=\(code) id=\(bmid)")
            }
        default:
            break
        }
    }

    @discardableResult
    private func updateBarrack(_ d: [String: Any]) -> GameBarrack? {
        let bid = Int(SprotoCodec.toInt(d["bid"] ?? Int64(0)))
        if bid <= 0 { return nil }
        let b = getBarrack(bid)
        let sid = SprotoCodec.toInt(d["soldier_id"] ?? Int64(0))
        let snum = SprotoCodec.toInt(d["soldier_num"] ?? Int64(0))
        let fts = SprotoCodec.toInt(d["finish_ts"] ?? Int64(0))
        if sid > 0 { b.soldierId = sid; noteRoster(sid) }
        if snum > 0 { b.num = snum }
        if fts > 0 { b.finishTs = fts }
        else if d["finish_ts"] != nil { b.finishTs = 0 }
        return b
    }

    private func getBarrack(_ bid: Int) -> GameBarrack {
        if let b = barracks[bid] { return b }
        let b = GameBarrack()
        b.bid = bid
        barracks[bid] = b
        return b
    }

    private func noteRoster(_ sid: Int64) {
        let t = typeOf(sid)
        if t <= 0 { return }
        if (roster[t] ?? 0) < sid { roster[t] = sid }
    }

    private func typeOf(_ sid: Int64) -> Int {
        let t = Int(sid / 10000)
        return t >= 1 && t <= 3 ? t : 0
    }

    private func sendRequest(_ name: String, _ fields: [String: Any]) -> Int? {
        guard !closed, let proto = c2s.protoByName(name), let reqTy = proto.request else {
            DiagLog.shared.log("send \(name) skipped: no proto")
            return nil
        }
        if !loginReady || !gameInitSeen || xorKey.isEmpty {
            return nil
        }
        let nowI = Date().timeIntervalSince1970
        if nowI - lastInjectAt < 0.01 || pending.count >= 6 {
            return nil
        }
        lastInjectAt = nowI
        let session = nextSession
        nextSession += 1
        let body = SprotoCodec.encode(reqTy, fields)
        var method = cryptMethod
        if method == 0 {
            let needCrypt: Set<String> = ["req_barrack_train_soldier", "req_barrack_upgrade_soldier", "req_barrack_speed_up", "req_hospital_heal_soldier", "req_hospital_speed_up", "req_building_queue_speed", "req_queue_ask_for_help", "req_alliance_help_all", "req_barrack_recruit_soldier", "req_world_march_speedup", "req_shop_quick_buy", "req_world_move_city", "req_world_gohome_to_point", "req_world_wormhole_jumping_to_point", "watch_world_fort_defenses", "req_world_fort_info", "req_world_fort_info_client_watch", "req_world_alliance_building_detail", "req_world_alliance_building_watch"]
            method = needCrypt.contains(name) ? 1 : 0
        }
        var plain = body
        if name == "req_hospital_heal_soldier" { plain += [0, 0] }
        var enc = plain
        if method == 1 { enc = SprotoFrame.xorCrypt(plain, key: xorKey) }
        else if method == 2 { enc = rc4C2s?.process(plain, maxLen: plain.count) ?? plain }
        let cryptLen = enc.count
        var pmap: [String: Any] = ["type": Int64(proto.number), "session": Int64(session)]
        if method != 0 {
            var ud: [String: Any] = ["crypt_method": Int64(method)]
            if !body.isEmpty { ud["crypt_length"] = Int64(cryptLen) }
            pmap["ud"] = ud
        }
        guard let pkgTy = pkgC2s else { return nil }
        var msg = SprotoCodec.encode(pkgTy, pmap)
        msg += enc
        let packed = SprotoFrame.pack(msg)
        var frame: [UInt8] = [UInt8((packed.count >> 8) & 0xff), UInt8(packed.count & 0xff)]
        frame += packed
        pending[session] = name
        pendingAt[session] = nowI
        recentNames[session] = name
        recentAt[session] = nowI
        if name == "req_barrack_train_soldier" {
            let sid = SprotoCodec.toInt(fields["soldier_id"] ?? Int64(0))
            let tt = typeOf(sid)
            if tt > 0 { pendingTrainType[session] = tt }
        }
        if name == "req_barrack_speed_up" || name == "req_hospital_speed_up" {
            var items: [[Int64]] = []
            if let arr = fields["items"] as? [[String: Any]] {
                for x in arr {
                    let id = SprotoCodec.toInt(x["id"] ?? Int64(0))
                    let c = SprotoCodec.toInt(x["count"] ?? Int64(0))
                    if id > 0 && c > 0 { items.append([id, c]) }
                }
            }
            pendingItems[session] = items
            let bid = Int(SprotoCodec.toInt(fields["bid"] ?? Int64(0)))
            if bid > 0 { pendingSpeedBid[session] = bid }
        }
        if name == "req_world_march_speedup" {
            let mid = SprotoCodec.toInt(fields["id"] ?? Int64(0))
            if mid > 0 { pendingMarch[session] = mid }
        }
        upstream.send(content: Data(frame), completion: .contentProcessed { _ in })
        var extra = ""
        if name == "req_hospital_heal_soldier" {
            extra = " hex=" + frame.prefix(90).map { String(format: "%02x", $0) }.joined()
        }
        DiagLog.shared.log("inject \(name) s=\(session) m=\(method) len=\(frame.count)\(extra)")
        return session
    }

    private func sendHospitalSync() {
        guard loginReady, let proto = s2c.protoByName("notify_hospital_wound_soldiers") ?? c2s.protoByName("notify_hospital_wound_soldiers"), let rt = proto.request, let pkgTy = pkgS2c else { return }
        var arr: [[String: Any]] = []
        for (k, v) in wounded.sorted(by: { $0.key < $1.key }) where v > 0 {
            arr.append(["k": k, "v": v])
        }
        var fields: [String: Any] = ["wound_soldiers": arr]
        if healFinish > 0, let hp = s2c.protoByName("notify_hospital_wound_soldiers")?.request {
            _ = hp
        }
        fields["wound_soldiers"] = arr
        let body = SprotoCodec.encode(rt, fields)
        let pmap: [String: Any] = ["type": Int64(proto.number), "session": Int64(0)]
        var msg = SprotoCodec.encode(pkgTy, pmap)
        msg += body
        let packed = SprotoFrame.pack(msg)
        var frame: [UInt8] = [UInt8((packed.count >> 8) & 0xff), UInt8(packed.count & 0xff)]
        frame += packed
        client.send(content: Data(frame), completion: .contentProcessed { _ in })
    }

    private func tick() {
        if closed { return }
        Guard.periodic()
        if loginReady, Date().timeIntervalSince1970 - lastClientSyncAt >= 2.0 {
            lastClientSyncAt = Date().timeIntervalSince1970
            sendHospitalSync()
        }
        let now = Date().timeIntervalSince1970
        if !pendingAt.isEmpty {
            let expired = pendingAt.filter { elem in
                let lim: Double = (pending[elem.key] == "req_hospital_speed_up") ? 6.0 : 20.0
                return now - elem.value > lim
            }.map { $0.key }
            for s in expired {
                pendingAt.removeValue(forKey: s)
                pending.removeValue(forKey: s)
                pendingItems.removeValue(forKey: s)
                pendingSpeedBid.removeValue(forKey: s)
                if let pm = pendingMarch.removeValue(forKey: s) {
                    marchLastSpeed.removeValue(forKey: pm)
                }
                if let bm = pendingBuyMarch.removeValue(forKey: s) {
                    buyInFlight = false
                    pendingBuyCount.removeValue(forKey: s)
                    marchLastSpeed.removeValue(forKey: bm)
                }
            }
        }
        for (k, v) in recentAt where now - v > 30 {
            recentNames.removeValue(forKey: k)
            recentAt.removeValue(forKey: k)
        }
        let nowSec = Int64(now)
        let c = GLOBAL_CONFIG
        if !c.moveCityEnabled {
            if pendingMoveCity != nil {
                pendingMoveCity = nil
                pendingMoveAt = 0
                DiagLog.shared.log("movecity pending cancelled: switch off")
            }
        } else if c.moveCityCmd != lastMoveCmd, loginReady, gameInitSeen, !xorKey.isEmpty {
            lastMoveCmd = c.moveCityCmd
            pendingMoveCity = c
            pendingMoveAt = c.moveCityAt
            if pendingMoveAt > 0 {
                let df = DateFormatter()
                df.locale = Locale(identifier: "en_US_POSIX")
                df.timeZone = TimeZone(identifier: "Asia/Shanghai")
                df.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
                DiagLog.shared.log("movecity scheduled at \(df.string(from: Date(timeIntervalSince1970: pendingMoveAt))) (in \(Int(pendingMoveAt - now))s) mode=\(c.moveCityMode) kid=\(c.moveCityKid) x=\(c.moveCityX) y=\(c.moveCityY)")
            }
        }
        if c.swapEnabled {
            swapTick(now: now, c)
        }
        if c.moveCityEnabled, let pc = pendingMoveCity, now >= pendingMoveAt {
            if performMoveCity(pc) {
                pendingMoveCity = nil
                pendingMoveAt = 0
            } else if now > pendingMoveAt + 300 {
                DiagLog.shared.log("movecity timeout: not ready after wait")
                pendingMoveCity = nil
                pendingMoveAt = 0
            }
        }
        if c.healEnabled {
            let pendingHeal = pending.values.contains("req_hospital_heal_soldier")
            if !pendingHeal, healQid > 0, !healHelpAsked, now - lastAskHelpAt >= 0.1 {
                lastAskHelpAt = now
                _ = sendRequest("req_queue_ask_for_help", ["qid": healQid])
            }
            let healGap = max(0.1, Double(c.healIntervalMs) / 1000.0)
            if !pendingHeal, now - lastHealAt < healGap, wounded.values.reduce(0, +) > 0 {
                if !healTimerScheduled {
                    healTimerScheduled = true
                    let wait = healGap - (now - lastHealAt)
                    q.asyncAfter(deadline: .now() + max(0.005, wait)) { [weak self] in
                        self?.healTimerScheduled = false
                        self?.tick()
                    }
                }
            }
            if !pendingHeal, now - lastHealAt >= healGap {
                let total = wounded.values.reduce(0, +)
                if total > 0 {
                    var remain = Int64(max(1, c.healBatch))
                    var arr: [[String: Any]] = []
                    for (k, v) in wounded {
                        if remain <= 0 { break }
                        let take = min(v, remain)
                        if take > 0 {
                            arr.append(["k": k, "v": take])
                            remain -= take
                        }
                    }
                    if !arr.isEmpty {
                        lastHealAt = now
                        _ = sendRequest("req_hospital_heal_soldier", ["soldiers": arr, "immediate": false])
                    }
                }
            }
            if healFinish > nowSec, now >= healSpeedBlockedUntil, !pending.values.contains("req_hospital_speed_up") {
                let gap = max(0.1, Double(c.healIntervalMs) / 1000.0)
                if now - lastHealSpeedAt >= gap {
                    let remaining = healFinish - nowSec
                    var sent = false
                    if invKnown {
                        let ids = speedDur.keys.sorted { (speedDur[$0] ?? 0) > (speedDur[$1] ?? 0) }
                        for id in ids {
                            let avail = inventory[id] ?? 0
                            if avail <= 0 { continue }
                            let dur = speedDur[id] ?? 0
                            if dur <= 0 || dur > remaining { continue }
                            let need = max(1, (remaining + dur - 1) / dur)
                            let k = min(avail, need)
                            lastHealSpeedAt = now
                            if sendRequest("req_hospital_speed_up", ["use_diamond": false, "items": [["id": id, "count": k]]]) != nil {
                                DiagLog.shared.log("hospital speedup send id=\(id) x\(k) rem=\(remaining)")
                            }
                            sent = true
                            break
                        }
                        if !sent {
                            let small = speedDur.keys.sorted { (speedDur[$0] ?? 0) < (speedDur[$1] ?? 0) }
                            for id in small {
                                let avail = inventory[id] ?? 0
                                if avail <= 0 { continue }
                                let dur = speedDur[id] ?? 0
                                if dur <= 0 { continue }
                                let need = max(1, (remaining + dur - 1) / dur)
                                let k = min(avail, need)
                                lastHealSpeedAt = now
                                if sendRequest("req_hospital_speed_up", ["use_diamond": false, "items": [["id": id, "count": k]]]) != nil {
                                    DiagLog.shared.log("hospital speedup send id=\(id) x\(k) rem=\(remaining)")
                                }
                                sent = true
                                break
                            }
                        }
                    }
                    if !sent && c.useDiamond {
                        lastHealSpeedAt = now
                        if sendRequest("req_hospital_speed_up", ["use_diamond": true, "items": []]) != nil {
                            DiagLog.shared.log("hospital speedup send diamond rem=\(remaining)")
                        }
                    }
                }
            }
        }
        if c.marchSpeedEnabled {
            speedMarches()
        }
        if !c.trainEnabled { return }
        for b in barracks.values where b.needClaim {
            if now - lastClaimAt >= 1.5 {
                lastClaimAt = now
                _ = sendRequest("req_barrack_recruit_soldier", ["arr_bid": [Int64(b.bid)]])
            }
        }
        if now - lastTrainAt >= max(0.1, Double(c.trainIntervalMs) / 1000.0) {
            let chosen = c.trainType
            var types: [Int] = chosen >= 1 && chosen <= 3 ? [chosen] : [1, 2, 3]
            if chosen == 0 {
                let base = nextTrainType
                types = (0..<3).map { ((base - 1 + $0) % 3) + 1 }
            }
            for t in types {
                if let bu = trainBlockedUntil[t], now < bu { continue }
                if let _ = barracks.values.first(where: { typeOf($0.soldierId) == t && ($0.finishTs > nowSec || $0.needClaim) }) { continue }
                if let aw = trainAwaiting[t], now - aw < 15 { continue }
                let tier = max(1, min(12, GLOBAL_CONFIG.trainTier))
                let sid = Int64(t) * 10000 + Int64(tier) * 100
                if sid <= 0 { continue }
                if sendRequest("req_barrack_train_soldier", ["soldier_id": sid, "soldier_num": Int64(max(1, c.trainBatch)), "immediate": false]) != nil {
                    lastTrainAt = now
                    trainAwaiting[t] = now
                    if chosen == 0 { nextTrainType = (t % 3) + 1 }
                }
                break
            }
        }
        if now - lastSpeedAt >= max(0.1, Double(c.trainIntervalMs) / 1000.0) {
            let minGap = max(0.1, Double(c.trainIntervalMs) / 1000.0)
            for b in barracks.values where b.finishTs > nowSec && now - b.lastSpeed >= minGap {
                if let bu = speedBlockedUntil[b.bid], now < bu { continue }
                if pendingSpeedBid.values.contains(b.bid) { continue }
                let remaining = b.finishTs - nowSec
                var sent = false
                if invKnown {
                    let ids = speedDur.keys.sorted { (speedDur[$0] ?? 0) > (speedDur[$1] ?? 0) }
                    for id in ids {
                        let avail = inventory[id] ?? 0
                        if avail <= 0 { continue }
                        let dur = speedDur[id] ?? 0
                        if dur <= 0 { continue }
                        if dur > remaining { continue }
                        let need = max(1, (remaining + dur - 1) / dur)
                        let k = min(avail, need)
                        b.lastSpeed = now
                        lastSpeedAt = now
                        _ = sendRequest("req_barrack_speed_up", ["bid": Int64(b.bid), "use_diamond": false, "items": [["id": id, "count": k]]])
                        sent = true
                        break
                    }
                    if !sent {
                        let small = speedDur.keys.sorted { (speedDur[$0] ?? 0) < (speedDur[$1] ?? 0) }
                        for id in small {
                            let avail = inventory[id] ?? 0
                            if avail <= 0 { continue }
                            let dur = speedDur[id] ?? 0
                            if dur <= 0 { continue }
                            let need = max(1, (remaining + dur - 1) / dur)
                            let k = min(avail, need)
                            b.lastSpeed = now
                            lastSpeedAt = now
                            _ = sendRequest("req_barrack_speed_up", ["bid": Int64(b.bid), "use_diamond": false, "items": [["id": id, "count": k]]])
                            sent = true
                            break
                        }
                    }
                }
                if !sent && c.useDiamond {
                    b.lastSpeed = now
                    lastSpeedAt = now
                    _ = sendRequest("req_barrack_speed_up", ["bid": Int64(b.bid), "use_diamond": true, "items": []])
                }
            }
        }
    }

    private func budgetLog(_ s: String) {
        if logBudget > 0 {
            logBudget -= 1
            DiagLog.shared.log(s)
        }
    }

    private func prefix(_ s: String, _ n: Int) -> String {
        if s.count <= n { return s }
        return String(s.prefix(n)) + "…"
    }
}
