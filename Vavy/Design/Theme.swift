import SwiftUI
import UIKit

/// Colors from the design, with dark-mode counterparts.
enum Palette {
    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }

    static let background = dynamic(0xF2F4F3, 0x0E1513)
    static let surface = dynamic(0xFFFFFF, 0x18211E)
    static let surfaceSunken = dynamic(0xF2F4F3, 0x111A17)
    static let locked = dynamic(0xE8ECEA, 0x1C2622)
    static let lockedIcon = dynamic(0xD6DCD9, 0x2A3531)

    static let ink = dynamic(0x13201C, 0xE9EFEC)
    static let muted = dynamic(0x55635E, 0x9DAAA5)
    static let mutedStrong = dynamic(0x3F4B47, 0xB7C2BE)
    static let line = dynamic(0xE1E6E3, 0x2A3531)
    static let lineStrong = dynamic(0xD6DCD9, 0x34403B)
    static let dashed = dynamic(0xB9C4BF, 0x45524D)

    /// Primary green for fills (white text on top).
    static let green = Color(hex: 0x0E6B54)
    static let greenDeep = Color(hex: 0x0A5241)
    /// Green used for text and icons on the page background.
    static let greenText = dynamic(0x0E6B54, 0x7FD1B4)
    static let greenInk = dynamic(0x0A4F3E, 0x9BE0C6)
    static let mint = dynamic(0xDCEDE6, 0x163B31)
    static let onGreenMuted = Color(hex: 0xCFE8DF)
    static let onGreenSoft = Color(hex: 0xE3F2EC)

    static let clay = Color(hex: 0xB5401C)
    static let clayDeep = Color(hex: 0x9A3514)
    static let clayText = dynamic(0x9A3514, 0xF4A68B)
    static let clayInk = dynamic(0x8E2F12, 0xF7B9A2)
    static let blush = dynamic(0xFCE6DD, 0x3B2219)
    static let blushText = Color(hex: 0xFFE3D8)
    static let blushInkDeep = dynamic(0x5A2A1A, 0xF4C7B6)

    static let coral = dynamic(0xE8613C, 0xF07A55)
    static let gold = Color(hex: 0xF2B33D)
    static let goldSoft = dynamic(0xFFF3D6, 0x3A2E12)
    static let goldInk = dynamic(0x7A5300, 0xF2C66B)
    static let aqua = Color(hex: 0x7FD1B4)
    static let night = dynamic(0x13201C, 0x0A100E)
    static let nightMuted = Color(hex: 0xC9D6D1)

    static func accent(_ accent: PackAccent?) -> (fill: Color, soft: Color, text: Color) {
        switch accent ?? .green {
        case .green: (green, mint, greenText)
        case .clay: (clay, blush, clayText)
        case .gold: (Color(hex: 0xB07A12), goldSoft, goldInk)
        }
    }
}

extension Color {
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

// MARK: - Typography

extension Font {
    /// Be Vietnam Pro at a design size, scaling with Dynamic Type.
    static func vavy(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let name = switch weight {
        case .heavy, .black: "BeVietnamPro-ExtraBold"
        case .bold: "BeVietnamPro-Bold"
        case .semibold: "BeVietnamPro-SemiBold"
        case .medium: "BeVietnamPro-Medium"
        default: "BeVietnamPro-Regular"
        }
        let style: Font.TextStyle = switch size {
        case ..<12: .caption2
        case ..<13: .caption
        case ..<14: .footnote
        case ..<16: .subheadline
        case ..<18: .body
        case ..<21: .title3
        case ..<25: .title2
        case ..<31: .title
        default: .largeTitle
        }
        return .custom(name, size: size, relativeTo: style)
    }
}

/// Small uppercase label used throughout the design ("MỤC TIÊU HÔM NAY").
struct Eyebrow: View {
    var text: String
    var color: Color = Palette.muted
    init(_ text: String, color: Color = Palette.muted) { self.text = text; self.color = color }
    var body: some View {
        Text(text.uppercased())
            .font(.vavy(12, .bold))
            .tracking(0.4)
            .foregroundStyle(color)
    }
}
