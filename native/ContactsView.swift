import SwiftUI

/// 联系人 tab (v1): the Muse accounts themselves, listed as contacts.
/// Tapping one opens its chat. Group chat / contact sync is not in v1.
struct ContactsView: View {
    @EnvironmentObject var store: AccountStore
    var onOpenChat: (Account) -> Void

    var body: some View {
        NavigationView {
            ZStack {
                Color.appBackground.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Muse 账号")
                            .font(.system(size: 20, weight: .bold))
                            .padding(.horizontal, 16)
                            .padding(.top, 10)
                        if store.accounts.isEmpty {
                            Text("还没有账号，先去「消息」页点「新增」添加。")
                                .font(.system(size: 14))
                                .foregroundColor(.secondaryText)
                                .padding(.horizontal, 16)
                                .padding(.top, 30)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(store.accounts) { account in
                                    Button(action: { onOpenChat(account) }) {
                                        HStack(spacing: 12) {
                                            MuseAvatar(size: 40)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(account.name)
                                                    .font(.system(size: 16, weight: .medium))
                                                    .foregroundColor(.primary)
                                                Text(account.email)
                                                    .font(.system(size: 13))
                                                    .foregroundColor(.secondaryText)
                                            }
                                            Spacer()
                                            LoginStatusView(state: account.loginState)
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundColor(.secondaryText)
                                        }
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 12)
                                    }
                                    .buttonStyle(.plain)
                                    if account.id != store.accounts.last?.id {
                                        Divider().padding(.leading, 68)
                                    }
                                }
                            }
                            .background(Color.white)
                            .cornerRadius(16)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16)
                                    .stroke(Color.cardBorder, lineWidth: 1)
                            )
                            .padding(.horizontal, 16)
                        }
                        Spacer(minLength: 20)
                    }
                }
            }
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
    }
}
