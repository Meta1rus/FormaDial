import SwiftUI
import DialKit

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255,
                  blue: Double(hex & 255) / 255, opacity: 1)
    }
    static let ink = Color(hex: 0x20243B)
    static let muted = Color(hex: 0x666C84)
    static let paper = Color(hex: 0xF5F6FB)
    static let line = Color(hex: 0xE2E4EF)
    static let iris = Color(hex: 0x5C4DE8)
    static let softIris = Color(hex: 0xEEECFF)
    static let sea = Color(hex: 0x8FF2D7)
    static let deep = Color(hex: 0x1B1E35)
    static let dusk = Color(hex: 0xB6BCD9)
    static let good = Color(hex: 0x00775D)
}

struct ActionStyle: ButtonStyle {
    var primary = false
    var large = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: large ? 15 : 13, weight: .semibold))
            .padding(.horizontal, large ? 20 : 13)
            .frame(height: large ? 46 : 34)
            .foregroundStyle(primary ? Color.white : .ink)
            .background(primary ? Color.iris : Color.white, in: RoundedRectangle(cornerRadius: large ? 14 : 11))
            .overlay(RoundedRectangle(cornerRadius: large ? 14 : 11).stroke(primary ? .clear : Color.line))
            .shadow(color: primary && enabled ? Color.iris.opacity(0.20) : .clear, radius: 7, y: 3)
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.47)
    }
}

struct RoundButton: View {
    let name: String
    let tip: String
    var dark = false
    let action: () -> Void
    @LocalState private var over = false
    var body: some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(dark ? .white : Color.muted)
                .frame(width: 30, height: 30)
                .background(dark ? .white.opacity(over ? 0.22 : 0.10) : (over ? Color.softIris : .clear), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .help(tip)
        .accessibilityLabel(tip)
    }
}

extension Family {
    var accent: Color {
        switch self {
        case .image: .iris
        case .slides: Color(hex: 0xC3522D)
        case .sheet: Color(hex: 0x008765)
        case .document: Color(hex: 0x326ACF)
        case .video: Color(hex: 0xB04698)
        case .audio: Color(hex: 0x8E50C6)
        case .pdf: Color(hex: 0xCB3F56)
        }
    }
}

// Resolve the property wrapper even on Command Line Tools without SwiftUIMacros.
typealias LocalState<Value> = SwiftUI.State<Value>
