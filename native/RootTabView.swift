import SwiftUI

/// Root view: bottom tab bar with 消息 / 联系人 / 我 (same as 叠号).
/// The chat of the active account is presented full-screen above the tabs.
struct RootTabView: View {
    @EnvironmentObject var store: AccountStore
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            AccountListView()
                .tabItem {
                    Image(systemName: "message.fill")
                    Text("消息")
                }
                .tag(0)
            ContactsView(onOpenChat: { account in
                store.activeAccountID = account.id
                selectedTab = 0
            })
                .tabItem {
                    Image(systemName: "person.2.fill")
                    Text("联系人")
                }
                .tag(1)
            MeView()
                .tabItem {
                    Image(systemName: "person.fill")
                    Text("我")
                }
                .tag(2)
        }
        .accentColor(.museBlue)
        .fullScreenCover(isPresented: Binding(
            get: { store.activeAccountID != nil },
            set: { if !$0 { store.activeAccountID = nil } }
        )) {
            if let id = store.activeAccountID,
               let account = store.account(id: id) {
                ChatView(account: account)
            }
        }
    }
}
