import SwiftUI
import UIKit

struct ExportPickView: View {
    let accounts: [TokenStore.Account]
    var onExport: ([TokenStore.Account], String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String>
    @State private var password = ""
    @State private var fileName = ""
    @State private var errorMsg = ""

    init(accounts: [TokenStore.Account], onExport: @escaping ([TokenStore.Account], String, String) -> Void) {
        self.accounts = accounts
        self.onExport = onExport
        _selected = State(initialValue: Set(accounts.map { $0.account }))
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd_HHmmss"
        _fileName = State(initialValue: "accounts_" + df.string(from: Date()))
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    HStack {
                        Button("全选") { selected = Set(accounts.map { $0.account }) }
                            .buttonStyle(.borderless)
                        Button("全不选") { selected = [] }
                            .buttonStyle(.borderless)
                        Spacer()
                        Text("已选 \(selected.count)/\(accounts.count)").font(.caption).foregroundColor(.secondary)
                    }
                }
                Section {
                    ForEach(accounts, id: \.account) { a in
                        Button {
                            if selected.contains(a.account) { selected.remove(a.account) } else { selected.insert(a.account) }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: selected.contains(a.account) ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(selected.contains(a.account) ? .blue : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(a.remark.isEmpty ? "账号 \(a.account)" : a.remark)
                                        .font(.system(size: 14, weight: .semibold))
                                    Text(a.account).font(.caption2).foregroundColor(.secondary)
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                Section {
                    TextField("备份文件名", text: $fileName)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                Section {
                    TextField("设置备份密码（至少 6 位）", text: $password)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if !errorMsg.isEmpty { Text(errorMsg).font(.caption).foregroundColor(.red) }
                }
                Section {
                    Button("导出选中账号") {
                        let pwd = password.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard pwd.count >= 6 else { errorMsg = "密码至少 6 位"; return }
                        let picked = accounts.filter { selected.contains($0.account) }
                        guard !picked.isEmpty else { errorMsg = "请至少选择一个账号"; return }
                        var nm = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
                        nm = nm.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_").replacingOccurrences(of: "\\", with: "_")
                        if nm.isEmpty { nm = "accounts" }
                        if !nm.hasSuffix(".wjdrpkg") { nm += ".wjdrpkg" }
                        onExport(picked, pwd, nm)
                        dismiss()
                    }
                }
            }
            .navigationTitle("导出账号备份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
        }
    }
}

struct PasswordPromptView: View {
    let title: String
    var onOk: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""

    var body: some View {
        NavigationView {
            Form {
                Section {
                    TextField("备份密码", text: $password)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                Section {
                    Button("确定") {
                        onOk(password.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    }
                }
            }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
        }
    }
}


struct TokenInputView: View {
    var onAdd: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var err = ""

    var body: some View {
        NavigationView {
            Form {
                Section {
                    ZStack(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("账号----token")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(.secondary.opacity(0.7))
                                .padding(.top, 9).padding(.leading, 6)
                        }
                        TextEditor(text: $text)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(height: 90)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    Text("格式：账号----token；也支持完整 loginauth 行").font(.caption2).foregroundColor(.secondary)
                }
                Section {
                    HStack(spacing: 8) {
                        Button { if let s = UIPasteboard.general.string { text = s } } label: { Label("粘贴", systemImage: "doc.on.clipboard") }
                            .buttonStyle(.bordered).controlSize(.small)
                        if !text.isEmpty {
                            Button("清空") { text = "" }.buttonStyle(.bordered).controlSize(.small)
                        }
                        Spacer()
                        Button { save() } label: { Label("添加并保存", systemImage: "plus.circle.fill") }
                            .buttonStyle(.borderedProminent).controlSize(.small)
                    }
                    if !err.isEmpty { Text(err).font(.caption).foregroundColor(.red) }
                }
            }
            .navigationTitle("Token 上号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
        }
    }

    private func save() {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.contains("----") {
            let parts = s.components(separatedBy: "----")
            guard parts.count >= 2, !parts[0].isEmpty, !parts[1].isEmpty else { err = "格式应为：账号----token"; return }
            let acct = parts[0].trimmingCharacters(in: .whitespaces)
            let tok = parts[1].trimmingCharacters(in: .whitespaces)
            guard acct.rangeOfCharacter(from: CharacterSet.decimalDigits.inverted) == nil, !acct.isEmpty, tok.count >= 12 else {
                err = "账号需为数字，token 需 12 位以上"; return
            }
            onAdd(acct, tok)
            dismiss()
            return
        }
        guard let a = s.firstIndex(of: "{"), let b = s.lastIndex(of: "}"), a < b else {
            err = "请粘贴 账号----token 或完整 loginauth 行"; return
        }
        let js = String(s[a...b])
        guard let d = js.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            err = "解析失败"; return
        }
        let acct: String
        if let n = obj["account"] as? NSNumber { acct = n.stringValue } else { acct = (obj["account"] as? String) ?? "" }
        let tok = (obj["sdkToken"] as? String) ?? ""
        guard !acct.isEmpty, !tok.isEmpty else { err = "缺少 account 或 sdkToken"; return }
        TokenStore.save(obj)
        onAdd(acct, tok)
        dismiss()
    }
}


struct GroupPickView: View {
    let account: String
    let current: String
    let groups: [String]
    var onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Button("无分组") { onPick(""); dismiss() }
                    ForEach(groups, id: \.self) { g in
                        Button(g) { onPick(g); dismiss() }
                    }
                }
                Section {
                    TextField("新建分组名", text: $text)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button("确定") {
                        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !name.isEmpty { onPick(name); dismiss() }
                    }
                }
            }
            .navigationTitle("分组 · \(account)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
        }
    }
}
