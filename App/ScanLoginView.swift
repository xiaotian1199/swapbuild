import SwiftUI

struct ScanLoginView: View {
    var onDone: (String, String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var ticket: WxLogin.Ticket?
    @State private var status = "正在获取二维码…"
    @State private var finished = false
    @State private var running = true

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                Text("微信扫码上号").font(.headline).padding(.top, 8)
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(Color.white)
                    if let t = ticket, let url = URL(string: t.imageURL) {
                        AsyncImage(url: url) { img in
                            img.resizable().interpolation(.none).scaledToFit()
                        } placeholder: { ProgressView() }
                        .padding(8)
                    } else {
                        ProgressView()
                    }
                }
                .frame(width: 250, height: 250)
                Text(status).font(.footnote).foregroundColor(.secondary).multilineTextAlignment(.center).padding(.horizontal)
                Text("请用另一台手机的微信扫一扫；长按识别不会触发扫码登录。")
                    .font(.caption2).foregroundColor(.secondary).multilineTextAlignment(.center).padding(.horizontal)
                Button(finished ? "关闭" : "取消") { running = false; dismiss() }
                    .buttonStyle(.bordered).padding(.top, 4)
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled(!finished)
        .onAppear { Task { await run() } }
        .onDisappear { running = false }
    }

    @MainActor
    private func run() async {
        do {
            let t = try await WxLogin.start()
            ticket = t
            status = "等待扫码…"
            let deadline = Date().addingTimeInterval(270)
            while running && Date() < deadline {
                let st = try await WxLogin.poll(t.uuid)
                switch st {
                case .waiting:
                    status = "等待扫码…"
                case .scanned:
                    status = "已扫码，请在手机上点确认登录"
                case .confirmed(let code):
                    status = "已确认，正在获取登录状态…"
                    let cred = try await WxLogin.exchangeCode(code)
                    status = "正在换取游戏登录状态…"
                    let sess = try await WxLogin.loginWithSns(cred)
                    status = "成功：\(sess.fpid)"
                    finished = true
                    onDone(sess.fpid, sess.sessionKey, sess.nickName)
                    dismiss()
                    return
                }
            }
            if running { status = "二维码已超时，请关闭后重试" }
        } catch {
            status = "失败：" + error.localizedDescription
        }
    }
}
