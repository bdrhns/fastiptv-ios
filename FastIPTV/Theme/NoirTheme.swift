import SwiftUI

/// FastIPTV Gece Yarısı & Elektrik İndigo Tasarım Sistemi
/// Windows `NoirTheme.qml` ile birebir renk ve cam atmosferi.
enum NoirTheme {
    // MARK: - Gece Yarısı Koyu Zemin Paleti
    static let bg = Color(hex: 0x070912)
    static let bgElevated = Color(hex: 0x0B0E1A)
    static let surface = Color(hex: 0x0E1322)
    static let surfaceHover = Color(hex: 0x151C30)
    static let selected = Color(hex: 0x050710)
    static let shadow = Color(hex: 0x1B2238)
    static let shadowStrong = Color(hex: 0x2A3454)
    static let hairline = Color(hex: 0x161D31)
    static let border = Color(hex: 0x1D2640)
    static let borderHover = Color(hex: 0x3B4B78)
    static let borderActive = Color(hex: 0x6366F1)

    // MARK: - Metin Paleti
    static let text = Color(hex: 0xF5F7FF)
    static let textSoft = Color(hex: 0xCBD5F0)
    static let muted = Color(hex: 0x8290B5)
    static let dim = Color(hex: 0x556185)

    // MARK: - FastIPTV İmza Vurgu Paleti: Elektrik İndigo × Buz Siyan
    static let brand = Color(hex: 0x6366F1)
    static let brandBright = Color(hex: 0x818CF8)
    static let brandDark = Color(hex: 0x4F46E5)
    static let brandCyan = Color(hex: 0x22D3EE)
    static let brandDeep = Color(hex: 0x1B1F44)
    static let brandGlow = Color(hex: 0x6366F1, alpha: 0.30)

    // MARK: - Harici Platform Puan Renkleri
    static let imdb = Color(hex: 0xF5C518)
    static let letterboxd = Color(hex: 0x10B981)
    static let letterboxdText = Color(hex: 0x6EE7B7)
    static let accentSoft = Color(hex: 0x0B2E24)
    static let danger = Color(hex: 0xEF4444)

    // MARK: - Cam & Atmosfer Katmanları
    static let glassBg = Color(hex: 0x080B16, alpha: 0.84)
    static let glassStrong = Color(hex: 0x060811, alpha: 0.92)
    static let glassBorder = Color(hex: 0x818CF8, alpha: 0.16)
    static let glassSpecular = Color(hex: 0x818CF8, alpha: 0.35)

    // MARK: - Geometri
    static let radiusSm: CGFloat = 6
    static let radiusMd: CGFloat = 10
    static let radiusLg: CGFloat = 14

    static let brandGradient = LinearGradient(
        colors: [brand, brandCyan],
        startPoint: .leading,
        endPoint: .trailing
    )

    static func monogram(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "?" }
        let parts = trimmed.split(whereSeparator: { $0.isWhitespace })
        if parts.count >= 2, let f = parts.first?.first, let l = parts.last?.first {
            return String([f, l]).uppercased()
        }
        return String(trimmed.prefix(2)).uppercased()
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}
