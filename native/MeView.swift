import SwiftUI

/// 我 tab: app info, account management, privacy notes.
struct MeView: View {
    @EnvironmentObject var store: AccountStore
    @State private var deletingAccount: Account?
    @State private var showLogoutAllConfirm = false

    var body: some View {
        NavigationView {
            ZStack {
                Color.appBackground.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 16) {
                        // Profile header
                        VStack(spacing: 8) {
                            MuseAvatar(size: 64)
                            Text("Muse多号")
                                .font(.system(size: 20, weight: .bold))
                            Text("v0.1.0 · 仅支持 Muse (Meta)")
                                .font(.system(size: 13))
                                .foregroundColor(.secondaryText)
                        }
                        .padding(.top, 20)

                        // Accounts
                        section(title: "账号管理（\(store.accounts.count) 个）") {
                            if store.accounts.isEmpty {
                                Text("还没有账号")
                                    .font(.system(size: 14))
                                    .foregroundColor(.secondaryText)
                            } else {
                                ForEach(store.accounts) { account in
                                    HStack {
                                        MuseAvatar(size: 36)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(account.name)
                                                .font(.system(size: 15, weight: .medium))
                                            Text(account.email)
                                                .font(.system(size: 12))
                                                .foregroundColor(.secondaryText)
                                        }
                                        Spacer()
                                        Button(action: { deletingAccount = account }) {
                                            Text("删除")
                                                .font(.system(size: 13, weight: .medium))
                                                .foregroundColor(.red)
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                }
                            }
                        }

                        // Privacy
                        section(title: "存储与隐私") {
                            privacyRow("密码", "登录密码仅用于本次登录，不会被保存。")
                            privacyRow("会话", "登录成功后的会话 Cookie 仅存于本机钥匙串。")
                            privacyRow("代理", "代理只用于登录请求；对话页面走系统网络（iOS 15/16 限制）。")
                            Button(action: { showLogoutAllConfirm = true }) {
                                Text("退出全部登录")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundColor(.red)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }

                        // About
                        section(title: "关于") {
                            Text("v1 功能：邮箱密码登录 / 粘贴 Cookie 登录、账号列表、切换账号、跨启动保持登录、删除账号。额度看板、群聊、每账号代理、时区注入不在 v1。")
                                .font(.system(size: 13))
                                .foregroundColor(.secondaryText)
                        }
                        Spacer(minLength: 20)
                    }
                    .padding(.horizontal, 16)
                }
            }
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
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
                secondaryButton: .cancel(Text("取消")) { deletingAccount = nil }
            )
        }
        .alert(isPresented: $showLogoutAllConfirm) {
            Alert(
                title: Text("退出全部登录"),
                message: Text("将清除全部账号的会话 Cookie，下次打开需要重新登录。"),
                primaryButton: .destructive(Text("退出全部")) {
                    for account in store.accounts {
                        MuseWebViewStore.shared.dropWebView(for: account.id)
                        store.clearCookies(for: account.id)
                    }
                },
                secondaryButton: .cancel(Text("取消"))
            )
        }
    }

    private func section<Content: View>(title: String,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.secondaryText)
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white)
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.cardBorder, lineWidth: 1)
            )
        }
    }

    private func privacyRow(_ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 44, alignment: .leading)
            Text(text)
                .font(.system(size: 14))
                .foregroundColor(.secondaryText)
        }
    }
}
