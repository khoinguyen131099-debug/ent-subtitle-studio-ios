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

/// Lớp "kính" nổi, trong suốt (như các nút của Claude Duet).
/// iOS 26 trở lên dùng Liquid Glass của hệ thống; máy cũ hơn dùng lớp mờ thay thế.
struct GlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    var tint: Color? = nil
    var interactive = false
    var shadow = true

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(glass, in: shape)
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private var glass: Glass {
        var g = Glass.regular
        if let tint { g = g.tint(tint) }
        if interactive { g = g.interactive() }
        return g
    }
    #endif

    private func fallback(_ content: Content) -> some View {
        content
            .background(shape.fill(tint ?? Color.white.opacity(0.35)))
            .background(shape.fill(.ultraThinMaterial))
            .overlay(shape.strokeBorder(Color.white.opacity(0.75), lineWidth: 0.8))
            .overlay(shape.strokeBorder(Color.black.opacity(0.07), lineWidth: 0.5))
            .shadow(color: .black.opacity(shadow ? 0.10 : 0), radius: 12, y: 4)
    }
}

extension View {
    func glass<S: InsettableShape>(_ shape: S, tint: Color? = nil, interactive: Bool = false, shadow: Bool = true) -> some View {
        modifier(GlassModifier(shape: shape, tint: tint, interactive: interactive, shadow: shadow))
    }
}

/// Vùng mờ dần ở mép trên/dưới màn hình: nội dung cuộn chạy bên dưới, không còn dải màu đặc quanh tai thỏ.
struct EdgeFade: View {
    var top = true
    var dark = false
    var body: some View {
        let bg = dark ? Color.black : Theme.background
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
                .mask(LinearGradient(colors: [.black, .black.opacity(0.85), .clear],
                                     startPoint: top ? .top : .bottom, endPoint: top ? .bottom : .top))
                .opacity(dark ? 0 : 1)
            LinearGradient(colors: [bg.opacity(0.92), bg.opacity(0.55), bg.opacity(0)],
                           startPoint: top ? .top : .bottom, endPoint: top ? .bottom : .top)
        }
        .allowsHitTesting(false)
    }
}

/// Nút chính màu xanh (như QPushButton#primary), dạng viên thuốc nổi.
struct PrimaryButtonStyle: ButtonStyle {
    var color = Theme.primary
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 16).padding(.vertical, 9)
            .frame(minHeight: 40)
            .background(Capsule().fill(configuration.isPressed ? Theme.primaryHover : color))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.8))
            .shadow(color: color.opacity(0.28), radius: 8, y: 3)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Nút thường: kính trong suốt, bo tròn hẳn.
struct SoftButtonStyle: ButtonStyle {
    var fill = Theme.panel
    var stroke = Theme.borderStrong
    func makeBody(configuration: Configuration) -> some View {
        let tinted = fill != Theme.panel
        return configuration.label
            .font(.system(size: 14, weight: .medium))
            .foregroundColor(Theme.text)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(minHeight: 38)
            .glass(Capsule(), tint: tinted ? fill.opacity(0.85) : nil, shadow: false)
            .overlay(Capsule().strokeBorder(tinted ? stroke : Color.clear, lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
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
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.border.opacity(0.8), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
    }
}
