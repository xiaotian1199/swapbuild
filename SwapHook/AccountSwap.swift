import Foundation

final class SwapAnchor {}

enum SwapCore {
    static let schema: SprotoSchema? = SprotoParser.load(bundle: Bundle(for: SwapAnchor.self), name: "game_proto_c2s.spb")
    static let pkg: SprotoType? = schema?.type("package")

    static func rewrite(_ frame: [UInt8]) -> [UInt8]? {
        guard let schema = schema, let pkgTy = pkg else { return nil }
        let unpacked = SprotoFrame.unpack(frame)
        let p = SprotoCodec.decodeMsg(pkgTy, unpacked, 0)
        let type = Int(SprotoCodec.toInt(p.map["type"] ?? Int64(0)))
        let session = SprotoCodec.toInt(p.map["session"] ?? Int64(0))
        let ud = (p.map["ud"] as? [String: Any]) ?? [:]
        let method = Int(SprotoCodec.toInt(ud["crypt_method"] ?? Int64(0)))
        if method != 0 { return nil }
        guard let proto = schema.protoByNumber(type), proto.name == "loginauth", let rt = proto.request else { return nil }
        let body = p.end < unpacked.count ? Array(unpacked[p.end...]) : []
        var fields = body.isEmpty ? [String: Any]() : SprotoCodec.decode(rt, body, 0)
        fields["account"] = "115290061"
        fields["sdkToken"] = "_05fn1smMILKvwjatAW2Tlxe8HtyNDHZL2aPeP1thZxBqbpnxee"
        let newBody = SprotoCodec.encode(rt, fields)
        let pmap: [String: Any] = ["type": Int64(proto.number), "session": session]
        var msg = SprotoCodec.encode(pkgTy, pmap)
        msg += newBody
        return SprotoFrame.pack(msg)
    }
}

@_cdecl("account_swap_rewrite")
public func account_swap_rewrite(_ inPtr: UnsafePointer<UInt8>?, _ inLen: Int, _ outPtr: UnsafeMutablePointer<UInt8>?, _ outCap: Int) -> Int {
    guard let inPtr = inPtr, let outPtr = outPtr, inLen > 0, outCap > 0 else { return 0 }
    let frame = Array(UnsafeBufferPointer(start: inPtr, count: inLen))
    guard let out = SwapCore.rewrite(frame), out.count <= outCap else { return 0 }
    out.withUnsafeBytes { raw in
        if let base = raw.bindMemory(to: UInt8.self).baseAddress {
            outPtr.update(from: base, count: out.count)
        }
    }
    return out.count
}
