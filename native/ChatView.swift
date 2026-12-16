import SwiftUI
import WebKit

/// Chat screen: the account's muse.ai web UI.
/// Top bar mirrors 叠号: gray "← 账号" back pill, "Muse · <name>" title,
/// and a refresh button. The webview is resolved (cookies injected) before
/// it is mounted; a spinner shows while preparing.
struct ChatView: View {
    @EnvironmentObject var store: AccountStore
    var account: Account

    @State private var preparedWebView: WKWebView?
    @State private var isPreparing = true
    @State private var showExpiredBanner: Bool = false

    var body: some View {
        NavigationView {
            ZStack {
                Color.white.ignoresSafeArea()
                VStack(spacing: 0) {
                    topBar
                    if let webView = preparedWebView {
                        PreparedWebViewContainer(webView: webView)
                    } else {
                        Spacer()
                        ProgressView("正在打开对话…")
                        Spacer()
                    }
                    if showExpiredBanner {
                        expiredBanner
                    }
                }
            }
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
        .onAppear {
            showExpiredBanner = (account.loginState == .loggedOut)
            if preparedWebView == nil {
                MuseWebViewStore.shared.webView(
                    for: account,
                    onLoginStateChange: { id, state in
                        store.markLoginState(id: id, state: state)
                        if id == account.id && state == .loggedOut {
                            showExpiredBanner = true
                        }
                    },
                    completion: { webView in
                        preparedWebView = webView
                        isPreparing = false
                    })
            }
        }
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack {
            Button(action: { store.activeAccountID = nil }) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .semibold))
                    Text("账号")
                        .font(.system(size: 15, weight: .medium))
                }
                .foregroundColor(.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color(red: 0.94, green: 0.95, blue: 0.96))
                .cornerRadius(10)
            }
            Spacer()
            Text("Muse · \(account.name)")
                .font(.system(size: 16, weight: .semibold))
                .lineLimit(1)
            Spacer()
            Button(action: { MuseWebViewStore.shared.reload(accountID: account.id) }) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.museBlue)
                    .padding(8)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.white)
    }

    // MARK: - Expired banner

    private var expiredBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
            Text("登录已过期，请删除账号后重新添加。")
                .font(.system(size: 13))
                .foregroundColor(.primary)
            Spacer()
            Button("删除账号") {
                MuseWebViewStore.shared.dropWebView(for: account.id)
                store.removeAccount(id: account.id)
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(.red)
        }
        .padding(12)
        .background(Color(red: 1.0, green: 0.96, blue: 0.90))
    }
}
