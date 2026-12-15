// Màu và kiểu nút lấy từ theme.qss của bản Windows (nền kem, xanh ngọc nhạt).
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

enum Theme {
    static let background = Color(hex: 0xF6F4EF)
    static let panel = Color(hex: 0xFFFDF9)
    static let border = Color(hex: 0xE7E1D4)
    static let borderStrong = Color(hex: 0xDDD6C8)
    static let text = Color(hex: 0x3C4643)
    static let muted = Color(hex: 0x6F7A76)
    static let muted2 = Color(hex: 0x7C8581)
    static let primary = Color(hex: 0x5E9483)
    static let primaryHover = Color(hex: 0x528474)
    static let selectedTab = Color(hex: 0xDCEAE3)
    static let selectedTabText = Color(hex: 0x2F5C4F)
    static let promptButton = Color(hex: 0xF4D58D)
    static let promptBorder = Color(hex: 0xDDB75A)
    static let progress = Color(hex: 0x8CBBA9)
    static let progressTrack = Color(hex: 0xEAE5DA)
    static let header = Color(hex: 0xF0ECE3)
    static let groupTitle = Color(hex: 0x4A776A)

    static let rowReview = Color(hex: 0xFFF4D6)
    static let rowFailed = Color(hex: 0xFBE3E0)
    static let rowTranslating = Color(hex: 0xE6F0F7)
    static let danger = Color(hex: 0xB5483B)

    static func statusColor(_ s: TranslationStatus) -> Color {
        switch s {
        case .completed: return Color(hex: 0x3F7D5F)
        case .needsReview: return Color(hex: 0xA07414)
        case .failed: return danger
        case .translating: return Color(hex: 0x3D6F95)
        case .pending, .unknown: return muted
        }
    }

    static func rowColor(_ s: TranslationStatus) -> Color {
        switch s {
        case .needsReview: return rowReview
        case .failed: return rowFailed
        case .translating: return rowTranslating
        default: return panel
        }
    }
}

/// Nút chính màu xanh (như QPushButton#primary).
struct PrimaryButtonStyle: ButtonStyle {
    var color = Theme.primary
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .frame(minHeight: 38)
            .background(RoundedRectangle(cornerRadius: 8).fill(configuration.isPressed ? Theme.primaryHover : color))
    }
}

/// Nút thường: nền sáng, viền be.
struct SoftButtonStyle: ButtonStyle {
    var fill = Theme.panel
    var stroke = Theme.borderStrong
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .medium))
            .foregroundColor(Theme.text)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(minHeight: 36)
            .background(RoundedRectangle(cornerRadius: 8).fill(configuration.isPressed ? Theme.header : fill))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(stroke, lineWidth: 1))
    }
}

/// Khung nhóm có tiêu đề (như QGroupBox).
struct GroupBoxView<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.groupTitle)
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border, lineWidth: 1))
    }
}
