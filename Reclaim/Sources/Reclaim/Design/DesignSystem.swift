import AppKit
import SwiftUI
import ReclaimCore

/// Reclaim's design tokens (docs/UI-OVERHAUL.md §4). Every new screen takes spacing, type and
/// colour from here instead of literals, so the app keeps one look.
enum DS {
    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
        /// Horizontal padding of a screen's content.
        static let page: CGFloat = 48
        /// Gap between a screen's sections.
        static let section: CGFloat = 28
    }

    enum Radius {
        static let control: CGFloat = 8
        static let group: CGFloat = 12
        static let tile: CGFloat = 12
    }

    /// Larger than the macOS default (13 pt) on purpose: the app has to be easy to read for
    /// older eyes. Nothing a person must read goes below `label`.
    enum Font {
        static let hero = SwiftUI.Font.system(size: 64, weight: .bold)
        static let heroMedium = SwiftUI.Font.system(size: 44, weight: .bold)
        static let title = SwiftUI.Font.system(size: 30, weight: .bold)
        static let headline = SwiftUI.Font.system(size: 17, weight: .semibold)
        static let rowTitle = SwiftUI.Font.system(size: 17, weight: .medium)
        static let body = SwiftUI.Font.system(size: 15)
        static let bodyStrong = SwiftUI.Font.system(size: 15, weight: .semibold)
        static let label = SwiftUI.Font.system(size: 13)
        static let badge = SwiftUI.Font.system(size: 12, weight: .semibold)
        static let sidebarRow = SwiftUI.Font.system(size: 14.5, weight: .regular)
        static let sidebarSection = SwiftUI.Font.system(size: 12.5, weight: .medium)
    }

    enum Color {
        /// Only for space that has been freed.
        static let freed = SwiftUI.Color(light: 0x1A7F37, dark: 0x32D74B)
        /// Only for actions that delete (button fill; white text on it is ≥ 4.5:1).
        static let destructive = SwiftUI.Color(light: 0xC2410C, dark: 0xC2410C)
        /// Warning text and icons; lighter in dark mode so it stays ≥ 4.5:1 on the window.
        static let warning = SwiftUI.Color(light: 0xB23A0A, dark: 0xFF9F5A)
        /// Text that supports a label; still ≥ 4.5:1 on the window background.
        static let secondaryText = SwiftUI.Color(light: 0x56565B, dark: 0xAEAEB2)
        static let separator = SwiftUI.Color(nsColor: .separatorColor)
        static let fill = SwiftUI.Color(nsColor: .quaternaryLabelColor)
        static let groupBackground = SwiftUI.Color(nsColor: .controlBackgroundColor)
        static let hover = SwiftUI.Color.primary.opacity(0.05)
        static let photos = SwiftUI.Color(light: 0x0A84FF, dark: 0x0A84FF)
        static let messages = SwiftUI.Color(light: 0x30B0C7, dark: 0x40C8E0)
        static let livePhotos = SwiftUI.Color(light: 0x5E5CE6, dark: 0x7D7AFF)
        static let other = SwiftUI.Color(light: 0xAEAEB2, dark: 0x636366)
        static let track = SwiftUI.Color(light: 0xE8E8ED, dark: 0x3A3A3C)
    }

    /// Sizes as the UI shows them (one rounding rule, decimal units).
    static func size(_ bytes: Int64) -> String { ByteFormat.short(bytes) }
}

extension Color {
    /// A colour that follows light and dark mode, from two 0xRRGGBB values.
    init(light: UInt32, dark: UInt32) {
        func ns(_ hex: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? ns(dark) : ns(light)
        })
    }
}
