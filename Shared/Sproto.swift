import Foundation

final class SprotoField {
    var name: String = ""
    var tag: Int = -1
    var type: Int = -1
    var subType: SprotoType? = nil
    var keySize: Int = -1
    var scale: Int = 0
    var isArray: Bool { return (type & 128) != 0 }
    var baseType: Int { return type & ~128 }
}

final class SprotoType {
    var name: String = ""
    var fields: [SprotoField] = []
    var firstTag: Int = -1

    func field(_ tag: Int) -> SprotoField? {
        if fields.isEmpty { return nil }
        if firstTag >= 0 {
            let i = tag - firstTag
            if i >= 0 && i < fields.count && fields[i].tag == tag { return fields[i] }
        }
        for f in fields where f.tag == tag { return f }
        return nil
    }
}

final class SprotoProtocol {
    var name: String = ""
    var number: Int = -1
    var request: SprotoType? = nil
    var response: SprotoType? = nil
}

final class SprotoSchema {
    var types: [SprotoType] = []
    var typesByName: [String: SprotoType] = [:]
    var protocols: [SprotoProtocol] = []
    var protocolsByName: [String: SprotoProtocol] = [:]
    var protocolsByNumber: [Int: SprotoProtocol] = [:]
    func type(_ n: String) -> SprotoType? { return typesByName[n] }
    func protoByName(_ n: String) -> SprotoProtocol? { return protocolsByName[n] }
    func protoByNumber(_ n: Int) -> SprotoProtocol? { return protocolsByNumber[n] }
}

final class SprotoParser {
    static func u16(_ b: [UInt8], _ i: Int) -> Int { return Int(b[i]) | (Int(b[i + 1]) << 8) }
    static func u32(_ b: [UInt8], _ i: Int) -> Int {
        return Int(b[i]) | (Int(b[i + 1]) << 8) | (Int(b[i + 2]) << 16) | (Int(b[i + 3]) << 24)
    }
    static func pow10(_ n: Int) -> Int {
        var r = 1
        if n > 0 { for _ in 0..<n { r *= 10 } }
        return r
    }

    static func splitArray(_ b: [UInt8]) throws -> [[UInt8]] {
        var out: [[UInt8]] = []
        var i = 0
        while i < b.count {
            if i + 4 > b.count { throw NSError(domain: "sproto", code: 1) }
            let len = u32(b, i)
            if i + 4 + len > b.count { throw NSError(domain: "sproto", code: 2) }
            out.append(Array(b[(i + 4)..<(i + 4 + len)]))
            i += 4 + len
        }
        return out
    }

    static func blockCount(_ b: [UInt8], _ len: Int) -> Int {
        if len < 4 { return -1 }
        let n = u16(b, 0)
        let p = n * 2 + 2
        if len < p { return -1 }
        var i2 = p
        var rem = len - p
        for i in 0..<n {
            if u16(b, i * 2 + 2) == 0 {
                if rem < 4 { return -1 }
                let sz = u32(b, i2) + 4
                if rem < sz { return -1 }
                i2 += sz
                rem -= sz
            }
        }
        return n
    }

    static func parse(_ data: [UInt8]) throws -> SprotoSchema {
        let schema = SprotoSchema()
        let n = blockCount(data, data.count)
        guard n == 1 || n == 2 else { throw NSError(domain: "sproto", code: 3) }
        var i6 = n * 2 + 2
        var chunks: [[UInt8]] = []
        for k in 0..<n {
            if u16(data, k * 2 + 2) != 0 { throw NSError(domain: "sproto", code: 4) }
            let sz = u32(data, i6)
            chunks.append(Array(data[(i6 + 4)..<(i6 + 4 + sz)]))
            i6 += sz + 4
        }
        if chunks.isEmpty { return schema }
        let typeBlocks = try splitArray(chunks[0])
        for _ in typeBlocks {
            schema.types.append(SprotoType())
        }
        var idx = 0
        while idx < typeBlocks.count {
            let blk = typeBlocks[idx]
            let t = schema.types[idx]
            let cnt = blockCount(blk, blk.count)
            guard cnt == 1 || cnt == 2 else { throw NSError(domain: "sproto", code: 5) }
            let base = cnt * 2
            let nameLenPos = base + 2
            let nameLen = u32(blk, nameLenPos)
            t.name = String(bytes: blk[(base + 6)..<(base + 6 + nameLen)], encoding: .utf8) ?? ""
            t.fields = []
            if cnt == 1 {
                t.firstTag = -1
            } else {
                let afterName = nameLenPos + 4 + nameLen
                let fieldsLen = u32(blk, afterName)
                let fieldsData = Array(blk[(afterName + 4)..<(afterName + 4 + fieldsLen)])
                let fieldBlocks = try splitArray(fieldsData)
                var lastTag = -1
                for fb in fieldBlocks {
                    let fc = blockCount(fb, fb.count)
                    if fc < 0 { throw NSError(domain: "sproto", code: 6) }
                    let fbase = fc * 2
                    let f = SprotoField()
                    var next = 0
                    var arrayFlag = false
                    for j in 0..<fc {
                        let e = u16(fb, j * 2 + 2)
                        let cur = next
                        var nxt = cur + 1
                        if (e & 1) == 1 {
                            nxt = (e / 2) + nxt
                        } else if cur != 0 {
                            if e == 0 { throw NSError(domain: "sproto", code: 7) }
                            let v = e / 2 - 1
                            switch cur {
                            case 1:
                                f.type = v
                            case 2:
                                if f.type == 0 {
                                    f.scale = v > 0 ? pow10(v) : 0
                                } else if f.type == 2 {
                                    f.scale = v
                                } else if v >= 0 && v < schema.types.count {
                                    f.type = 4
                                    f.subType = schema.types[v]
                                }
                            case 3:
                                f.tag = v
                            case 4:
                                arrayFlag = v != 0
                            case 5:
                                f.keySize = v
                            default:
                                break
                            }
                        } else {
                            if e != 0 { throw NSError(domain: "sproto", code: 8) }
                            let nl = u32(fb, fbase + 2)
                            f.name = String(bytes: fb[(fbase + 6)..<(fbase + 6 + nl)], encoding: .utf8) ?? ""
                        }
                        next = nxt
                    }
                    if f.tag >= 0 && f.type >= 0 && !f.name.isEmpty {
                        if arrayFlag { f.type |= 128 }
                        if f.tag <= lastTag { throw NSError(domain: "sproto", code: 9) }
                        t.fields.append(f)
                        lastTag = f.tag
                    }
                }
                if t.fields.isEmpty {
                    t.firstTag = -1
                } else {
                    t.firstTag = t.fields[0].tag
                    let last = t.fields[t.fields.count - 1].tag
                    if last - t.firstTag + 1 != t.fields.count { t.firstTag = -1 }
                }
            }
            schema.typesByName[t.name] = t
            idx += 1
        }
        if chunks.count > 1 {
            let protoBlocks = try splitArray(chunks[1])
            for pb in protoBlocks {
                let pc = blockCount(pb, pb.count)
                let p = SprotoProtocol()
                let pbase = pc * 2
                let plen = u32(pb, pbase + 2)
                p.name = String(bytes: pb[(pbase + 6)..<(pbase + 6 + plen)], encoding: .utf8) ?? ""
                for j in 0..<pc {
                    let e = u16(pb, j * 2 + 2)
                    if (e & 1) == 0 {
                        let v = e / 2 - 1
                        if j == 0 {
                            continue
                        } else if j == 1 {
                            p.number = v
                        } else if j == 2 {
                            if v >= 0 && v < schema.types.count { p.request = schema.types[v] }
                        } else if j == 3 {
                            if v >= 0 && v < schema.types.count { p.response = schema.types[v] }
                        }
                    }
                }
                if p.number >= 0 && !p.name.isEmpty {
                    schema.protocols.append(p)
                    schema.protocolsByName[p.name] = p
                    schema.protocolsByNumber[p.number] = p
                }
            }
        }
        return schema
    }

    static func load(bundle: Bundle, name: String) -> SprotoSchema? {
        guard let url = bundle.url(forResource: name, withExtension: "bin") else { return nil }
        guard var bytes = try? [UInt8](Data(contentsOf: url)) else { return nil }
        if name.hasPrefix("game_proto_") {
            let key = Array("wjdr-heal-guard-2026".utf8)
            for i in 0..<bytes.count { bytes[i] ^= key[i % key.count] }
        }
        do { return try parse(bytes) } catch {
            DiagLog.shared.log("sproto parse \(name) failed: \(error)")
            return nil
        }
    }
}
