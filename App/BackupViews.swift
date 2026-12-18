import SwiftUI

struct ExportPickView: View {
    let accounts: [TokenStore.Account]
    var onExport: ([TokenStore.Account], String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String>
    @State private var password = ""
    @State private var errorMsg = ""

    init(accounts: [TokenStore.Account], onExport: @escaping ([TokenStore.Account], String) -> Void) {
        self.accounts = accounts
        self.onExport = onExport
        _selected = State(initialValue: Set(accounts.map { $0.account }))
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    HStack {
                        Button("全选") { selected = Set(accounts.map { $0.account }) }
                        Button("全不选") { selected = [] }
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
                        onExport(picked, pwd)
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
