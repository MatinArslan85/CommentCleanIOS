import SwiftUI

enum M3Color {
    static let shell = Color(hex: 0xF8FAFD)
    static let surface = Color.white
    static let surfaceVariant = Color(hex: 0xEDF2FC)
    static let outline = Color(hex: 0xE1E5EA)
    static let outlineStrong = Color(hex: 0xC4C7C5)
    static let text = Color(hex: 0x1F1F1F)
    static let textSecondary = Color(hex: 0x444746)
    static let textMuted = Color(hex: 0x747775)
    static let primary = Color(hex: 0x0B57D0)
    static let primaryContainer = Color(hex: 0xD3E3FD)
    static let onPrimaryContainer = Color(hex: 0x041E49)

    static let safeBg = Color(hex: 0xE6F4EA)
    static let safeText = Color(hex: 0x137333)
    static let warnBg = Color(hex: 0xFEF7E0)
    static let warnText = Color(hex: 0xB06000)
    static let dangerBg = Color(hex: 0xFCE8E6)
    static let dangerText = Color(hex: 0xC5221F)

    static let ytBg = Color(hex: 0xFCE8E6)
    static let ytText = Color(hex: 0xC5221F)
    static let igBg = Color(hex: 0xFDF0F6)
    static let igText = Color(hex: 0xC2185B)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

struct PlatformBadge: View {
    let platform: SocialPlatform

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: platform == .youtube ? "play.rectangle.fill" : "camera.fill")
                .font(.system(size: 10, weight: .semibold))
            Text(platform.title)
                .font(.system(size: 11, weight: .semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(platform == .youtube ? M3Color.ytBg : M3Color.igBg)
        .foregroundStyle(platform == .youtube ? M3Color.ytText : M3Color.igText)
        .clipShape(Capsule())
    }
}

struct StatusBadge: View {
    let status: CommentStatus

    private var colors: (bg: Color, fg: Color) {
        switch status {
        case .active: (Color(hex: 0xEEF2F6), M3Color.textSecondary)
        case .queued, .deleting: (M3Color.primaryContainer, M3Color.onPrimaryContainer)
        case .deleted: (M3Color.safeBg, M3Color.safeText)
        case .failed: (M3Color.dangerBg, M3Color.dangerText)
        }
    }

    var body: some View {
        Text(status.label)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(colors.bg)
            .foregroundStyle(colors.fg)
            .clipShape(Capsule())
    }
}

struct M3CardStyle: ViewModifier {
    var cornerRadius: CGFloat = 16
    var borderColor: Color = M3Color.outline
    var background: Color = M3Color.surface

    func body(content: Content) -> some View {
        content
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(borderColor, lineWidth: 1)
            )
    }
}

extension View {
    func m3Card(
        cornerRadius: CGFloat = 16,
        borderColor: Color = M3Color.outline,
        background: Color = M3Color.surface
    ) -> some View {
        modifier(M3CardStyle(cornerRadius: cornerRadius, borderColor: borderColor, background: background))
    }
}
