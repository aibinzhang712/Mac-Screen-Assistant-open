import SwiftUI

enum DSLayout {
    static let mainWindowWidth: CGFloat = 580
    static let mainWindowHeight: CGFloat = 560
    static let popoverWidth: CGFloat = 360
    static let centerQuickPanelWidth: CGFloat = 740
}

/// Use a single content tree. Its ideal height sizes the panel, and when
/// space is constrained only the controls scroll between the fixed bars.
struct PanelScrollRegion<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ScrollView(.vertical) {
            content.fixedSize(horizontal: false, vertical: true)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity)
    }
}

enum DSFont {
    static let appTitle = Font.system(size: 15, weight: .semibold)
    static let popoverTitle = Font.system(size: 14, weight: .semibold)
    static let sectionHeader = Font.system(size: 13, weight: .semibold)
    static let rowTitle = Font.system(size: 13, weight: .regular)
    static let cardTitle = Font.system(size: 13, weight: .regular)
    static let rowSubtitle = Font.system(size: 11, weight: .regular)
    static let popoverSubtitle = Font.system(size: 12, weight: .regular)
    static let caption = Font.system(size: 11, weight: .regular)
    static let chip = Font.system(size: 10, weight: .regular)
    static let button = Font.system(size: 12, weight: .regular)
    static let keycap = Font.system(size: 10, weight: .regular)
    static let percent = Font.system(size: 12, weight: .regular).monospacedDigit()
}

enum DSText {
    static func primary(_ d: Bool) -> Color {
        d ? Color.white.opacity(0.88) : Color.black.opacity(0.86)
    }

    static func secondary(_ d: Bool) -> Color {
        d ? Color.white.opacity(0.56) : Color.black.opacity(0.52)
    }

    static func tertiary(_ d: Bool) -> Color {
        d ? Color.white.opacity(0.34) : Color.black.opacity(0.34)
    }
}

enum DSAccent {
    static func blue(_ d: Bool) -> Color {
        d ? Color(red: 0.04, green: 0.52, blue: 1.0) : Color(red: 0.0, green: 0.478, blue: 1.0)
    }

    static func green(_ d: Bool) -> Color {
        d ? Color(red: 0.20, green: 0.80, blue: 0.42) : Color(red: 0.16, green: 0.74, blue: 0.36)
    }
}

enum DSRadius {
    static let card: CGFloat = 11
    static let badge: CGFloat = 7
    static let keycap: CGFloat = 3.5
    static let headerBadge: CGFloat = 7
    static let notice: CGFloat = 10
}

enum DSSize {
    static let toggleWidth: CGFloat = 38
    static let toggleHeight: CGFloat = 20
    static let thumb: CGFloat = 16
    static let thumbWidth: CGFloat = 20
    static let thumbPressed: CGFloat = 23
    static let pillHeight: CGFloat = 24
}

struct DSTint {
    let light: [Color]
    let dark: [Color]
    let lightText: Color?
    let darkText: Color?

    init(light: [Color], dark: [Color], lightText: Color? = nil, darkText: Color? = nil) {
        self.light = light
        self.dark = dark
        self.lightText = lightText
        self.darkText = darkText
    }

    func colors(_ isDark: Bool) -> [Color] {
        isDark ? dark : light
    }

    func text(_ isDark: Bool) -> Color {
        if isDark {
            return darkText ?? dark.first ?? .primary
        } else {
            return lightText ?? light.first ?? .primary
        }
    }

    static let awake = DSTint(
        light: [Color(red: 0.98, green: 0.62, blue: 0.12), Color(red: 0.90, green: 0.42, blue: 0.06)],
        dark: [Color(red: 0.98, green: 0.62, blue: 0.12), Color(red: 0.90, green: 0.42, blue: 0.06)],
        lightText: Color(red: 0.68, green: 0.32, blue: 0.02),
        darkText: Color(red: 1.0, green: 0.76, blue: 0.38)
    )

    static let awakeTrack = DSTint(
        light: [Color(red: 1.0, green: 0.62, blue: 0.14), Color(red: 0.94, green: 0.42, blue: 0.08)],
        dark: [Color(red: 1.0, green: 0.62, blue: 0.14), Color(red: 0.94, green: 0.42, blue: 0.08)]
    )

    static let brightness = DSTint(
        light: [Color(red: 0.16, green: 0.50, blue: 0.98), Color(red: 0.08, green: 0.36, blue: 0.88)],
        dark: [Color(red: 0.30, green: 0.62, blue: 1.0), Color(red: 0.16, green: 0.42, blue: 0.94)],
        lightText: Color(red: 0.04, green: 0.34, blue: 0.82),
        darkText: Color(red: 0.52, green: 0.78, blue: 1.0)
    )

    static let clean = DSTint(
        light: [Color(red: 0.10, green: 0.64, blue: 0.62), Color(red: 0.04, green: 0.48, blue: 0.52)],
        dark: [Color(red: 0.18, green: 0.72, blue: 0.70), Color(red: 0.08, green: 0.54, blue: 0.58)],
        lightText: Color(red: 0.04, green: 0.42, blue: 0.45),
        darkText: Color(red: 0.42, green: 0.88, blue: 0.85)
    )

    static let startup = DSTint(
        light: [Color(red: 0.14, green: 0.66, blue: 0.38), Color(red: 0.06, green: 0.52, blue: 0.28)],
        dark: [Color(red: 0.20, green: 0.74, blue: 0.44), Color(red: 0.10, green: 0.58, blue: 0.34)],
        lightText: Color(red: 0.05, green: 0.43, blue: 0.22),
        darkText: Color(red: 0.42, green: 0.90, blue: 0.60)
    )

    static let nightShift = DSTint(
        light: [Color(red: 0.96, green: 0.50, blue: 0.12), Color(red: 0.86, green: 0.34, blue: 0.06)],
        dark: [Color(red: 1.0, green: 0.64, blue: 0.24), Color(red: 0.94, green: 0.44, blue: 0.14)],
        lightText: Color(red: 0.68, green: 0.28, blue: 0.03),
        darkText: Color(red: 1.0, green: 0.74, blue: 0.38)
    )

    static let night = DSTint(
        light: [Color(red: 0.44, green: 0.42, blue: 0.98), Color(red: 0.28, green: 0.30, blue: 0.76)],
        dark: [Color(red: 0.68, green: 0.72, blue: 1.0), Color(red: 0.48, green: 0.48, blue: 0.96)],
        lightText: Color(red: 0.30, green: 0.28, blue: 0.78),
        darkText: Color(red: 0.74, green: 0.76, blue: 1.0)
    )

    static let warning = DSTint(
        light: [Color(red: 0.98, green: 0.64, blue: 0.16), Color(red: 0.90, green: 0.44, blue: 0.10)],
        dark: [Color(red: 1.0, green: 0.68, blue: 0.24), Color(red: 0.94, green: 0.48, blue: 0.14)],
        lightText: Color(red: 0.68, green: 0.32, blue: 0.02),
        darkText: Color(red: 1.0, green: 0.76, blue: 0.38)
    )

    static let success = DSTint(
        light: [Color(red: 0.16, green: 0.72, blue: 0.40), Color(red: 0.10, green: 0.56, blue: 0.26)],
        dark: [Color(red: 0.36, green: 0.86, blue: 0.52), Color(red: 0.20, green: 0.72, blue: 0.40)],
        lightText: Color(red: 0.05, green: 0.44, blue: 0.22),
        darkText: Color(red: 0.44, green: 0.90, blue: 0.60)
    )

    static let danger = DSTint(
        light: [Color(red: 0.88, green: 0.24, blue: 0.22), Color(red: 0.78, green: 0.16, blue: 0.16)],
        dark: [Color(red: 1.0, green: 0.45, blue: 0.42), Color(red: 0.92, green: 0.30, blue: 0.28)],
        lightText: Color(red: 0.74, green: 0.14, blue: 0.14),
        darkText: Color(red: 1.0, green: 0.50, blue: 0.48)
    )

    static let info = DSTint(
        light: [Color(red: 0.16, green: 0.52, blue: 0.98), Color(red: 0.14, green: 0.42, blue: 0.94)],
        dark: [Color(red: 0.38, green: 0.68, blue: 1.0), Color(red: 0.26, green: 0.56, blue: 0.98)],
        lightText: Color(red: 0.04, green: 0.36, blue: 0.84),
        darkText: Color(red: 0.48, green: 0.76, blue: 1.0)
    )
}

enum DSMotion {
    static func snappy(_ reduce: Bool) -> Animation {
        reduce ? .easeInOut(duration: 0.15) : .spring(response: 0.30, dampingFraction: 0.80)
    }

    static func fade(_ reduce: Bool) -> Animation {
        .easeOut(duration: 0.18)
    }

    static func press(_ reduce: Bool) -> Animation? {
        reduce ? nil : .spring(response: 0.22, dampingFraction: 0.72)
    }
}
