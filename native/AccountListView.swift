import SwiftUI

/// Main screen: the account list (mirrors 叠号's mobile accounts screen).
/// Top: Muse / Hark service switcher. Header row: "Muse · Meta" + count
/// and a blue "+ 新增" button. One card per account.
struct AccountListView: View {
    @EnvironmentObject var store: AccountStore
    @State private var showingAddSheet = false
    @State private var renamingAccount: Account?
    @State private var renameText = ""
    @State private var deletingAccount: Account?

    var body: some View {
        NavigationView {
            ZStack {
                Color.appBackground.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 14) {
                        serviceSwitcher
                        headerRow
                        if store.accounts.isEmpty {
                            emptyState
                        } else {
                            ForEach(store.accounts) { account in
                                AccountCardView(
                                    account: account,
                                    onOpen: { store.activeAccountID = account.id },
                                    onRename: {
                                        renameText = account.name
                                        renamingAccount = account
                                    },
                                    onDelete: { deletingAccount = account }
                                )
                            }
                        }
                        Spacer(minLength: 20)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                }
            }
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
        .sheet(isPresented: $showingAddSheet) {
            AddAccountSheet()
                .environmentObject(store)
        }
        .sheet(item: $renamingAccount) { account in
            RenameSheet(account: account)
                .environmentObject(store)
        }
        .alert(isPresented: Binding(
            get: { deletingAccount != nil },
            set: { if !$0 { deletingAccount = nil } }
        )) {
            Alert(
                title: Text("删除账号"),
                message: Text("将删除 \(deletingAccount?.name ?? "") 的登录信息与会话，此操作不可恢复。"),
                primaryButton: .destructive(Text("删除")) {
                    if let account = deletingAccount {
                        MuseWebViewStore.shared.dropWebView(for: account.id)
                        store.removeAccount(id: account.id)
                    }
                    deletingAccount = nil
                },
                secondaryButton: .cancel(Text("取消")) {
                    deletingAccount = nil
                }
            )
        }
    }

    // MARK: - Service switcher (Muse selected; Hark is v1-disabled)

    private var serviceSwitcher: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                MuseAvatar(size: 22)
                Text("Muse")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.museBlue)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color.white)
            .cornerRadius(12)
            HStack(spacing: 6) {
                Text("Hark")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.secondaryText)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        }
        .padding(4)
        .background(Color.white.opacity(0.65))
        .cornerRadius(14)
    }

    // MARK: - Header row

    private var headerRow: some View {
        HStack {
            Text("Muse · Meta")
                .font(.system(size: 20, weight: .bold))
            Text("\(store.accounts.count)")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.secondaryText)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.white)
                .cornerRadius(10)
            Spacer()
            Button(action: { showingAddSheet = true }) {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .bold))
                    Text("新增")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.museBlue)
                .cornerRadius(12)
            }
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 10) {
            MuseAvatar(size: 64)
            Text("还没有账号")
                .font(.system(size: 17, weight: .semibold))
            Text("点右上角「新增」，用邮箱密码或粘贴 Cookie 添加第一个 Muse 账号。")
                .font(.system(size: 14))
                .foregroundColor(.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)
        }
        .padding(.top, 60)
    }
}

// MARK: - Account card

struct AccountCardView: View {
    var account: Account
    var onOpen: () -> Void
    var onRename: () -> Void
    var onDelete: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    MuseAvatar(size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.name)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                        Text(account.email)
                            .font(.system(size: 13))
                            .foregroundColor(.secondaryText)
                            .lineLimit(1)
                    }
                    Spacer()
                    // Borderless style keeps these tappable independently
                    // of the whole-card button that wraps this view.
                    Button(action: onRename) {
                        Image(systemName: "pencil")
                            .foregroundColor(.secondaryText)
                    }
                    .buttonStyle(.borderless)
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .foregroundColor(.secondaryText)
                    }
                    .buttonStyle(.borderless)
                }
                HStack {
                    LoginStatusView(state: account.loginState)
                    Spacer()
                    Text("点击进入对话")
                        .font(.system(size: 13))
                        .foregroundColor(.museBlue)
                }
                HStack {
                    Text("添加于 \(shortDateString(account.createdAt))")
                        .font(.system(size: 12))
                        .foregroundColor(.secondaryText)
                    Spacer()
                    if !account.proxy.isEmpty {
                        Text("独立代理")
                            .font(.system(size: 12))
                            .foregroundColor(.museBlue)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color.paleBlue)
                            .cornerRadius(8)
                    }
                }
            }
            .padding(14)
            .background(Color.white)
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.cardBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Rename sheet

struct RenameSheet: View {
    @EnvironmentObject var store: AccountStore
    @Environment(\.presentationMode) private var presentationMode
    var account: Account
    @State private var name: String = ""

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                FieldLabel(text: "备注名")
                TextField("账号备注名", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                Spacer()
            }
            .padding()
            .navigationBarTitle("重命名", displayMode: .inline)
            .navigationBarItems(
                leading: Button("取消") { presentationMode.wrappedValue.dismiss() },
                trailing: Button("保存") {
                    store.renameAccount(id: account.id, to: name.trimmingCharacters(in: .whitespaces).isEmpty ? account.name : name.trimmingCharacters(in: .whitespaces))
                    presentationMode.wrappedValue.dismiss()
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            )
        }
        .navigationViewStyle(.stack)
        .onAppear { name = account.name }
    }
}
