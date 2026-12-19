import Foundation
import Security
import CryptoKit
import CommonCrypto

enum CryptoPack {
    private static let iterations: UInt32 = 200_000

    static func deriveKey(password: String, salt: Data) -> Data {
        var key = [UInt8](repeating: 0, count: 32)
        let pw = Array(password.utf8)
        _ = pw.withUnsafeBufferPointer { p in
            salt.withUnsafeBytes { s in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    p.baseAddress?.withMemoryRebound(to: Int8.self, capacity: pw.count) { $0 },
                    pw.count,
                    s.bindMemory(to: UInt8.self).baseAddress,
                    salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    iterations,
                    &key, 32)
            }
        }
        return Data(key)
    }

    private static func randomBytes(_ n: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: n)
        _ = SecRandomCopyBytes(kSecRandomDefault, n, &bytes)
        return Data(bytes)
    }

    static func encrypt(_ plaintext: String, password: String) throws -> String {
        let salt = randomBytes(16)
        let nonceData = randomBytes(12)
        let key = SymmetricKey(data: deriveKey(password: password, salt: salt))
        let nonce = try AES.GCM.Nonce(data: nonceData)
        let sealed = try AES.GCM.seal(Data(plaintext.utf8), using: key, nonce: nonce, authenticating: Data("wjdr".utf8))
        guard let combined = sealed.combined else {
            throw NSError(domain: "CryptoPack", code: 1, userInfo: [NSLocalizedDescriptionKey: "加密失败"])
        }
        let ctAndTag = combined.dropFirst(12)
        let obj: [String: String] = [
            "salt": salt.base64EncodedString(),
            "nonce": nonceData.base64EncodedString(),
            "data": Data(ctAndTag).base64EncodedString()
        ]
        let js = try JSONSerialization.data(withJSONObject: obj, options: [])
        return String(data: js, encoding: .utf8) ?? ""
    }

    static func decrypt(_ payload: String, password: String) throws -> String {
        guard let d = payload.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let saltS = o["salt"] as? String, let nonceS = o["nonce"] as? String, let dataS = o["data"] as? String,
              let salt = Data(base64Encoded: saltS), let nonceData = Data(base64Encoded: nonceS), let ct = Data(base64Encoded: dataS) else {
            throw NSError(domain: "CryptoPack", code: 2, userInfo: [NSLocalizedDescriptionKey: "备份文件格式错误"])
        }
        let key = SymmetricKey(data: deriveKey(password: password, salt: salt))
        let box = try AES.GCM.SealedBox(combined: nonceData + ct)
        let plain = try AES.GCM.open(box, using: key, authenticating: Data("wjdr".utf8))
        return String(data: plain, encoding: .utf8) ?? ""
    }
}

enum AccountBackup {
    private static func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    static func prefsXml(fpid: String, sessionKey: String) -> String {
        let sess = "{\"fpid\":\"\(fpid)\",\"session_key\":\"\(sessionKey)\"}"
        return "<?xml version='1.0' encoding='utf-8' standalone='yes' ?>\n<map>\n    <string name=\"CONTEXT_UTILS_RECENTLY_USERID\">\(xmlEscape(fpid))</string>\n    <string name=\"account_session_cn\">\(xmlEscape(sess))</string>\n    <string name=\"cg_seid\">0</string>\n</map>\n"
    }

    static func exportPayload(_ list: [TokenStore.Account], password: String) throws -> String {
        var arr: [[String: Any]] = []
        let now = Int(Date().timeIntervalSince1970 * 1000)
        for a in list {
            arr.append([
                "id": UUID().uuidString,
                "fpid": a.account,
                "alias": a.remark,
                "remark": a.remark,
                "group": a.group ?? "",
                "pinned": false,
                "server": "",
                "level": "",
                "social": a.social ?? "",
                "prefs_xml": prefsXml(fpid: a.account, sessionKey: a.sdkToken),
                "saved_at": now
            ])
        }
        let payload: [String: Any] = ["version": 2, "accounts": arr]
        let js = try JSONSerialization.data(withJSONObject: payload, options: [])
        let text = String(data: js, encoding: .utf8) ?? ""
        return try CryptoPack.encrypt(text, password: password)
    }

    private static func extractString(_ xml: String, key: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: "<string name=\"\(key)\"\\s*>(.*?)</string>", options: [.dotMatchesLineSeparators]),
              let m = re.firstMatch(in: xml, range: NSRange(xml.startIndex..., in: xml)),
              let r = Range(m.range(at: 1), in: xml) else { return nil }
        var s = String(xml[r])
        s = s.replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#10;", with: "\n")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
        return s
    }

    static func importAccounts(_ payload: String, password: String) throws -> [TokenStore.Account] {
        let text = try CryptoPack.decrypt(payload, password: password)
        guard let d = text.data(using: .utf8),
              let root = try JSONSerialization.jsonObject(with: d) as? [String: Any],
              let arr = root["accounts"] as? [[String: Any]] else {
            throw NSError(domain: "AccountBackup", code: 1, userInfo: [NSLocalizedDescriptionKey: "备份内容格式错误"])
        }
        var out: [TokenStore.Account] = []
        for o in arr {
            let prefs = (o["prefs_xml"] as? String) ?? ""
            var account = (o["fpid"] as? String) ?? ""
            var token = ""
            if let jsonStr = extractString(prefs, key: "account_session_cn"),
               let jd = jsonStr.data(using: .utf8),
               let jo = try? JSONSerialization.jsonObject(with: jd) as? [String: Any] {
                if let f = jo["fpid"] as? String, !f.isEmpty { account = f }
                if let s = jo["session_key"] as? String { token = s }
            }
            if account.isEmpty { account = extractString(prefs, key: "CONTEXT_UTILS_RECENTLY_USERID") ?? "" }
            let remark = ((o["remark"] as? String) ?? "").isEmpty ? ((o["alias"] as? String) ?? "") : ((o["remark"] as? String) ?? "")
            let social = (o["social"] as? String) ?? ""
            let grp = ((o["group"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !account.isEmpty && !token.isEmpty {
                out.append(TokenStore.Account(account: account, sdkToken: token, remark: remark, social: social.isEmpty ? nil : social, group: grp.isEmpty ? nil : grp))
            }
        }
        return out
    }
}
