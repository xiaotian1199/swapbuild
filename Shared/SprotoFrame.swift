import Foundation

final class RC4State {
    var s: [Int] = Array(0...255)
    init(key: [UInt8]) {
        var j = 0
        for i in 0..<256 {
            j = (j + s[i] + Int(key[i % key.count])) % 256
            s.swapAt(i, j)
        }
    }
    func process(_ data: [UInt8], maxLen: Int) -> [UInt8] {
        var out = data
        let n = min(maxLen, out.count)
        if n <= 0 || s.count < 256 { return out }
        var i = 0, j = 0
        for k in 0..<n {
            i = (i + 1) % 256
            j = (j + s[i]) % 256
            s.swapAt(i, j)
            out[k] = out[k] ^ UInt8(s[(s[i] + s[j]) % 256] & 0xff)
        }
        return out
    }
}

final class SprotoFrame {
    static func unpack(_ b: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        var i = 0
        while i < b.count {
            let ctrl = Int(b[i]); i += 1
            if ctrl != 255 {
                for k in 0..<8 {
                    if (ctrl & (1 << k)) != 0 {
                        if i >= b.count { return out }
                        out.append(b[i]); i += 1
                    } else {
                        out.append(0)
                    }
                }
            } else {
                if i >= b.count { break }
                let cnt = Int(b[i]); i += 1
                let n = (cnt + 1) * 8
                let end = min(i + n, b.count)
                out.append(contentsOf: b[i..<end])
                i = end
            }
        }
        return out
    }

    static func pack(_ data: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        var runCount = 0
        var runStartIn = 0
        func flushRun() {
            if runCount <= 0 { return }
            out.append(255)
            out.append(UInt8((runCount - 1) & 0xff))
            let n = min(runCount * 8, data.count - runStartIn)
            if n > 0 { out.append(contentsOf: data[runStartIn..<(runStartIn + n)]) }
            runCount = 0
        }
        var i = 0
        while i < data.count {
            var group = [UInt8](repeating: 0, count: 8)
            let take = min(8, data.count - i)
            for k in 0..<take { group[k] = data[i + k] }
            var nonzero: [UInt8] = []
            var mask = 0
            for k in 0..<8 {
                if group[k] != 0 {
                    nonzero.append(group[k])
                    mask |= (1 << k)
                }
            }
            var cnt = nonzero.count
            if (cnt == 7 || cnt == 6) && runCount > 0 { cnt = 8 }
            if cnt == 8 {
                if runCount == 0 { runStartIn = i }
                runCount += 1
                if runCount == 256 { flushRun() }
            } else {
                flushRun()
                out.append(UInt8(mask & 0xff))
                out.append(contentsOf: nonzero)
            }
            i += 8
        }
        flushRun()
        return out
    }

    static func xorCrypt(_ data: [UInt8], key: [UInt8]) -> [UInt8] {
        if key.isEmpty { return data }
        var out = data
        for i in 0..<out.count { out[i] = out[i] ^ key[i % key.count] }
        return out
    }
}

enum GameSchemaStore {
    static let c2s: SprotoSchema? = SprotoParser.load(bundle: Bundle.main, name: "game_proto_c2s.spb")
    static let s2c: SprotoSchema? = SprotoParser.load(bundle: Bundle.main, name: "game_proto_s2c.spb")
}
