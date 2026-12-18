import Foundation

final class SprotoCodec {
    static func appendU16(_ a: inout [UInt8], _ v: Int) {
        a.append(UInt8(v & 0xff))
        a.append(UInt8((v >> 8) & 0xff))
    }
    static func appendU32(_ a: inout [UInt8], _ v: Int) {
        a.append(UInt8(v & 0xff))
        a.append(UInt8((v >> 8) & 0xff))
        a.append(UInt8((v >> 16) & 0xff))
        a.append(UInt8((v >> 24) & 0xff))
    }
    static func le32(_ v: UInt32) -> [UInt8] {
        return [UInt8(v & 0xff), UInt8((v >> 8) & 0xff), UInt8((v >> 16) & 0xff), UInt8((v >> 24) & 0xff)]
    }
    static func le64(_ v: UInt64) -> [UInt8] {
        var out: [UInt8] = []
        for k in 0..<8 { out.append(UInt8((v >> (8 * UInt64(k))) & 0xff)) }
        return out
    }
    static func u16(_ b: [UInt8], _ i: Int) -> Int { return Int(b[i]) | (Int(b[i + 1]) << 8) }
    static func u32(_ b: [UInt8], _ i: Int) -> Int {
        return Int(b[i]) | (Int(b[i + 1]) << 8) | (Int(b[i + 2]) << 16) | (Int(b[i + 3]) << 24)
    }
    static func lenPrefixed(_ d: [UInt8]) -> [UInt8] {
        var a: [UInt8] = []
        appendU32(&a, d.count)
        a += d
        return a
    }
    static func toInt(_ v: Any) -> Int64 {
        if let i = v as? Int64 { return i }
        if let i = v as? Int { return Int64(i) }
        if let i = v as? Int32 { return Int64(i) }
        if let d = v as? Double { return Int64(d) }
        if let b = v as? Bool { return b ? 1 : 0 }
        if let s = v as? String { return Int64(s) ?? 0 }
        return 0
    }

    private static func encodeIntScaled(_ f: SprotoField, _ v: Any) -> Int64 {
        let raw = toInt(v)
        if f.scale > 0 { return Int64((Double(raw) * Double(f.scale)).rounded()) }
        return raw
    }

    static func encode(_ type: SprotoType, _ map: [String: Any]) -> [UInt8] {
        var header: [UInt8] = []
        var payload: [UInt8] = []
        var lastTag = -1
        var count = 0
        for f in type.fields {
            guard let val = map[f.name] else { continue }
            let (marker, data) = encodeValue(f, val)
            let delta = f.tag - lastTag
            if delta - 1 > 0 {
                appendU16(&header, (delta - 2) * 2 + 1)
                count += 1
            }
            appendU16(&header, marker)
            count += 1
            payload += data
            lastTag = f.tag
        }
        var out: [UInt8] = []
        appendU16(&out, count)
        out += header
        out += payload
        return out
    }

    private static func encodeValue(_ f: SprotoField, _ val: Any) -> (Int, [UInt8]) {
        let bt = f.baseType
        if f.isArray {
            var arr: [Any] = []
            if let a = val as? [Any] { arr = a }
            else if let a = val as? [[String: Any]] { arr = a.map { $0 as Any } }
            else if let a = val as? [Int64] { arr = a.map { $0 as Any } }
            else if let a = val as? [Int] { arr = a.map { $0 as Any } }
            else if let a = val as? [String] { arr = a.map { $0 as Any } }
            var content: [UInt8] = []
            switch bt {
            case 0:
                var any64 = false
                var vals: [Int64] = []
                for x in arr {
                    let v = encodeIntScaled(f, x)
                    if v < Int64(Int32.min) || v > Int64(Int32.max) { any64 = true }
                    vals.append(v)
                }
                content.append(any64 ? 8 : 4)
                for v in vals {
                    if any64 { content += le64(UInt64(bitPattern: v)) }
                    else { content += le32(UInt32(bitPattern: Int32(truncatingIfNeeded: v))) }
                }
            case 1:
                for x in arr {
                    let b: Bool
                    if let bb = x as? Bool { b = bb } else { b = toInt(x) != 0 }
                    content.append(b ? 1 : 0)
                }
            case 2:
                for x in arr {
                    let bytes: [UInt8]
                    if f.scale == 1 { bytes = (x as? [UInt8]) ?? [] }
                    else { bytes = Array((x as? String ?? String(describing: x)).utf8) }
                    content += lenPrefixed(bytes)
                }
            case 3:
                content.append(8)
                for x in arr {
                    let d = (x as? Double) ?? Double(toInt(x))
                    content += le64(d.bitPattern)
                }
            case 4:
                for x in arr {
                    let m = (x as? [String: Any]) ?? [:]
                    if let sub = f.subType {
                        content += lenPrefixed(encode(sub, m))
                    }
                }
            default:
                break
            }
            return (0, lenPrefixed(content))
        }
        switch bt {
        case 0:
            let v = encodeIntScaled(f, val)
            if v >= 0 && v < 32767 {
                return (Int(v + 1) * 2, [])
            }
            let b: [UInt8]
            if v >= Int64(Int32.min) && v <= Int64(Int32.max) {
                b = le32(UInt32(bitPattern: Int32(truncatingIfNeeded: v)))
            } else {
                b = le64(UInt64(bitPattern: v))
            }
            return (0, lenPrefixed(b))
        case 1:
            let b: Bool
            if let bb = val as? Bool { b = bb } else { b = toInt(val) != 0 }
            return (((b ? 1 : 0) + 1) * 2, [])
        case 2:
            let bytes: [UInt8]
            if f.scale == 1 { bytes = (val as? [UInt8]) ?? [] }
            else { bytes = Array((val as? String ?? String(describing: val)).utf8) }
            return (0, lenPrefixed(bytes))
        case 3:
            let d = (val as? Double) ?? Double(toInt(val))
            return (0, lenPrefixed(le64(d.bitPattern)))
        case 4:
            let m = (val as? [String: Any]) ?? [:]
            if let sub = f.subType { return (0, lenPrefixed(encode(sub, m))) }
            return (0, lenPrefixed([]))
        default:
            return (0, [])
        }
    }

    static func decode(_ type: SprotoType, _ buf: [UInt8], _ start: Int) -> [String: Any] {
        return decodeMsg(type, buf, start).map
    }

    static func decodeMsg(_ type: SprotoType, _ buf: [UInt8], _ start: Int) -> (map: [String: Any], end: Int) {
        var map: [String: Any] = [:]
        if start < 0 || start + 2 > buf.count { return (map, start) }
        let n = u16(buf, start)
        if start + 2 + n * 2 > buf.count { return (map, start) }
        let hdr = start + 2
        var pos = hdr + n * 2
        var lastTag = -1
        for i in 0..<n {
            let e = u16(buf, hdr + i * 2)
            let nextTag = lastTag + 1
            if (e & 1) == 1 {
                lastTag = e / 2 + nextTag
                continue
            }
            let v = e / 2 - 1
            let field = type.field(nextTag)
            if v < 0 {
                let len = u32(buf, pos)
                let dstart = pos + 4
                if let f = field {
                    map[f.name] = decodeValue(f, buf, dstart, len)
                }
                pos = dstart + len
                lastTag = nextTag
            } else {
                if let f = field {
                    if f.baseType == 0 {
                        if f.scale > 0 { map[f.name] = Double(v) / Double(f.scale) }
                        else { map[f.name] = Int64(v) }
                    } else if f.baseType == 1 {
                        map[f.name] = (v != 0)
                    }
                }
                lastTag = nextTag
            }
        }
        return (map, pos)
    }

    private static func decodeValue(_ f: SprotoField, _ buf: [UInt8], _ start: Int, _ len: Int) -> Any {
        let bt = f.baseType
        if f.isArray {
            var out: [Any] = []
            if bt == 0 {
                if len == 0 { return out }
                let sz = Int(buf[start])
                var p = start + 1
                let end = start + len
                while p + sz <= end {
                    var v: Int64 = 0
                    if sz == 4 {
                        let u = UInt32(buf[p]) | (UInt32(buf[p + 1]) << 8) | (UInt32(buf[p + 2]) << 16) | (UInt32(buf[p + 3]) << 24)
                        v = Int64(Int32(bitPattern: u))
                    } else if sz == 8 {
                        var u: UInt64 = 0
                        for k in 0..<8 { u |= UInt64(buf[p + k]) << (8 * UInt64(k)) }
                        v = Int64(bitPattern: u)
                    }
                    if f.scale > 0 { out.append(Double(v) / Double(f.scale)) } else { out.append(v) }
                    p += sz
                }
                return out
            } else if bt == 1 {
                for k in 0..<len { out.append(buf[start + k] != 0) }
                return out
            } else if bt == 2 || bt == 4 {
                var p = start
                let end = start + len
                while p + 4 <= end {
                    let l = u32(buf, p)
                    let dstart = p + 4
                    if dstart + l > end { break }
                    if bt == 2 {
                        if f.scale == 1 { out.append(Array(buf[dstart..<(dstart + l)])) }
                        else { out.append(String(bytes: buf[dstart..<(dstart + l)], encoding: .utf8) ?? "") }
                    } else if let sub = f.subType {
                        out.append(decode(sub, buf, dstart))
                    }
                    p = dstart + l
                }
                return out
            } else if bt == 3 {
                if len > 0 && Int(buf[start]) == 8 {
                    var p = start + 1
                    let end = start + len
                    while p + 8 <= end {
                        var u: UInt64 = 0
                        for k in 0..<8 { u |= UInt64(buf[p + k]) << (8 * UInt64(k)) }
                        out.append(Double(bitPattern: u))
                        p += 8
                    }
                }
                return out
            }
            return out
        }
        switch bt {
        case 0:
            if len == 0 || start + len > buf.count { return Int64(0) }
            var v: Int64 = 0
            if len == 4 {
                let u = UInt32(buf[start]) | (UInt32(buf[start + 1]) << 8) | (UInt32(buf[start + 2]) << 16) | (UInt32(buf[start + 3]) << 24)
                v = Int64(Int32(bitPattern: u))
            } else {
                var u: UInt64 = 0
                for k in 0..<min(8, len) { u |= UInt64(buf[start + k]) << (8 * UInt64(k)) }
                v = Int64(bitPattern: u)
            }
            if f.scale > 0 { return Double(v) / Double(f.scale) }
            return v
        case 1:
            return len > 0 && buf[start] != 0
        case 2:
            if len == 0 { return f.scale == 1 ? [UInt8]() : "" }
            let bytes = Array(buf[start..<(start + len)])
            if f.scale == 1 { return bytes }
            return String(bytes: bytes, encoding: .utf8) ?? ""
        case 3:
            var u: UInt64 = 0
            if len >= 8 { for k in 0..<8 { u |= UInt64(buf[start + k]) << (8 * UInt64(k)) } }
            return Double(bitPattern: u)
        case 4:
            if let sub = f.subType { return decode(sub, buf, start) }
            return [String: Any]()
        default:
            return 0
        }
    }
}
