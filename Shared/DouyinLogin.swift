import Foundation
import UIKit

enum DouyinLogin {
    static let appId = "ttcb0dbdb0543b8b2007"
    static let codeURL = "https://minigame.zijieapi.com/mgplatform/api/apps/v3/login"
    static let loginPage = "https://www.douyin.com/"
    static let pcUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"

    enum LoginError: LocalizedError {
        case message(String)
        var errorDescription: String? { switch self { case .message(let m): return m } }
    }

    struct GameSession { let fpid: String; let sessionKey: String; let nickName: String }

    static let openLoginJs = #"""
(() => {
  const vis = e => e.getClientRects().length && getComputedStyle(e).visibility !== 'hidden';
  const txt = e => (e.innerText || e.textContent || '').trim();
  const nodes = [...document.querySelectorAll('button,a,[role="button"],span,p,[data-e2e="login-button"],#header-login-button')];
  if (nodes.some(e => vis(e) && /扫码登录|验证码登录/.test(txt(e)))) return 'already';
  const hits = nodes.filter(e => vis(e) && txt(e) === '登录');
  if (hits.length) {
    hits.sort((a, b) => { const ra = a.getBoundingClientRect(), rb = b.getBoundingClientRect(); return ra.width * ra.height - rb.width * rb.height; });
    const leaf = hits[0];
    const target = leaf.closest('button,a,[role="button"]') || leaf;
    target.click();
    return 'clicked_login';
  }
  for (const sel of ['[data-e2e="login-button"]', '#header-login-button']) {
    const el = document.querySelector(sel);
    if (el) { el.click(); return 'clicked_sel'; }
  }
  return 'none';
})()
"""#

    static let openQrTabJs = #"""
(() => {
  const vis = e => e.getClientRects().length && getComputedStyle(e).visibility !== 'hidden';
  const txt = e => (e.innerText || e.textContent || '').trim();
  const nodes = [...document.querySelectorAll('span,div,a,button,li')];
  const qr = nodes.filter(e => vis(e) && /扫码登录|扫码/.test(txt(e)) && txt(e).length <= 8);
  if (qr.length) { qr[0].click(); return 'clicked'; }
  return 'none';
})()
"""#

    static let extractQrJs = #"""
(() => {
  const toImage = (e) => {
    const tag = (e.tagName || '').toLowerCase();
    if (tag === 'canvas') { try { return e.toDataURL('image/png'); } catch (err) {} }
    if (tag === 'img') {
      const direct = e.currentSrc || e.src || '';
      if (/^data:image\//.test(direct)) return direct;
      try {
        const c = document.createElement('canvas');
        const W = e.naturalWidth || e.width || 300;
        const H = e.naturalHeight || e.height || 300;
        c.width = W; c.height = H;
        c.getContext('2d').drawImage(e, 0, 0, W, H);
        const data = c.toDataURL('image/png');
        if (data && data.length > 100) return data;
      } catch (err) {}
      return direct;
    }
    return '';
  };
  for (const sel of [
    'div[data-e2e="qrcode-login-container"] img',
    'div[data-e2e="qrcode-login-container"] canvas',
    '.scan-login img',
    '[class*="qrcode"] img',
    'img[class*="qrcode" i]',
    'img[src*="qrcode" i]',
    'canvas[class*="qr" i]',
    'img[id*="qr" i]'
  ]) {
    const e = document.querySelector(sel);
    if (e) { const data = toImage(e); if (data) return data; }
  }
  const cands = [];
  const visible = (view, e) => {
    try {
      const st = view.getComputedStyle(e);
      if (!st || st.display === 'none' || st.visibility === 'hidden' || parseFloat(st.opacity) === 0) return false;
      const r = e.getBoundingClientRect();
      return r.width >= 48 && r.height >= 48;
    } catch (err) { return false; }
  };
  for (const e of document.querySelectorAll('img, canvas')) {
    if (!visible(window, e)) continue;
    const r = e.getBoundingClientRect();
    const w = r.width || 0, h = r.height || 0;
    if (w > 440 || h > 440 || Math.abs(w - h) > Math.max(8, w * 0.1)) continue;
    const cls = (e.className && e.className.baseVal) || e.className || '';
    const meta = (cls + ' ' + (e.id || '') + ' ' + (e.getAttribute('src') || '') + ' ' + (e.getAttribute('data-e2e') || '')).toLowerCase();
    let score = w;
    if (/(qr|qrcode|scan|login|二维码)/.test(meta)) score += 1000;
    cands.push({ e: e, score: score });
  }
  if (!cands.length) return '';
  cands.sort((a, b) => b.score - a.score);
  return toImage(cands[0].e);
})()
"""#

    static func extractSessionId(_ cookies: [HTTPCookie]) -> String? {
        for c in cookies where c.name == "sessionid" && c.value.count > 8 { return c.value }
        return nil
    }

    static func decodeQr(_ s: String) -> (UIImage?, String?) {
        if s.hasPrefix("data:image/"), let r = s.range(of: "base64,") {
            let b64 = String(s[r.upperBound...])
            if let d = Data(base64Encoded: b64), let img = UIImage(data: d) { return (img, nil) }
        }
        if s.hasPrefix("http") { return (nil, s) }
        return (nil, nil)
    }

    static func gameCode(sessionId: String) async throws -> String {
        let urlStr = "\(codeURL)?appid=\(appId)&aid=1128&device_platform=android&is_phone_auth=false"
        guard let url = URL(string: urlStr) else { throw LoginError.message("URL 错误") }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.setValue(sessionId, forHTTPHeaderField: "X-Tma-Host-Sessionid")
        req.setValue("0", forHTTPHeaderField: "X-Tma-Host-Deviceid")
        req.setValue(WxLogin.wxUA, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        let text = String(data: data, encoding: .utf8) ?? ""
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw LoginError.message("小游戏接口返回异常：\(String(text.prefix(120)))")
        }
        var code = (json["data"] as? [String: Any])?["code"] as? String ?? ""
        if code.isEmpty { code = json["code"] as? String ?? "" }
        if code.isEmpty { throw LoginError.message("小游戏授权未完成：\(String(text.prefix(160)))") }
        return code
    }

    static func loginWithCode(_ code: String) async throws -> GameSession {
        let guid = WxLogin.deviceGuid()
        let params: [String: String] = [
            "method": "login_with_sns",
            "service_name": "login_with_sns",
            "game_id": WxLogin.gameId,
            "domain": "funsdk",
            "game_version": WxLogin.gameVersion,
            "sdk_version": WxLogin.sdkVersion,
            "l": "zh_CN",
            "os": "android",
            "platform_id": "tt_mini:\(code)",
            "access_token": code,
            "minigame_scene_id": "",
            "bi_data": "",
            "social_type": "tt_mini_game",
            "session_key": "",
            "android_id": WxLogin.deviceAndroidId(),
            "guid": guid,
            "origin_guid": guid
        ]
        let bodyStr = params.map { "\(WxLogin.encodeParam($0.key))=\(WxLogin.encodeParam($0.value))" }.joined(separator: "&")
        guard let url = URL(string: WxLogin.passport) else { throw LoginError.message("URL 错误") }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.httpMethod = "POST"
        req.setValue("FP \(WxLogin.gameId):\(WxLogin.sign(params))", forHTTPHeaderField: "Authorization")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue(WxLogin.unityUA, forHTTPHeaderField: "User-Agent")
        req.httpBody = Data(bodyStr.utf8)
        let (data, _) = try await URLSession.shared.data(for: req)
        let text = String(data: data, encoding: .utf8) ?? ""
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw LoginError.message("通行证返回无法解析：\(String(text.prefix(120)))")
        }
        let error = (json["error"] as? Int) ?? 0
        if error != 0 {
            let msg = ((json["data"] as? [String: Any])?["msg"] as? String) ?? String(text.prefix(120))
            throw LoginError.message("通行证错误 \(error)：\(msg)")
        }
        guard let dataObj = json["data"] as? [String: Any],
              let fpid = dataObj["fpid"] as? String, let sk = dataObj["session_key"] as? String,
              !fpid.isEmpty, !sk.isEmpty else {
            throw LoginError.message("通行证没有返回 fpid/session_key")
        }
        let social = dataObj["social_detail"] as? [String: Any]
        let tt = social?["tt"] as? [String: Any]
        let nick = (tt?["nick_name"] as? String) ?? (dataObj["nick_name"] as? String) ?? ""
        return GameSession(fpid: fpid, sessionKey: sk, nickName: nick)
    }
}
