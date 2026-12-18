import Foundation
import CryptoKit

enum WxLogin {
    static let appId = "wx32374c9038cf9759"
    static let appSecret = "a6f69f7d4ab7606bcd3561e8cb23a376"
    static let bundleId = "com.gof.china"
    static let gameId = "20173"
    static let gameKey = "a1f3d1fbf975825d85f51d2f6ffb2ff1"
    static let gameVersion = "1.17.9"
    static let sdkVersion = "U8.0.5.0-GOFCN-1"
    static let passport = "https://passport-web-gof.campfiregames.cn/client_api.php?ver=6"
    static let wxUA = "Mozilla/5.0 (Linux; Android 7.0; Mi-4c Build/NRD90M; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/53.0.2785.49 Mobile MQQBrowser/6.2 TBS/043632 Safari/537.36 MicroMessenger/6.6.1.1220(0x26060135) NetType/WIFI Language/zh_CN miniProgram"
    static let unityUA = "UnityPlayer/2021.3.20f1 (UnityWebRequest/1.0, libcurl/7.84.0-DEV)"

    struct Ticket { let uuid: String; let imageURL: String }
    struct Credential { let openid: String; let accessToken: String; let unionId: String? }
    struct GameSession { let fpid: String; let sessionKey: String; let nickName: String }

    enum LoginError: LocalizedError {
        case message(String)
        var errorDescription: String? { switch self { case .message(let m): return m } }
    }

    enum PollState { case waiting, scanned, confirmed(String) }

    private static func decodeJSON(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func firstGroup(_ pattern: String, _ text: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }

    static func start() async throws -> Ticket {
        let chars = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        let state = (0..<12).map { _ in String(chars[Int.random(in: 0..<chars.count)]) }.joined()
        let urlStr = "https://open.weixin.qq.com/connect/app/qrconnect?appid=\(appId)&bundleid=\(bundleId)&scope=snsapi_base%2Csnsapi_userinfo%2Csnsapi_friend%2Csnsapi_message&state=\(state)"
        guard let url = URL(string: urlStr) else { throw LoginError.message("URL 错误") }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.setValue(wxUA, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        let html = String(data: data, encoding: .utf8) ?? ""
        guard let uuid = firstGroup("connect/qrcode/([0-9A-Za-z]{8,24})", html) else {
            throw LoginError.message("微信没有返回二维码（可能被限流，稍后再试）")
        }
        return Ticket(uuid: uuid, imageURL: "https://open.weixin.qq.com/connect/qrcode/\(uuid)")
    }

    static func poll(_ uuid: String) async throws -> PollState {
        let urlStr = "https://long.open.weixin.qq.com/connect/l/qrconnect?f=json&uuid=\(uuid)"
        guard let url = URL(string: urlStr) else { throw LoginError.message("URL 错误") }
        var req = URLRequest(url: url, timeoutInterval: 40)
        req.setValue(wxUA, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        let body = String(data: data, encoding: .utf8) ?? ""
        let errcode = firstGroup("wx_errcode[\"']?\\s*[=:]\\s*(\\d+)", body).flatMap { Int($0) }
        let code = firstGroup("wx_code[\"']?\\s*[=:]\\s*['\"]?([0-9A-Za-z_-]+)['\"]?", body)
        if errcode == 405, let c = code, !c.isEmpty { return .confirmed(c) }
        if errcode == 404 || errcode == 405 { return .scanned }
        return .waiting
    }

    static func exchangeCode(_ code: String) async throws -> Credential {
        let urlStr = "https://api.weixin.qq.com/sns/oauth2/access_token?appid=\(appId)&secret=\(appSecret)&code=\(code)&grant_type=authorization_code"
        guard let url = URL(string: urlStr) else { throw LoginError.message("URL 错误") }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.setValue(wxUA, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let json = decodeJSON(data), let openid = json["openid"] as? String, let token = json["access_token"] as? String, !openid.isEmpty, !token.isEmpty else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw LoginError.message("微信授权失败：\(String(body.prefix(120)))")
        }
        return Credential(openid: openid, accessToken: token, unionId: json["unionid"] as? String)
    }

    private static func sign(_ params: [String: String]) -> String {
        let src = params.keys.sorted().map { "\($0)=\(params[$0] ?? "")" }.joined(separator: "&")
        let key = SymmetricKey(data: Data(gameKey.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data(src.utf8), using: key)
        let hex = mac.map { String(format: "%02x", $0) }.joined()
        return Data(hex.utf8).base64EncodedString()
    }

    private static func encodeParam(_ s: String) -> String {
        var allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._*")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    static func deviceGuid() -> String {
        let key = "wjdr_device_guid"
        if let s = UserDefaults.standard.string(forKey: key), !s.isEmpty { return s }
        let s = UUID().uuidString
        UserDefaults.standard.set(s, forKey: key)
        return s
    }

    static func deviceAndroidId() -> String {
        let key = "wjdr_android_id"
        if let s = UserDefaults.standard.string(forKey: key), !s.isEmpty { return s }
        let s = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        UserDefaults.standard.set(s, forKey: key)
        return s
    }

    static func loginWithSns(_ cred: Credential) async throws -> GameSession {
        let guid = deviceGuid()
        var params: [String: String] = [
            "method": "login_with_sns",
            "service_name": "login_with_sns",
            "game_id": gameId,
            "domain": "funsdk",
            "game_version": gameVersion,
            "sdk_version": sdkVersion,
            "l": "zh_CN",
            "os": "android",
            "social_type": "wx",
            "platform_id": "wx:\(cred.openid)",
            "access_token": cred.accessToken,
            "require_bound_info": "true",
            "session_key": "",
            "android_id": deviceAndroidId(),
            "guid": guid,
            "origin_guid": guid
        ]
        if let u = cred.unionId, !u.isEmpty { params["union_id"] = u }
        let bodyStr = params.map { "\(encodeParam($0.key))=\(encodeParam($0.value))" }.joined(separator: "&")
        guard let url = URL(string: passport) else { throw LoginError.message("URL 错误") }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.httpMethod = "POST"
        req.setValue("FP \(gameId):\(sign(params))", forHTTPHeaderField: "Authorization")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue(unityUA, forHTTPHeaderField: "User-Agent")
        req.httpBody = Data(bodyStr.utf8)
        let (data, _) = try await URLSession.shared.data(for: req)
        let text = String(data: data, encoding: .utf8) ?? ""
        guard let json = decodeJSON(data) else { throw LoginError.message("通行证返回无法解析：\(String(text.prefix(120)))") }
        let error = (json["error"] as? Int) ?? 0
        if error != 0 {
            let dataObj = json["data"] as? [String: Any]
            let msg = (dataObj?["msg"] as? String) ?? String(text.prefix(120))
            throw LoginError.message("通行证错误 \(error)：\(msg)")
        }
        guard let dataObj = json["data"] as? [String: Any],
              let fpid = dataObj["fpid"] as? String, let sk = dataObj["session_key"] as? String,
              !fpid.isEmpty, !sk.isEmpty else {
            throw LoginError.message("通行证没有返回 fpid/session_key")
        }
        let social = dataObj["social_detail"] as? [String: Any]
        let wx = social?["wx"] as? [String: Any]
        let nick = (wx?["nick_name"] as? String) ?? (dataObj["nick_name"] as? String) ?? ""
        return GameSession(fpid: fpid, sessionKey: sk, nickName: nick)
    }
}
