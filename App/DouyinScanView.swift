import SwiftUI
import WebKit

private final class WebViewHolder: ObservableObject {
    @Published var webView: WKWebView?
}

private struct WebViewHost: UIViewRepresentable {
    let holder: WebViewHolder
    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.customUserAgent = DouyinLogin.pcUA
        wv.load(URLRequest(url: URL(string: DouyinLogin.loginPage)!))
        DispatchQueue.main.async { holder.webView = wv }
        return wv
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct DouyinScanView: View {
    var onDone: (String, String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var holder = WebViewHolder()
    @State private var status = "正在打开抖音登录页…"
    @State private var qrImage: UIImage?
    @State private var qrURL: String?
    @State private var finished = false
    @State private var running = true

    var body: some View {
        NavigationView {
            VStack(spacing: 14) {
                Text("抖音扫码上号").font(.headline).padding(.top, 8)
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(Color.white)
                    if let img = qrImage {
                        Image(uiImage: img).resizable().interpolation(.none).scaledToFit().padding(8)
                    } else if let u = qrURL, let url = URL(string: u) {
                        AsyncImage(url: url) { im in
                            im.resizable().interpolation(.none).scaledToFit()
                        } placeholder: { ProgressView() }
                        .padding(8)
                    } else {
                        ProgressView()
                    }
                }
                .frame(width: 250, height: 250)
                Text(status).font(.footnote).foregroundColor(.secondary).multilineTextAlignment(.center).padding(.horizontal)
                Text("请用另一台手机的抖音扫一扫并确认登录").font(.caption2).foregroundColor(.secondary).multilineTextAlignment(.center)
                Button(finished ? "关闭" : "取消") { running = false; dismiss() }.buttonStyle(.bordered)
            }
            .background(
                WebViewHost(holder: holder)
                    .frame(width: 4, height: 4)
                    .opacity(0.02)
            )
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled(!finished)
        .onAppear { Task { await run() } }
        .onDisappear { running = false }
    }

    private func eval(_ wv: WKWebView, _ code: String) async -> Any? {
        await withCheckedContinuation { cont in
            wv.evaluateJavaScript(code) { res, _ in cont.resume(returning: res) }
        }
    }

    private func cookies(_ wv: WKWebView) async -> [HTTPCookie] {
        await withCheckedContinuation { cont in
            wv.configuration.websiteDataStore.httpCookieStore.getAllCookies { list in cont.resume(returning: list) }
        }
    }

    @MainActor
    private func run() async {
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        let deadline = Date().addingTimeInterval(300)
        var lastQr = ""
        var step = 0
        while running && Date() < deadline {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let wv = holder.webView else { continue }
            step += 1
            if step % 2 == 1 {
                _ = await eval(wv, DouyinLogin.openLoginJs)
                try? await Task.sleep(nanoseconds: 800_000_000)
                _ = await eval(wv, DouyinLogin.openQrTabJs)
            }
            if let q = await eval(wv, DouyinLogin.extractQrJs) as? String, !q.isEmpty, q != lastQr {
                lastQr = q
                let (img, url) = DouyinLogin.decodeQr(q)
                qrImage = img
                qrURL = url
                if img != nil || url != nil { status = "请用抖音 App 扫码并确认" }
            }
            let list = await cookies(wv)
            if let sid = DouyinLogin.extractSessionId(list) {
                status = "已确认，正在换取小游戏 code…"
                do {
                    let code = try await DouyinLogin.gameCode(sessionId: sid)
                    status = "正在换取游戏登录状态…"
                    let sess = try await DouyinLogin.loginWithCode(code)
                    status = "成功：\(sess.fpid)"
                    finished = true
                    onDone(sess.fpid, sess.sessionKey, sess.nickName)
                    dismiss()
                    return
                } catch {
                    status = "失败：" + error.localizedDescription
                    break
                }
            }
        }
        if running && !finished { status = "超时或未完成，请关闭后重试" }
    }
}
