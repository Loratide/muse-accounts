import SwiftUI

/// Add-account sheet (mirrors 叠号's 新增 sheet): name, proxy (+测速查IP),
/// timezone (+ chips), and login by native email+password or pasted Cookie.
struct AddAccountSheet: View {
    @EnvironmentObject var store: AccountStore
    @Environment(\.presentationMode) private var presentationMode

    // Form fields
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var proxy = ""
    @State private var timezone = ""
    @State private var loginMode = 0 // 0 = 邮箱密码, 1 = 粘贴 Cookie
    @State private var cookieText = ""

    // Progress / outcome state
    @State private var isBusy = false
    @State private var statusMessage: String?
    @State private var pendingForm: LoginFormState?
    @State private var twoFactorCode = ""
    @State private var checkpointURL: URL?
    @State private var proxyTest: ProxyTestResult?
    @State private var testingProxy = false

    private let timezoneChips: [(label: String, id: String)] = [
        ("跟随系统", ""), ("纽约", "America/New_York"),
        ("洛杉矶", "America/Los_Angeles"), ("伦敦", "Europe/London"),
        ("东京", "Asia/Tokyo"), ("新加坡", "Asia/Singapore"),
        ("上海", "Asia/Shanghai"), ("UTC", "UTC"),
    ]

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        nameField
                        emailField
                        if loginMode == 0 { passwordField }
                        proxyField
                        timezoneField
                        loginModePicker
                        if loginMode == 1 { cookieField }
                        if pendingForm != nil { twoFactorSection }
                        if checkpointURL != nil { checkpointSection }
                        if let message = statusMessage {
                            Text(message)
                                .font(.system(size: 13))
                                .foregroundColor(.red)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(red: 1.0, green: 0.95, blue: 0.95))
                                .cornerRadius(10)
                        }
                        Spacer(minLength: 8)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                }
                bottomBar
            }
            .navigationBarTitle("新增 Muse 账号", displayMode: .inline)
            .navigationBarItems(leading: Button("取消") {
                if let form = pendingForm {
                    MetaLoginService.shared.cancelAttempt(sessionID: form.sessionID)
                }
                presentationMode.wrappedValue.dismiss()
            })
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - Fields

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(text: "备注名")
            TextField("账号备注名（可选，默认用邮箱前缀）", text: $name)
                .textFieldStyle(.roundedBorder)
                .autocapitalization(.none)
                .disableAutocorrection(true)
        }
    }

    private var emailField: some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(text: "邮箱")
            TextField("Meta 账号邮箱", text: $email)
                .textFieldStyle(.roundedBorder)
                .keyboardType(.emailAddress)
                .autocapitalization(.none)
                .disableAutocorrection(true)
            Text("登录 Muse 的 Meta 账号邮箱。")
                .font(.system(size: 12))
                .foregroundColor(.secondaryText)
        }
    }

    private var passwordField: some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(text: "密码")
            SecureField("Meta 账号密码", text: $password)
                .textFieldStyle(.roundedBorder)
            Text("密码仅用于本次登录，不会保存。没有设置过密码的 Google 账号，请先在 Meta 账号中心设置密码。")
                .font(.system(size: 12))
                .foregroundColor(.secondaryText)
        }
    }

    private var proxyField: some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(text: "独立代理")
            HStack(spacing: 8) {
                TextField("socks5:// 或 http://host:port", text: $proxy)
                    .textFieldStyle(.roundedBorder)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                Button(action: testProxy) {
                    Text(testingProxy ? "测速中…" : "测速查IP")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.museBlue)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color.paleBlue)
                        .cornerRadius(10)
                }
                .disabled(testingProxy)
            }
            if let result = proxyTest {
                switch result {
                case .ok(let status):
                    Text("代理可用（HTTP \(status)）")
                        .font(.system(size: 12))
                        .foregroundColor(.green)
                case .failed(let message):
                    Text("代理不可用：\(message)")
                        .font(.system(size: 12))
                        .foregroundColor(.red)
                }
            }
            Text("可选。格式：http:// 或 socks5://user:pass@host:port。v1 仅用于登录请求，对话页面走系统网络。")
                .font(.system(size: 12))
                .foregroundColor(.secondaryText)
        }
    }

    private var timezoneField: some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(text: "自定义时区")
            TextField("IANA 时区（例如 Asia/Shanghai）", text: $timezone)
                .textFieldStyle(.roundedBorder)
                .autocapitalization(.none)
                .disableAutocorrection(true)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(timezoneChips, id: \.id) { chip in
                        Button(action: { timezone = chip.id }) {
                            Text(chip.label)
                                .font(.system(size: 13))
                                .foregroundColor(timezone == chip.id ? .white : .primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(timezone == chip.id ? Color.museBlue : Color(red: 0.93, green: 0.94, blue: 0.96))
                                .cornerRadius(14)
                        }
                    }
                }
            }
            Text("留空表示跟随系统。v1 仅保存该设置，不注入页面。")
                .font(.system(size: 12))
                .foregroundColor(.secondaryText)
        }
    }

    private var loginModePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(text: "登录方式")
            Picker("登录方式", selection: $loginMode) {
                Text("邮箱密码").tag(0)
                Text("粘贴 Cookie").tag(1)
            }
            .pickerStyle(.segmented)
        }
    }

    private var cookieField: some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(text: "导入 Cookie")
            ZStack(alignment: .topLeading) {
                TextEditor(text: $cookieText)
                    .frame(minHeight: 120)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.cardBorder, lineWidth: 1)
                    )
                if cookieText.isEmpty {
                    Text("粘贴 cookies.txt 或 JSON 数组格式的 Cookie")
                        .font(.system(size: 14))
                        .foregroundColor(.secondaryText)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                }
            }
            Text("从电脑 Chrome 用 Get cookies.txt LOCALLY 导出 muse.ai 的 Cookie 后粘贴；也可粘贴 JSON 数组格式。只会使用 .muse.ai / .meta.com 的 Cookie。")
                .font(.system(size: 12))
                .foregroundColor(.secondaryText)
        }
    }

    // MARK: - Two-factor / checkpoint

    private var twoFactorSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(text: "验证码")
            TextField("Meta 发来的验证码", text: $twoFactorCode)
                .textFieldStyle(.roundedBorder)
                .keyboardType(.numberPad)
            Text("Meta 要求二次验证，请输入收到的验证码。")
                .font(.system(size: 12))
                .foregroundColor(.secondaryText)
            Button("取消验证") {
                if let form = pendingForm {
                    MetaLoginService.shared.cancelAttempt(sessionID: form.sessionID)
                }
                pendingForm = nil
                twoFactorCode = ""
            }
            .font(.system(size: 13))
            .foregroundColor(.museBlue)
        }
    }

    private var checkpointSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Meta 需要在浏览器里完成一次身份验证（“验证是你本人”）。完成后回到这里，改用「粘贴 Cookie」方式导入。")
                .font(.system(size: 13))
                .foregroundColor(.primary)
            if let url = checkpointURL {
                Link("在 Safari 中打开验证页", destination: url)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.museBlue)
            }
            Button("改用粘贴 Cookie") {
                loginMode = 1
                checkpointURL = nil
                statusMessage = nil
            }
            .font(.system(size: 13))
            .foregroundColor(.museBlue)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 1.0, green: 0.97, blue: 0.92))
        .cornerRadius(10)
    }

    // MARK: - Bottom bar

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button("取消") {
                if let form = pendingForm {
                    MetaLoginService.shared.cancelAttempt(sessionID: form.sessionID)
                }
                presentationMode.wrappedValue.dismiss()
            }
            .font(.system(size: 16, weight: .medium))
            .foregroundColor(.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(Color.white)
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.cardBorder, lineWidth: 1)
            )
            Button(action: primaryAction) {
                Text(primaryButtonLabel)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(primaryActionEnabled ? Color.museBlue : Color.gray)
                    .cornerRadius(12)
            }
            .disabled(!primaryActionEnabled)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.appBackground)
    }

    private var primaryButtonLabel: String {
        if pendingForm != nil { return "提交验证码" }
        return "创建并打开"
    }

    private var primaryActionEnabled: Bool {
        if isBusy { return false }
        if pendingForm != nil { return !twoFactorCode.trimmingCharacters(in: .whitespaces).isEmpty }
        let trimmedEmail = email.trimmingCharacters(in: .whitespaces)
        if trimmedEmail.isEmpty { return false }
        if loginMode == 0 { return !password.isEmpty }
        return !cookieText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Actions

    private func primaryAction() {
        if pendingForm != nil {
            submitTwoFactor()
            return
        }
        if loginMode == 0 {
            loginWithPassword()
        } else {
            loginWithCookies()
        }
    }

    private func displayName() -> String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { return trimmed }
        let local = email.trimmingCharacters(in: .whitespaces)
            .split(separator: "@").first.map(String.init) ?? "Muse"
        return local.isEmpty ? "Muse" : local
    }

    private func finishAdd(cookies: [StoredCookie]) {
        let account = Account(
            name: displayName(),
            email: email.trimmingCharacters(in: .whitespaces),
            proxy: proxy.trimmingCharacters(in: .whitespaces),
            timezone: timezone.trimmingCharacters(in: .whitespaces),
            loginState: .loggedIn,
            lastVerifiedAt: Date())
        store.addAccount(account, cookies: cookies)
        store.activeAccountID = account.id
        presentationMode.wrappedValue.dismiss()
    }

    private func loginWithPassword() {
        statusMessage = nil
        checkpointURL = nil
        isBusy = true
        Task {
            let outcome = await MetaLoginService.shared.login(
                email: email.trimmingCharacters(in: .whitespaces),
                password: password,
                proxyText: proxy.trimmingCharacters(in: .whitespaces))
            await MainActor.run {
                isBusy = false
                handleOutcome(outcome)
            }
        }
    }

    private func submitTwoFactor() {
        guard let form = pendingForm else { return }
        statusMessage = nil
        isBusy = true
        Task {
            let outcome = await MetaLoginService.shared.submitTwoFactor(
                sessionID: form.sessionID,
                code: twoFactorCode.trimmingCharacters(in: .whitespaces))
            await MainActor.run {
                isBusy = false
                pendingForm = nil
                twoFactorCode = ""
                handleOutcome(outcome)
            }
        }
    }

    private func loginWithCookies() {
        statusMessage = nil
        let cookies = MetaLoginService.parsePastedCookies(cookieText)
        guard !cookies.isEmpty else {
            statusMessage = "没有解析到 muse.ai / meta.com 的 Cookie，请检查粘贴内容。"
            return
        }
        isBusy = true
        Task {
            let ok = await MetaLoginService.shared.verify(
                cookies: cookies,
                proxyText: proxy.trimmingCharacters(in: .whitespaces))
            await MainActor.run {
                isBusy = false
                if ok {
                    finishAdd(cookies: cookies)
                } else {
                    statusMessage = "Cookie 无效或已过期，请重新导出后粘贴。"
                }
            }
        }
    }

    private func handleOutcome(_ outcome: LoginOutcome) {
        switch outcome {
        case .success(let cookies):
            finishAdd(cookies: cookies)
        case .needsTwoFactor(let form):
            pendingForm = form
            statusMessage = "Meta 要求二次验证，请输入验证码。"
        case .needsVerification(let url):
            checkpointURL = url
            statusMessage = "Meta 需要在浏览器里完成身份验证。"
        case .wrongPassword:
            statusMessage = "密码错误，请检查后重试。"
        case .failed(let message):
            statusMessage = message
        }
    }

    private func testProxy() {
        proxyTest = nil
        testingProxy = true
        Task {
            let result = await ProxyConfig.test(
                proxyText: proxy.trimmingCharacters(in: .whitespaces))
            await MainActor.run {
                proxyTest = result
                testingProxy = false
            }
        }
    }
}
