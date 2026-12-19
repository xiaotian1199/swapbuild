import SwiftUI
import Combine
import UIKit
import UniformTypeIdentifiers

struct ContentView: View {
    @AppStorage("healEnabled") private var healEnabled = false
    @AppStorage("healBatch") private var healBatch = 200
    @AppStorage("healInterval") private var healInterval = 200
    @AppStorage("trainEnabled") private var trainEnabled = false
    @AppStorage("trainBatch") private var trainBatch = 200
    @AppStorage("trainInterval") private var trainInterval = 200
    @AppStorage("trainType") private var trainType = 0
    @AppStorage("trainTier") private var trainTier = 10
    @AppStorage("useDiamond") private var useDiamond = false
    @AppStorage("openGameStatus") private var openGameStatus = ""
    @AppStorage("switchEnabled") private var switchEnabled = true
    @AppStorage("marchSpeedEnabled") private var marchSpeedEnabled = false
    @AppStorage("marchSpeedIntervalMs") private var marchSpeedIntervalMs = 1000
    @AppStorage("marchSpeedUseDiamond") private var marchSpeedUseDiamond = true
    @AppStorage("moveCityMode") private var moveCityMode = 0
    @AppStorage("moveCityKid") private var moveCityKid = 0
    @AppStorage("moveCityX") private var moveCityX = 0
    @AppStorage("moveCityY") private var moveCityY = 0
    @AppStorage("moveCityCmd") private var moveCityCmd = 0
    @AppStorage("moveCityAt") private var moveCityAt = 0.0
    @AppStorage("moveCityEnabled") private var moveCityEnabled = true
    @AppStorage("swapEnabled") private var swapEnabled = false
    @AppStorage("swapHeads") private var swapHeads = ""
    @AppStorage("swapTargetType") private var swapTargetType = 0
    @AppStorage("swapX") private var swapX = 0
    @AppStorage("swapY") private var swapY = 0
    @AppStorage("swapFlagAbbr") private var swapFlagAbbr = ""
    @State private var status = "未连接"
    @State private var logText = ""
    @State private var logCopied = false
    @State private var logFilter = ""
    @State private var crashDiagText = ""
    @State private var loginJSON = ""
    @State private var loginSaved = ""
    @State private var statusHistory: [String] = []
    @State private var healBatchText = ""
    @State private var healIntervalText = ""
    @State private var trainBatchText = ""
    @State private var trainIntervalText = ""
    @State private var marchIntervalText = ""
    @State private var moveKidText = ""
    @State private var moveXText = ""
    @State private var moveYText = ""
    @State private var swapXText = ""
    @State private var swapYText = ""
    @State private var moveAlert = ""
    @State private var showMoveAlert = false
    @State private var moveDate = Date().addingTimeInterval(60)
    @State private var moveSecond = 0
    @State private var nowDate = Date()
    @State private var selectedTab = 2
    @State private var accounts: [TokenStore.Account] = []
    @State private var activeAccount = ""
    @State private var showTokens = false
    @State private var showRemarkAlert = false
    @State private var remarkTarget = ""
    @State private var remarkText = ""
    @State private var showScanLogin = false
    @State private var showDouyinLogin = false
    @State private var showTokenSheet = false
    @State private var showExportSheet = false
    @State private var showImportPicker = false
    @State private var pendingImportText = ""
    @State private var showImportPassword = false
    @State private var backupMsg = ""
    @State private var groupFilter = "全部"
    @State private var accountQuery = ""
    @State private var showGroupEdit = false
    @State private var groupTarget = ""
    @State private var groupEditValue = ""
    @State private var selecting = false
    @State private var selectedSet: Set<String> = []
    @State private var showBatchGroup = false
    @State private var showBatchDeleteConfirm = false

    private let numberFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .none
        return f
    }()

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                currentPage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                tabBar
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(
            ZStack {
                Image("AppBg").resizable().scaledToFill().ignoresSafeArea()
                Color.black.opacity(0.10).ignoresSafeArea()
            }
        )
        .onChange(of: healEnabled) { v in
            if v && trainEnabled { trainEnabled = false }
        }
        .onChange(of: trainEnabled) { v in
            if v && healEnabled { healEnabled = false }
        }
        .onChange(of: switchEnabled) { _ in
            TunnelManager.shared.pushConfig()
        }
        .onChange(of: marchSpeedEnabled) { _ in
            TunnelManager.shared.pushConfig()
        }
        .onChange(of: marchSpeedIntervalMs) { _ in
            TunnelManager.shared.pushConfig()
        }
        .onChange(of: marchSpeedUseDiamond) { _ in
            TunnelManager.shared.pushConfig()
        }
        .onChange(of: moveCityEnabled) { _ in
            TunnelManager.shared.pushConfig()
        }
        .onChange(of: swapEnabled) { _ in
            TunnelManager.shared.pushConfig()
        }
        .onChange(of: swapHeads) { _ in
            TunnelManager.shared.pushConfig()
        }
        .onChange(of: swapTargetType) { _ in
            TunnelManager.shared.pushConfig()
        }
        .onChange(of: swapX) { _ in
            TunnelManager.shared.pushConfig()
        }
        .onChange(of: swapY) { _ in
            TunnelManager.shared.pushConfig()
        }
        .onChange(of: swapFlagAbbr) { _ in
            TunnelManager.shared.pushConfig()
        }
        .onAppear {
            KeyboardDismisser.shared.install()
            if let saved = TokenStore.load() { loginSaved = "已保存 account=\(saved["account"] ?? "")" }
            accounts = TokenStore.accounts()
            activeAccount = TokenStore.activeAccountId() ?? ""
            UITableView.appearance().backgroundColor = .clear
            UITableViewCell.appearance().backgroundColor = .clear
            UICollectionViewCell.appearance().backgroundColor = .clear
            UICollectionView.appearance().backgroundColor = .clear
            healBatchText = "\(healBatch)"
            healIntervalText = "\(healInterval)"
            trainBatchText = "\(trainBatch)"
            trainIntervalText = "\(trainInterval)"
            marchIntervalText = "\(marchSpeedIntervalMs)"
            moveKidText = "\(moveCityKid)"
            moveXText = "\(moveCityX)"
            moveYText = "\(moveCityY)"
            swapXText = "\(swapX)"
            swapYText = "\(swapY)"
            refreshStatus()
        }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            refreshStatus()
            nowDate = Date()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in VideoBackgroundView.resume() }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { hideKeyboard() }
            }
        }
        .onOpenURL { url in handleIncoming(url) }
        .sheet(isPresented: $showImportPassword) {
            PasswordPromptView(title: "输入备份密码") { pwd in doImport(pwd: pwd) }
        }
    }

    private func saveLogin() {
        let s = loginJSON.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.contains("----") {
            let parts = s.components(separatedBy: "----")
            guard parts.count >= 2, !parts[0].isEmpty, !parts[1].isEmpty else {
                loginSaved = "格式应为：账号----sdkToken"
                return
            }
            let acct = parts[0].trimmingCharacters(in: .whitespaces)
            let tok = parts[1].trimmingCharacters(in: .whitespaces)
            guard acct.rangeOfCharacter(from: CharacterSet.decimalDigits.inverted) == nil, !acct.isEmpty, tok.count >= 12 else {
                loginSaved = "账号需为数字，token 需 12 位以上"
                return
            }
            var list = TokenStore.accounts()
            if let idx = list.firstIndex(where: { $0.account == acct }) {
                list[idx].sdkToken = tok
            } else {
                list.append(TokenStore.Account(account: acct, sdkToken: tok, remark: ""))
            }
            TokenStore.saveAccounts(list)
            TokenStore.setActive(acct)
            accounts = list
            activeAccount = acct
            loginSaved = "已添加并启用账号 \(acct)，重开游戏后生效"
            return
        }
        guard let a = s.firstIndex(of: "{"), let b = s.lastIndex(of: "}"), a < b else {
            loginSaved = "请粘贴 loginauth 日志行（含 {...}）"
            return
        }
        let js = String(s[a...b])
        guard let d = js.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            loginSaved = "解析失败"
            return
        }
        var clean: [String: Any] = [:]
        for (k, v) in obj {
            if let n = v as? NSNumber { clean[k] = n; continue }
            clean[k] = v
        }
        TokenStore.save(clean)
        if let acct = clean["account"] as? String, let tok = clean["sdkToken"] as? String, !acct.isEmpty, !tok.isEmpty {
            var list = TokenStore.accounts()
            if let idx = list.firstIndex(where: { $0.account == acct }) {
                list[idx].sdkToken = tok
            } else {
                list.append(TokenStore.Account(account: acct, sdkToken: tok, remark: ""))
            }
            TokenStore.saveAccounts(list)
            TokenStore.setActive(acct)
            accounts = list
            activeAccount = acct
        }
        loginSaved = "已添加并启用账号 \(clean["account"] ?? "")，重开游戏后生效"
    }

    private func addTokenAccount(_ acct: String, _ tok: String) {
        var list = TokenStore.accounts()
        if let idx = list.firstIndex(where: { $0.account == acct }) {
            list[idx].sdkToken = tok
        } else {
            list.append(TokenStore.Account(account: acct, sdkToken: tok, remark: ""))
        }
        TokenStore.saveAccounts(list)
        TokenStore.setActive(acct)
        accounts = list
        activeAccount = acct
        loginSaved = "已添加并启用账号 \(acct)，重开游戏后生效"
    }

    private var groupNames: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for a in accounts {
            if let g = a.group, !g.isEmpty, !seen.contains(g) {
                seen.insert(g)
                out.append(g)
            }
        }
        return out.sorted()
    }

    private var effectiveGroupFilter: String {
        if groupFilter == "全部" || groupFilter == "未分组" { return groupFilter }
        return groupNames.contains(groupFilter) ? groupFilter : "全部"
    }

    private var filteredAccounts: [TokenStore.Account] {
        let f = effectiveGroupFilter
        var list = accounts
        if f == "未分组" { list = list.filter { ($0.group ?? "").isEmpty } }
        else if f != "全部" { list = list.filter { ($0.group ?? "") == f } }
        let q = accountQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            list = list.filter {
                $0.account.lowercased().contains(q)
                    || $0.remark.lowercased().contains(q)
                    || ($0.group ?? "").lowercased().contains(q)
            }
        }
        return list
    }

    private var groupedRows: [(String?, TokenStore.Account)] {
        let list = filteredAccounts
        if effectiveGroupFilter != "全部" {
            return list.sorted { $0.account < $1.account }.map { (nil, $0) }
        }
        let sorted = list.sorted { a, b in
            let ga = a.group ?? "", gb = b.group ?? ""
            if ga == gb { return a.account < b.account }
            return ga < gb
        }
        var titles = Set<String>()
        for a in sorted {
            titles.insert((a.group ?? "").isEmpty ? "未分组" : (a.group ?? ""))
        }
        let showHeaders = titles.count >= 2
        var out: [(String?, TokenStore.Account)] = []
        var last: String? = nil
        for a in sorted {
            let title = (a.group ?? "").isEmpty ? "未分组" : (a.group ?? "")
            if showHeaders && last != title { out.append((title, a)); last = title } else { out.append((nil, a)) }
        }
        return out
    }

    private func filterChip(_ name: String) -> some View {
        Button { groupFilter = name } label: {
            Text(name)
                .font(.caption2)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(groupFilter == name ? Color.blue.opacity(0.6) : Color.white.opacity(0.12))
                .foregroundColor(.white)
                .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }

    private func applyGroup(_ name: String) {
        let g = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var list = TokenStore.accounts()
        if let idx = list.firstIndex(where: { $0.account == groupTarget }) {
            list[idx].group = g.isEmpty ? nil : g
            TokenStore.saveAccounts(list)
            accounts = list
        }
    }

    @ViewBuilder
    private func accountInfo(_ a: TokenStore.Account) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(a.remark.isEmpty ? "账号 \(a.account)" : a.remark)
                    .font(.system(size: 15, weight: .semibold))
                if a.account == activeAccount {
                    Text("使用中").font(.caption2).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.green.opacity(0.28)).cornerRadius(4)
                }
                if let sc = a.social, !sc.isEmpty {
                    Text(socialLabel(sc)).font(.caption2).padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.blue.opacity(0.22)).cornerRadius(4)
                }
            }
            if !a.remark.isEmpty {
                Text(a.account).font(.caption2).foregroundColor(.secondary)
            }
            Text(showTokens ? a.sdkToken : maskToken(a.sdkToken))
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.secondary)
                .lineLimit(1).truncationMode(.middle)
        }
    }

    private func toggleSelect(_ account: String) {
        if selectedSet.contains(account) { selectedSet.remove(account) } else { selectedSet.insert(account) }
    }

    private func toggleSelectAll() {
        let visible = Set(filteredAccounts.map { $0.account })
        if !visible.isEmpty && visible.isSubset(of: selectedSet) {
            selectedSet.subtract(visible)
        } else {
            selectedSet.formUnion(visible)
        }
    }

    private func applyGroupToSelected(_ g: String) {
        guard !selectedSet.isEmpty else { return }
        let name = g.trimmingCharacters(in: .whitespacesAndNewlines)
        var list = TokenStore.accounts()
        for i in list.indices where selectedSet.contains(list[i].account) {
            list[i].group = name.isEmpty ? nil : name
        }
        TokenStore.saveAccounts(list)
        accounts = list
    }

    private func deleteSelected() {
        guard !selectedSet.isEmpty else { return }
        let removed = selectedSet
        let list = TokenStore.accounts().filter { !removed.contains($0.account) }
        TokenStore.saveAccounts(list)
        if !activeAccount.isEmpty && removed.contains(activeAccount) {
            TokenStore.setActive("")
            activeAccount = ""
        }
        accounts = list
        selectedSet.removeAll()
        selecting = false
    }

    private func socialLabel(_ s: String) -> String {
        let v = s.lowercased()
        if v.contains("wx") || v.contains("wechat") || v.contains("weixin") { return "微信" }
        if v.contains("tt") || v.contains("dy") || v.contains("douyin") { return "抖音" }
        return s
    }

    private func addScannedAccount(fpid: String, token: String, nick: String, social: String) {
        var list = TokenStore.accounts()
        if let idx = list.firstIndex(where: { $0.account == fpid }) {
            list[idx].sdkToken = token
            list[idx].social = social
            if list[idx].remark.isEmpty && !nick.isEmpty { list[idx].remark = nick }
        } else {
            list.append(TokenStore.Account(account: fpid, sdkToken: token, remark: nick, social: social))
        }
        TokenStore.saveAccounts(list)
        TokenStore.setActive(fpid)
        accounts = list
        activeAccount = fpid
        loginSaved = "扫码成功（\(socialLabel(social))），已启用账号 \(fpid)"
    }

    private func handleIncoming(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        if let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) {
            pendingImportText = text
            showImportPassword = true
        } else {
            backupMsg = "读取文件失败"
        }
    }

    private func doExport(_ picked: [TokenStore.Account], _ pwd: String, _ name: String) {
        guard pwd.count >= 6 else { backupMsg = "密码至少 6 位"; return }
        guard !picked.isEmpty else { backupMsg = "请至少选择一个账号"; return }
        backupMsg = "正在加密导出…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let text = try AccountBackup.exportPayload(picked, password: pwd)
                let fname = name.hasSuffix(".wjdrpkg") ? name : name + ".wjdrpkg"
                let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(fname)
                try text.write(to: url, atomically: true, encoding: .utf8)
                DispatchQueue.main.async {
                    backupMsg = "已导出 \(picked.count) 个账号：\(fname)"
                    shareFile(url)
                }
            } catch {
                DispatchQueue.main.async { backupMsg = "导出失败：" + error.localizedDescription }
            }
        }
    }

    private func shareFile(_ url: URL) {
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let root = scene.windows.first?.rootViewController {
            root.present(vc, animated: true)
        }
    }

    private func handleImportPick(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let e):
            backupMsg = "选择文件失败：" + e.localizedDescription
        case .success(let url):
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) {
                pendingImportText = text
                showImportPassword = true
            } else {
                backupMsg = "读取文件失败"
            }
        }
    }

    private func doImport(pwd: String) {
        if pendingImportText.hasPrefix("TMFACCOUNTS1") {
            backupMsg = "暂不支持 .tmfaccounts，请导出 .wjdrpkg 再导入"
            return
        }
        guard pwd.count >= 6 else { backupMsg = "密码至少 6 位"; return }
        backupMsg = "正在解密导入…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let imported = try AccountBackup.importAccounts(pendingImportText, password: pwd)
                var list = TokenStore.accounts()
                var wx = 0, dy = 0
                for im in imported {
                    let lab = socialLabel(im.social ?? "")
                    if lab == "微信" { wx += 1 } else if lab == "抖音" { dy += 1 }
                    if let idx = list.firstIndex(where: { $0.account == im.account }) {
                        list[idx].sdkToken = im.sdkToken
                        if let sc = im.social, !sc.isEmpty { list[idx].social = sc }
                        if (list[idx].group ?? "").isEmpty, let g = im.group, !g.isEmpty { list[idx].group = g }
                        if list[idx].remark.isEmpty { list[idx].remark = im.remark }
                    } else {
                        list.append(im)
                    }
                }
                TokenStore.saveAccounts(list)
                DispatchQueue.main.async {
                    accounts = list
                    backupMsg = "已导入 \(imported.count) 个账号（微信 \(wx)，抖音 \(dy)）"
                }
            } catch {
                DispatchQueue.main.async { backupMsg = "导入失败（密码错误或文件损坏）" }
            }
        }
    }

    private func switchAccount(_ a: TokenStore.Account) {
        TokenStore.setActive(a.account)
        activeAccount = a.account
        loginSaved = "已使用账号 \(a.account)，重开游戏后生效"
    }

    private func deleteAccount(_ a: TokenStore.Account) {
        var list = TokenStore.accounts()
        list.removeAll { $0.account == a.account }
        TokenStore.saveAccounts(list)
        if activeAccount == a.account { activeAccount = "" }
        accounts = list
    }

    private func saveRemark() {
        var list = TokenStore.accounts()
        if let i = list.firstIndex(where: { $0.account == remarkTarget }) {
            list[i].remark = remarkText.trimmingCharacters(in: .whitespacesAndNewlines)
            TokenStore.saveAccounts(list)
            accounts = list
        }
    }

    private func maskToken(_ t: String) -> String {
        if t.count <= 10 { return String(t.prefix(2)) + "****" + String(t.suffix(2)) }
        return String(t.prefix(4)) + String(repeating: "*", count: max(4, t.count - 8)) + String(t.suffix(4))
    }

    private func buildCrashDiag(_ text: String) -> String {
        let lines = text.split(separator: "\n").map(String.init)
        guard !lines.isEmpty else { return "暂无隧道日志（VPN 未启动过或日志为空）" }
        var startIdx = 0
        for (i, l) in lines.enumerated() where l.contains("startTunnel") { startIdx = i }
        let seg = Array(lines[startIdx...])
        let keys = ["startTunnel", "30101", "game connection", "game proxy", "loginauth", "rewritten", "closed", "provider消息"]
        var out: [String] = ["---- 闪退诊断（最近一次 VPN 启动起） ----", "日志总行数: \(lines.count)"]
        var matched = 0
        for l in seg {
            if keys.contains(where: { l.contains($0) }) {
                if l.contains("JSON:") {
                    let head = l.components(separatedBy: "JSON:").first ?? l
                    out.append(head + "JSON:(数据已隐藏)")
                } else {
                    out.append(String(l.prefix(240)))
                }
                matched += 1
                if matched >= 200 { break }
            }
        }
        out.append(matched == 0 ? "没有发现 30101 / loginauth 事件 → 游戏可能在连接服务器前就闪退" : "已找到 \(matched) 条关键事件")
        if let last = seg.last { out.append("---- 末尾: " + String(last.prefix(160))) }
        return out.joined(separator: "\n")
    }

    private func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    @ViewBuilder
    private func pageWithTitle<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.largeTitle).bold()
                .padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 2)
            content()
        }
        .padding(.bottom, 118)
    }

    @ViewBuilder
    private func form<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if #available(iOS 16.0, *) {
            Form { content().listRowBackground(Rectangle().fill(Material.ultraThinMaterial).overlay(Rectangle().fill(Color.white.opacity(0.10)))) }.scrollContentBackground(.hidden).scrollDismissesKeyboard(.immediately)
        } else {
            Form { content().listRowBackground(Rectangle().fill(Material.ultraThinMaterial).overlay(Rectangle().fill(Color.white.opacity(0.10)))) }
        }
    }

    private var statusColor: Color {
        if status.contains("已连接") { return .green }
        if status.contains("连接中") || status.contains("重连") || status.contains("断开中") { return .orange }
        if status.contains("失败") || status.contains("无效") || status.contains("未知") { return .red }
        return .gray
    }

    private var statusText: String {
        if status == "未连接" { return "未连接" }
        if status.contains("已连接") { return "已连接" }
        return status
    }

    private var bottomBar: some View {
                VStack(spacing: 0) {
                    Divider()
                    HStack(spacing: 6) {
                        Circle().fill(statusColor).frame(width: 10, height: 10)
                        Text(statusText)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(statusColor)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(statusColor.opacity(0.18))
                    .cornerRadius(16)
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(statusColor.opacity(0.7), lineWidth: 1))
                    .padding(.top, 8)
                    HStack(spacing: 12) {
                        Button(action: startTunnel) {
                            Label("启动", systemImage: "play.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        Button(action: stopTunnel) {
                            Label("停止", systemImage: "stop.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
#if !LOGIN_ONLY
                    HStack(spacing: 8) {
                        Button("应用参数") {
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                            TunnelManager.shared.pushConfig()
                        }
                            .buttonStyle(.bordered)
                            .font(.caption)
                        Text("生效：治疗 \(healBatch)/\(healInterval)ms · 训练 \(trainBatch)/\(trainInterval)ms")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
#endif
                    Text("启动后会先连 VPN、再打开游戏，等游戏加载/重新连接后自动开始")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .padding(.bottom, 6)
                }
                .padding(.bottom, 16)
            }

    private var shownLogTail: String {
        let s = shownLog
        let lines = s.split(separator: "\n", omittingEmptySubsequences: false)
        if lines.count <= 400 { return s }
        return "…（仅显示最后 400 行，共 " + "\(lines.count)" + " 行，导出为完整日志）\n" + lines.suffix(400).joined(separator: "\n")
    }

    private var shownLog: String {
        if logFilter.isEmpty {
            return logText.isEmpty ? "（空）" : logText
        }
        let lines = logText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let f = logFilter.lowercased()
        let hit = lines.filter { $0.lowercased().contains(f) }
        return hit.isEmpty ? "（无匹配）" : hit.joined(separator: "\n")
    }

    private func refreshStatus() {
        TunnelManager.shared.queryStatus { s in
            DispatchQueue.main.async {
                if s != status {
                    let f = DateFormatter()
                    f.dateFormat = "HH:mm:ss"
                    statusHistory.append(f.string(from: Date()) + " " + s)
                    status = s
                }
            }
        }
    }

    private var healPage: some View {
        form {
            Section {
                Text("治疗参数").font(.footnote).foregroundColor(.secondary)
                Toggle("自动治疗", isOn: $healEnabled)
                HStack {
                    Text("每批治疗数量")
                    Spacer()
                    TextField("", text: $healBatchText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                        .onChange(of: healBatchText) { v in
                            if let n = Int(v) { healBatch = max(1, min(100000, n)) }
                        }
                    Text("次")
                }
                Text("范围 1–100000").font(.caption).foregroundColor(.secondary)
                HStack {
                    Text("治疗间隔")
                    Spacer()
                    TextField("", text: $healIntervalText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                        .onChange(of: healIntervalText) { v in
                            if let n = Int(v) { healInterval = max(100, n) }
                        }
                    Text("ms")
                }
                Text("最小 100 ms").font(.caption).foregroundColor(.secondary)
            }
        }
    }

    private var bjTZ: TimeZone { TimeZone(identifier: "Asia/Shanghai") ?? .current }

    private var bjFormatter: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = bjTZ
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }

    private var moveSelectedDate: Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = bjTZ
        var comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: moveDate)
        comps.second = max(0, min(59, moveSecond))
        return cal.date(from: comps) ?? moveDate.addingTimeInterval(Double(moveSecond))
    }

    private var moveSelectedText: String { bjFormatter.string(from: moveSelectedDate) }

    private func confirmMoveCityTime() {
        let target = moveSelectedDate
        let ts = target.timeIntervalSince1970
        let now = Date().timeIntervalSince1970
        if ts <= now + 1.0 {
            moveAlert = "请选择晚于现在的时间（当前北京时间 \(bjFormatter.string(from: Date()))）"
            showMoveAlert = true
            return
        }
        moveCityAt = ts
        moveCityCmd += 1
        TunnelManager.shared.pushConfig()
        moveAlert = "成功设置：将在 \(bjFormatter.string(from: target))（北京时间）执行高迁"
        showMoveAlert = true
    }

    private var marchPage: some View {
        form {
            Section {
                Toggle("自动行军加速", isOn: $marchSpeedEnabled)
                Toggle("道具用完用钻石购买", isOn: $marchSpeedUseDiamond)
            }
        }
    }

    private var moveCityPage: some View {
        form {
            Section {
                Toggle("高迁", isOn: $moveCityEnabled)
                Picker("模式", selection: $moveCityMode) {
                    Text("自动").tag(0)
                    Text("当前王国").tag(1)
                    Text("角色本国").tag(2)
                    Text("跨服(虫洞)").tag(3)
                }
                HStack { Text("目标王国 kid"); Spacer(); TextField("", text: $moveKidText).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 90).onChange(of: moveKidText) { v in if let n = Int(v) { moveCityKid = n } } }
                HStack { Text("坐标 X"); Spacer(); TextField("", text: $moveXText).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 90).onChange(of: moveXText) { v in if let n = Int(v) { moveCityX = n } } }
                HStack { Text("坐标 Y"); Spacer(); TextField("", text: $moveYText).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 90).onChange(of: moveYText) { v in if let n = Int(v) { moveCityY = n } } }
                DatePicker("日期时间", selection: $moveDate, displayedComponents: [.date, .hourAndMinute])
                    .environment(\.timeZone, bjTZ)
                Picker("秒", selection: $moveSecond) {
                    ForEach(0..<60, id: \.self) { sv in Text(String(format: "%02d", sv)).tag(sv) }
                }
                Button {
                    confirmMoveCityTime()
                } label: {
                    Text("确认时间")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!moveCityEnabled)
                .alert("时间高迁", isPresented: $showMoveAlert) {
                    Button("好", role: .cancel) { }
                } message: { Text(moveAlert) }
                Text("点确认时间后按所选时间到点发送；期间保持 VPN 开启、游戏在线。")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            Section {
                Toggle("抢换防", isOn: $swapEnabled)
                TextField("车头 UID（逗号/空格分隔）", text: $swapHeads)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .keyboardType(.numbersAndPunctuation)
                Picker("目标", selection: $swapTargetType) {
                    Text("坐标 X/Y").tag(0)
                    Text("王城").tag(1)
                    Text("联盟旗帜").tag(2)
                }
                if swapTargetType == 0 {
                    HStack { Text("目标 X"); Spacer(); TextField("", text: $swapXText).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 90).onChange(of: swapXText) { v in if let n = Int(v) { swapX = n } } }
                    HStack { Text("目标 Y"); Spacer(); TextField("", text: $swapYText).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 90).onChange(of: swapYText) { v in if let n = Int(v) { swapY = n } } }
                }
                if swapTargetType == 2 {
                    HStack { Text("联盟简称"); Spacer(); TextField("", text: $swapFlagAbbr).autocorrectionDisabled().textInputAutocapitalization(.never).multilineTextAlignment(.trailing) }
                }
                Text("查看驻防里有没有车头（按上面 UID 名单），没有就给前往该目标的自己行军加速；日志看 swap watch/defense/speed。")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
        }
    }

    @ViewBuilder
    private var currentPage: some View {
        switch selectedTab {
#if !LOGIN_ONLY
        case 0:
            pageWithTitle("治疗") { healPage }
                .background(BackgroundLayer())
                .overlay(alignment: .bottom) { bottomBar }
        case 1:
            pageWithTitle("练兵") { trainPage }
                .background(BackgroundLayer())
                .overlay(alignment: .bottom) { bottomBar }
#endif
        case 2:
            pageWithTitle("上号") { accountPage }
                .background(BackgroundLayer())
                .overlay(alignment: .bottom) { bottomBar }
        case 3:
            pageWithTitle("行军") { marchPage }
                .background(BackgroundLayer())
                .overlay(alignment: .bottom) { bottomBar }
        case 4:
            pageWithTitle("高迁") { moveCityPage }
                .background(BackgroundLayer())
                .overlay(alignment: .bottom) { bottomBar }
#if !LOGIN_ONLY
        case 5:
            pageWithTitle("设置") { settingsPage }
                .background(BackgroundLayer())
                .overlay(alignment: .bottom) { bottomBar }
#endif
        default:
            EmptyView()
        }
    }

    private var tabItems: [(tag: Int, title: String, icon: String)] {
#if LOGIN_ONLY
        return [(2, "上号", "person.2.fill"), (3, "行军", "figure.walk"), (4, "高迁", "mappin.and.ellipse")]
#else
        return [(0, "治疗", "cross.case"), (1, "练兵", "figure.strengthtraining.traditional"), (2, "上号", "person.2.fill"), (3, "行军", "figure.walk"), (4, "高迁", "mappin.and.ellipse"), (5, "设置", "gearshape")]
#endif
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(tabItems, id: \.tag) { item in
                Button { selectedTab = item.tag } label: {
                    VStack(spacing: 4) {
                        Image(systemName: item.icon)
                            .font(.system(size: 20, weight: selectedTab == item.tag ? .semibold : .regular))
                        Text(item.title)
                            .font(.system(size: 11, weight: selectedTab == item.tag ? .semibold : .regular))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .padding(.bottom, 6)
                    .foregroundColor(selectedTab == item.tag ? .blue : .secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea(edges: .bottom)
        )
        .overlay(alignment: .top) { Divider() }
    }

    private var trainPage: some View {
        form {
            Section {
                Text("练兵选项").font(.footnote).foregroundColor(.secondary)
                Toggle("自动训练", isOn: $trainEnabled)
                Text("自动练兵、自动加速循环").font(.caption).foregroundColor(.secondary)
                HStack {
                    Text("训练数量")
                    Spacer()
                    TextField("", text: $trainBatchText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                        .onChange(of: trainBatchText) { v in
                            if let n = Int(v) { trainBatch = max(1, min(100000, n)) }
                        }
                    Text("人")
                }
                HStack {
                    Text("训练间隔")
                    Spacer()
                    TextField("", text: $trainIntervalText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                        .onChange(of: trainIntervalText) { v in
                            if let n = Int(v) { trainInterval = max(1, min(60000, n)) }
                        }
                    Text("ms")
                }
                Picker("训练兵种", selection: $trainType) {
                    Text("轮换").tag(0)
                    Text("盾兵").tag(1)
                    Text("矛兵").tag(2)
                    Text("射手").tag(3)
                }
                Picker("训练等级", selection: $trainTier) {
                    ForEach(1...12, id: \.self) { i in
                        Text(i <= 10 ? "\(i)" : (i == 11 ? "T11" : "T12")).tag(i)
                    }
                }
                Toggle("使用钻石", isOn: $useDiamond)
                Text("没有加速道具时才用钻石加速").font(.caption).foregroundColor(.secondary)
            }
        }
    }

    private var accountPage: some View {
        form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "person.2.circle.fill")
                        .font(.system(size: 34))
                        .foregroundColor(switchEnabled ? .green : .gray)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("上号功能").font(.system(size: 16, weight: .semibold))
                        Text(switchEnabled ? "已开启：登录时使用下方选中的账号" : "已关闭：按游戏本机账号正常登录")
                            .font(.caption2).foregroundColor(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $switchEnabled).labelsHidden()
                }
                HStack {
                    Text("当前账号").font(.caption).foregroundColor(.secondary)
                    Spacer()
                    Text(activeAccount.isEmpty ? "未选择" : activeAccount)
                        .font(.system(size: 13, design: .monospaced))
                }
            }
            Section {
                HStack {
                    Text("我的账号").font(.footnote).foregroundColor(.secondary)
                    Spacer()
                    Button(selecting ? "完成" : "选择") {
                        selecting.toggle()
                        if !selecting { selectedSet.removeAll() }
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    Text("显示Token").font(.caption2).foregroundColor(.secondary)
                    Toggle("", isOn: $showTokens).labelsHidden()
                }
                .sheet(isPresented: $showGroupEdit) {
                    GroupPickView(account: groupTarget, current: groupEditValue, groups: groupNames) { g in applyGroup(g) }
                }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.caption).foregroundColor(.secondary)
                    TextField("搜索账号或备注", text: $accountQuery)
                        .font(.system(size: 13))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if !accountQuery.isEmpty {
                        Button { accountQuery = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if !groupNames.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            filterChip("全部")
                            ForEach(groupNames, id: \.self) { g in filterChip(g) }
                            filterChip("未分组")
                        }
                    }
                }
                if accounts.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "person.badge.plus").font(.system(size: 32)).foregroundColor(.secondary)
                        Text("还没有账号").font(.footnote).foregroundColor(.secondary)
                        Text("在下方扫码或粘贴「账号----token」添加").font(.caption2).foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                }
                if !accounts.isEmpty && filteredAccounts.isEmpty {
                    Text("没有匹配的账号")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                ForEach(groupedRows, id: \.1.account) { item in
                    let a = item.1
                    VStack(alignment: .leading, spacing: 4) {
                        if let h = item.0 {
                            Text(h)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .padding(.top, 4)
                        }
                        if selecting {
                            HStack(spacing: 10) {
                                Image(systemName: selectedSet.contains(a.account) ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 22))
                                    .foregroundColor(selectedSet.contains(a.account) ? .blue : .secondary)
                                accountInfo(a)
                                Spacer(minLength: 4)
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                            .onTapGesture { toggleSelect(a.account) }
                        } else {
                            HStack(spacing: 10) {
                                Image(systemName: a.account == activeAccount ? "checkmark.circle.fill" : "person.circle")
                                    .font(.system(size: 26))
                                    .foregroundColor(a.account == activeAccount ? .green : .secondary)
                                accountInfo(a)
                                Spacer(minLength: 4)
                                Button("使用") { switchAccount(a) }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                    .disabled(a.account == activeAccount)
                                Menu {
                                    Button("备注") { remarkTarget = a.account; remarkText = a.remark; showRemarkAlert = true }
                                    Button("分组") { groupTarget = a.account; groupEditValue = a.group ?? ""; showGroupEdit = true }
                                    Button("删除", role: .destructive) { deleteAccount(a) }
                                } label: {
                                    Image(systemName: "ellipsis.circle").font(.system(size: 20))
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                if selecting {
                    HStack(spacing: 8) {
                        Button(selectedSet.count == filteredAccounts.count && !filteredAccounts.isEmpty ? "取消全选" : "全选") {
                            toggleSelectAll()
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                        Button("分组") { showBatchGroup = true }
                            .buttonStyle(.bordered).controlSize(.small)
                            .disabled(selectedSet.isEmpty)
                        Button("删除") { showBatchDeleteConfirm = true }
                            .buttonStyle(.bordered).controlSize(.small).tint(.red)
                            .disabled(selectedSet.isEmpty)
                            .alert("删除账号", isPresented: $showBatchDeleteConfirm) {
                                Button("删除 \(selectedSet.count) 个", role: .destructive) { deleteSelected() }
                                Button("取消", role: .cancel) { }
                            } message: {
                                Text("删除后不可恢复（游戏内账号不受影响）")
                            }
                        Spacer()
                        Text("已选 \(selectedSet.count)").font(.caption).foregroundColor(.secondary)
                    }
                    .sheet(isPresented: $showBatchGroup) {
                        GroupPickView(account: "\(selectedSet.count) 个账号", current: "", groups: groupNames) { g in applyGroupToSelected(g) }
                    }
                }
                if !loginSaved.isEmpty {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "info.circle").font(.caption).foregroundColor(.secondary)
                        Text(loginSaved).font(.caption).foregroundColor(.secondary)
                    }
                }
            }
            .alert("备注账号 \(remarkTarget)", isPresented: $showRemarkAlert) {
                TextField("备注", text: $remarkText)
                Button("保存") { saveRemark() }
                Button("取消", role: .cancel) { }
            }
            Section {
                Button { showScanLogin = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "qrcode.viewfinder").font(.system(size: 22))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("微信扫码上号").font(.system(size: 15, weight: .semibold))
                            Text("用另一台手机微信扫码确认，自动获取账号").font(.caption2).foregroundColor(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
                    }
                }
                .sheet(isPresented: $showScanLogin) {
                    ScanLoginView { fpid, sk, nick in addScannedAccount(fpid: fpid, token: sk, nick: nick, social: "wx") }
                }
                Button { showDouyinLogin = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "music.note").font(.system(size: 22))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("抖音扫码上号").font(.system(size: 15, weight: .semibold))
                            Text("用另一台手机抖音扫码确认，自动获取账号").font(.caption2).foregroundColor(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
                    }
                }
                .sheet(isPresented: $showDouyinLogin) {
                    DouyinScanView { fpid, sk, nick in addScannedAccount(fpid: fpid, token: sk, nick: nick, social: "tt") }
                }
                Button { showTokenSheet = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "key.fill").font(.system(size: 20))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Token 上号").font(.system(size: 15, weight: .semibold))
                            Text("粘贴 账号----token 或完整 loginauth 添加").font(.caption2).foregroundColor(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
                    }
                }
                .sheet(isPresented: $showTokenSheet) {
                    TokenInputView { acct, tok in addTokenAccount(acct, tok) }
                }
            }
            Section {
                Text("账号备份（.wjdrpkg 加密，与安卓版通用）").font(.footnote).foregroundColor(.secondary)
                HStack(spacing: 10) {
                    Button { showExportSheet = true } label: { Label("导出备份", systemImage: "square.and.arrow.up") }
                        .buttonStyle(.bordered).controlSize(.small)
                        .sheet(isPresented: $showExportSheet) {
                            ExportPickView(accounts: TokenStore.accounts()) { picked, pwd, name in doExport(picked, pwd, name) }
                        }
                    Button { showImportPicker = true } label: { Label("导入备份", systemImage: "square.and.arrow.down") }
                        .buttonStyle(.bordered).controlSize(.small)
                }
                if !backupMsg.isEmpty {
                    Text(backupMsg).font(.caption).foregroundColor(.secondary)
                }
            }
            .fileImporter(isPresented: $showImportPicker, allowedContentTypes: [.data]) { result in
                handleImportPick(result)
            }
        }
    }

    private var settingsPage: some View {
        form {
            Section {
                Text("设置").font(.footnote).foregroundColor(.secondary)
                Text("自动进游戏：" + (openGameStatus.isEmpty ? "未尝试" : openGameStatus))
                    .font(.caption).foregroundColor(.secondary)
            }
            Section {
                Text("闪退诊断").font(.footnote).foregroundColor(.secondary)
                Text("先点「启动」开 VPN，再打开游戏触发闪退，然后回来点下面按钮；会显示这次启动后有没有连到 30101、有没有发 loginauth。")
                    .font(.caption2).foregroundColor(.secondary)
                Button("抓取闪退诊断（VPN 日志时间线）") {
                    crashDiagText = "读取中…"
                    TunnelManager.shared.fetchLog { text in
                        DispatchQueue.main.async { crashDiagText = buildCrashDiag(text) }
                    }
                }
                if !crashDiagText.isEmpty {
                    ScrollView {
                        Text(crashDiagText)
                            .font(.system(size: 10, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 220)
                    Button("复制诊断结果") {
                        UIPasteboard.general.string = crashDiagText
                    }
                }
            }
            Section {
                Text("诊断").font(.footnote).foregroundColor(.secondary)
                Text("版本 " + TOOL_VERSION)
                    .font(.system(size: 10, design: .monospaced))
                if !statusHistory.isEmpty {
                    Text(statusHistory.joined(separator: "\n"))
                        .font(.system(size: 10, design: .monospaced))
                }
                Button("查看隧道日志") {
                    TunnelManager.shared.fetchLog { text in
                        DispatchQueue.main.async { logText = text }
                    }
                }
                HStack {
                    TextField("搜索日志关键字", text: $logFilter)
                        .textFieldStyle(.plain)
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.25)))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if !logFilter.isEmpty {
                        Button("清空") { logFilter = "" }
                    }
                }
                Button(logCopied ? "已复制" : (logFilter.isEmpty ? "复制日志" : "复制筛选结果")) {
                    UIPasteboard.general.string = shownLog
                    logCopied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { logCopied = false }
                }
                Button("导出日志（存文件/发微信）") {
                    TunnelManager.shared.fetchLog { text in
                        DispatchQueue.main.async {
                            logText = text
                            shareLog()
                        }
                    }
                }
                ScrollView {
                    Text(shownLogTail)
                        .font(.system(size: 10, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 320)
            }
#if !LOGIN_ONLY
            Section {
                Text("使用说明").font(.footnote).foregroundColor(.secondary)
                Text("""
点「启动」的流程：
1）先在手机里建立本地 VPN 隧道，底部状态会从「未连接」变成「已连接」；
2）随后自动打开游戏（游戏已开着时会切到游戏前台）；
3）游戏会重新加载/重新连接服务器，看到「加载中」「正在连接」「重新连接」都是正常的，等 5~30 秒即可；
4）等游戏的服务器连接被隧道接管后，你在治疗/练兵页开启的自动治疗、自动训练才会开始生效，游戏里的伤兵数和兵营状态也会同步刷新。

注意：
• 启动前先设置好治疗/练兵参数（数量、间隔、兵种、等级、是否用钻石），再点「启动」；改过了参数没点「应用参数」的话，需要重新启动一次才会生效。
• 点「停止」会断开 VPN，自动治疗/训练同时停止。
• 若游戏一直显示「无网络」或没有开始自动治疗：点「停止」后再点「启动」，等游戏重新连接（也可以把游戏从后台划掉再打开）。
• 「自动治疗」和「自动训练」同一时间只能开一个，开一个会自动关掉另一个。
• 设置页的「自动进游戏：…」显示自动打开游戏的尝试结果。
""")
                .font(.footnote)
                .foregroundColor(.secondary)
                .lineSpacing(3)
            }
#endif
        }
    }

    private func shareLog() {
        let name = "heal_log_" + TOOL_VERSION + ".txt"
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(name)
        try? shownLog.write(to: url, atomically: true, encoding: .utf8)
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let root = scene.windows.first?.rootViewController {
            root.present(vc, animated: true)
        }
    }

    private func startTunnel() {
        status = "连接中…"
        TunnelManager.shared.start { result in
            DispatchQueue.main.async {
                switch result {
                case .success:
                    status = "连接中…"
                case .failure(let e):
                    status = "失败：" + e.localizedDescription
                }
            }
        }
    }

    private func stopTunnel() {
        TunnelManager.shared.stop {
            DispatchQueue.main.async { status = "未连接" }
        }
    }
}
