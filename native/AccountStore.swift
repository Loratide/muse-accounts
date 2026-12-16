import Foundation
import Combine
import WebKit

/// Owns the account list and their persisted sessions.
/// Account metadata lives in UserDefaults (JSON); session cookies live in
/// the Keychain (see KeychainStore). No password is stored anywhere.
final class AccountStore: ObservableObject {

    static let shared = AccountStore()

    @Published private(set) var accounts: [Account] = []
    /// The account whose chat is currently open (nil = account list).
    @Published var activeAccountID: UUID?

    private let accountsKey = "com.museaccounts.app.accounts.v1"

    private init() {
        load()
    }

    // MARK: - Metadata persistence

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: accountsKey),
              let list = try? JSONDecoder().decode([Account].self, from: data)
        else { accounts = []; return }
        accounts = list
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(accounts) {
            UserDefaults.standard.set(data, forKey: accountsKey)
        }
    }

    // MARK: - CRUD

    func account(id: UUID) -> Account? {
        accounts.first { $0.id == id }
    }

    func addAccount(_ account: Account, cookies: [StoredCookie]) {
        _ = KeychainStore.saveCookies(cookies, for: account.id)
        accounts.append(account)
        persist()
    }

    func updateAccount(_ account: Account) {
        guard let idx = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        accounts[idx] = account
        persist()
    }

    func renameAccount(id: UUID, to newName: String) {
        guard var acc = account(id: id) else { return }
        acc.name = newName
        updateAccount(acc)
    }

    func removeAccount(id: UUID) {
        accounts.removeAll { $0.id == id }
        KeychainStore.deleteCookies(for: id)
        // The webview data is wiped by MuseWebViewStore when the account's
        // webview is torn down; also clear any on-disk website data for
        // this account's identifier store on iOS 17+.
        if #available(iOS 17, *) {
            Task {
                try? await WKWebsiteDataStore.remove(forIdentifier: id)
            }
        }
        if activeAccountID == id { activeAccountID = nil }
        persist()
    }

    func markLoginState(id: UUID, state: LoginState, verifiedAt: Date? = nil) {
        guard var acc = account(id: id) else { return }
        acc.loginState = state
        if let verifiedAt = verifiedAt { acc.lastVerifiedAt = verifiedAt }
        updateAccount(acc)
    }

    // MARK: - Cookies

    func cookies(for accountID: UUID) -> [StoredCookie] {
        KeychainStore.loadCookies(for: accountID)
    }

    func saveCookies(_ cookies: [StoredCookie], for accountID: UUID) {
        _ = KeychainStore.saveCookies(cookies, for: accountID)
    }

    func clearCookies(for accountID: UUID) {
        KeychainStore.deleteCookies(for: accountID)
        markLoginState(id: accountID, state: .loggedOut)
    }
}
