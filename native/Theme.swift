import SwiftUI

// MARK: - Colors (layout language mirrors 叠号's mobile UI)

extension Color {
    /// Primary blue (buttons, selected service, links).
    static let museBlue = Color(red: 0.07, green: 0.36, blue: 0.92)
    /// Page background: very light gray-blue.
    static let appBackground = Color(red: 0.96, green: 0.97, blue: 0.98)
    /// Card border.
    static let cardBorder = Color(red: 0.90, green: 0.92, blue: 0.95)
    /// Secondary gray text.
    static let secondaryText = Color(red: 0.45, green: 0.48, blue: 0.55)
    /// Pale blue pill background (e.g. quota / info chips).
    static let paleBlue = Color(red: 0.93, green: 0.96, blue: 1.0)
}

// MARK: - Muse avatar (fresh drawing: blue rounded square + white "M")

struct MuseAvatar: View {
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(Color.museBlue)
            Text("M")
                .font(.system(size: size * 0.52, weight: .heavy, design: .rounded))
                .foregroundColor(.white)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Login status

struct LoginStatusView: View {
    var state: LoginState

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)
            Text(label)
                .font(.system(size: 13))
                .foregroundColor(.secondaryText)
        }
    }

    private var dotColor: Color {
        switch state {
        case .loggedIn: return .green
        case .loggedOut: return .red
        case .needsVerification: return .orange
        case .unknown: return .gray
        }
    }

    private var label: String {
        switch state {
        case .loggedIn: return "已登录"
        case .loggedOut: return "登录已过期"
        case .needsVerification: return "需要验证"
        case .unknown: return "未验证"
        }
    }
}

// MARK: - Small helpers

/// Gray section label used above form fields (mirrors the add-account sheet).
struct FieldLabel: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundColor(.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Short date string, e.g. 2026年12月16日.
func shortDateString(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "zh_CN")
    formatter.dateFormat = "yyyy年M月d日"
    return formatter.string(from: date)
}
