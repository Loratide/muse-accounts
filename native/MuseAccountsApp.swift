import SwiftUI

/// Muse多号 — multi-account manager for Meta Muse (muse.ai).
/// v1: native email+password login / cookie-paste login, account list,
/// account switching, persistent login, account removal.
@main
struct MuseAccountsApp: App {
    @StateObject private var store = AccountStore.shared

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(store)
        }
    }
}
