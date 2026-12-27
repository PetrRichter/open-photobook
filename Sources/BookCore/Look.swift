/// Paper colour, text colour and fonts of a page.
public enum Look: String, Codable, Sendable, CaseIterable {
    case white, warm, sky, forest, night

    public struct Ink: Hashable, Sendable { public let red, green, blue: Double }
    private static func hex(_ v: Int) -> Ink { Ink(red: Double(v >> 16) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255) }

    public var paper: Ink {
        switch self {
        case .white: Self.hex(0xFFFFFF)
        case .warm: Self.hex(0xF7EFE2)
        case .sky: Self.hex(0xE4EEF3)
        case .forest: Self.hex(0x22362D)
        case .night: Self.hex(0x1F1F21)
        }
    }
    public var ink: Ink {
        switch self {
        case .white: Self.hex(0x212121)
        case .warm: Self.hex(0x43291A)
        case .sky: Self.hex(0x17364A)
        case .forest: Self.hex(0xF1EBDD)
        case .night: Self.hex(0xF2F2F2)
        }
    }
    var hasSerifs: Bool { self == .warm || self == .forest }
    public var titleFont: String { hasSerifs ? "Baskerville-SemiBold" : "AvenirNext-Medium" }
    public var textFont: String { hasSerifs ? "Baskerville" : "AvenirNext-Regular" }
}
