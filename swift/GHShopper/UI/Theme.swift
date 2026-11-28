import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255, opacity: Double((hex >> 24) & 0xff) / 255)
    }

    /// A colour that switches with light / dark mode.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { t in
            let v = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
                           blue: CGFloat(v & 0xff) / 255, alpha: CGFloat((v >> 24) & 0xff) / 255)
        })
    }
}

/// Brand colours (same values as the Flutter app).
enum GH {
    static let burgundy = Color(light: 0xFF5C0B16, dark: 0xFFC9606F)
    static let burgundyDeep = Color(hex: 0xFF350304)
    static let gold = Color(hex: 0xFFB08A45)
    static let goldLight = Color(hex: 0xFFEADCBA)
    static let sand = Color(light: 0xFFF3EBDF, dark: 0xFF2A221D)

    static let bg = Color(light: 0xFFF4EEE6, dark: 0xFF100C0A)
    static let card = Color(light: 0xFFFFFFFF, dark: 0xFF1E1916)
    static let separator = Color(light: 0xFFEDE5DA, dark: 0xFF332A25)
    static let label = Color(light: 0xFF1F1915, dark: 0xFFF3EBE2)
    static let secondary = Color(light: 0xFF7A6C66, dark: 0xFFB2A49B)
    static let tertiary = Color(light: 0xFFB9AEA7, dark: 0xFF6E625B)
    static let imageBg = Color(light: 0xFFF7F2EB, dark: 0xFF2A2420)
    static let border = Color(light: 0xFFE4D8C8, dark: 0xFF3D332D)
    static let panel = Color(light: 0xFFF2EAE0, dark: 0xFF29221E)
    static let sidebar = Color(light: 0xFFEFE7DC, dark: 0xFF161210)

    static let green = Color(hex: 0xFF1FA35B)
    static let red = Color(hex: 0xFFE5383B)
    static let amber = Color(hex: 0xFFF08C00)
    static let blue = Color(hex: 0xFF2F7CF6)
    static let purple = Color(hex: 0xFF8E4FD8)
    static let teal = Color(hex: 0xFF13A8A8)
    static let pink = Color(hex: 0xFFE5508C)

    static let statusRequested = blue
    static let statusPurchased = amber
    static let statusArrived = green
    static let statusDelivered = purple

    static let avatars: [Color] = [0xFF5C0B16, 0xFFB08A45, 0xFF2B2522, 0xFF8C5A3C, 0xFF6F7556, 0xFF4F5B6B, 0xFF9B6B6B, 0xFF7D6A4F].map { Color(hex: $0) }
    static func avatar(for name: String) -> Color {
        avatars[name.unicodeScalars.reduce(0) { $0 + Int($1.value) } % avatars.count]
    }
}

/// Brand font (IBM Plex Sans Arabic). Sizes follow Dynamic Type.
enum Font_ {
    static func plex(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        let name: String
        switch weight {
        case .bold, .heavy, .black: name = "IBMPlexSansArabic-Bold"
        case .semibold: name = "IBMPlexSansArabic-SemiBold"
        case .medium: name = "IBMPlexSansArabic-Medium"
        default: name = "IBMPlexSansArabic-Regular"
        }
        return .custom(name, size: size, relativeTo: style)
    }
}

extension Font {
    static let ghLargeTitle = Font_.plex(30, .bold, relativeTo: .largeTitle)
    static let ghTitle = Font_.plex(20, .bold, relativeTo: .title2)
    static let ghHeadline = Font_.plex(16, .semibold, relativeTo: .headline)
    static let ghBody = Font_.plex(16, .regular, relativeTo: .body)
    static let ghSub = Font_.plex(13.5, .regular, relativeTo: .subheadline)
    static let ghSmall = Font_.plex(12, .medium, relativeTo: .caption)
    static let ghMoney = Font_.plex(16, .semibold, relativeTo: .body).monospacedDigit()
    static let ghBrand = Font.custom("CormorantGaramond-Light", size: 22, relativeTo: .title3)
}

/// Global UIKit appearance so navigation bars, tab bars and lists use the brand font.
enum Appearance {
    static func apply() {
        let font = { (size: CGFloat, name: String) in UIFont(name: name, size: size) ?? .systemFont(ofSize: size) }
        let nav = UINavigationBarAppearance()
        nav.configureWithTransparentBackground()
        nav.backgroundColor = UIColor(GH.bg)
        nav.titleTextAttributes = [.font: font(17, "IBMPlexSansArabic-SemiBold"), .foregroundColor: UIColor(GH.label)]
        nav.largeTitleTextAttributes = [.font: font(30, "IBMPlexSansArabic-Bold"), .foregroundColor: UIColor(GH.label)]
        let scrolled = UINavigationBarAppearance()
        scrolled.configureWithDefaultBackground()
        scrolled.titleTextAttributes = nav.titleTextAttributes
        scrolled.largeTitleTextAttributes = nav.largeTitleTextAttributes
        UINavigationBar.appearance().standardAppearance = scrolled
        UINavigationBar.appearance().compactAppearance = scrolled
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().tintColor = UIColor(GH.burgundy)

        let tab = UITabBarAppearance()
        tab.configureWithDefaultBackground()
        let item = UITabBarItemAppearance()
        item.normal.titleTextAttributes = [.font: font(11, "IBMPlexSansArabic-Medium")]
        item.selected.titleTextAttributes = [.font: font(11, "IBMPlexSansArabic-SemiBold")]
        tab.stackedLayoutAppearance = item
        tab.inlineLayoutAppearance = item
        tab.compactInlineLayoutAppearance = item
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab

        UISegmentedControl.appearance().setTitleTextAttributes([.font: font(13, "IBMPlexSansArabic-Medium")], for: .normal)
    }
}
