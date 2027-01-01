/// How a text is set, where that differs from what the look of its page says. nil is the look's own.
public struct TextStyle: Codable, Hashable, Sendable {
    /// Fonts every Mac has, with the letters of all the app's languages.
    public enum Face: String, Codable, CaseIterable, Sendable {
        case avenir, helvetica, futura, condensed, baskerville, georgia, didot, bodoni, clarendon, typewriter, handwriting, script, brush

        public var title: String {
            switch self {
            case .avenir: "AvenirNext-Medium"
            case .helvetica: "HelveticaNeue-Bold"
            case .futura: "Futura-Medium"
            case .condensed: "AvenirNextCondensed-DemiBold"
            case .baskerville: "Baskerville-SemiBold"
            case .georgia: "Georgia-Bold"
            case .didot: "Didot"
            case .bodoni: "BodoniSvtyTwoITCTT-Bold"
            case .clarendon: "Superclarendon-Bold"
            case .typewriter: "AmericanTypewriter-Semibold"
            case .handwriting: "BradleyHandITCTT-Bold"
            case .script: "SnellRoundhand-Bold"
            case .brush: "SignPainter-HouseScript"
            }
        }
        /// For more than a few words, and for small letters.
        public var text: String {
            switch self {
            case .avenir: "AvenirNext-Regular"
            case .helvetica: "HelveticaNeue-Light"
            case .condensed: "AvenirNextCondensed-Medium"
            case .baskerville: "Baskerville"
            case .georgia: "Georgia"
            case .bodoni: "BodoniSvtyTwoITCTT-Book"
            case .clarendon: "Superclarendon-Regular"
            case .typewriter: "AmericanTypewriter"
            case .script: "SnellRoundhand"
            case .futura, .didot, .handwriting, .brush: title
            }
        }
        var hasSerifs: Bool { [.baskerville, .georgia, .didot, .bodoni, .clarendon, .typewriter, .script, .brush].contains(self) }
    }
    public enum Align: String, Codable, CaseIterable, Sendable { case left, center, right }
    public enum Colour: String, Codable, CaseIterable, Sendable {
        case white, black, grey, gold, red, green, navy
        public var ink: Look.Ink {
            switch self {
            case .white: Look.hex(0xFFFFFF)
            case .black: Look.hex(0x212121)
            case .grey: Look.hex(0x86868B)
            case .gold: Look.hex(0xB08D57)
            case .red: Look.hex(0xA8412F)
            case .green: Look.hex(0x3B6B52)
            case .navy: Look.hex(0x24476B)
            }
        }
    }

    public var face: Face?, size: Double?, align: Align?, colour: Colour?
    /// `size` in points; on the cover it is the largest size, a long text gets smaller.
    public init(face: Face? = nil, size: Double? = nil, align: Align? = nil, colour: Colour? = nil) { self.face = face; self.size = size; self.align = align; self.colour = colour }
}

/// All that is needed to draw letters, apart from their size.
public struct Lettering: Hashable, Sendable {
    public let font: String, align: TextStyle.Align
    /// nil is the ink of the paper it stands on.
    public let ink: Look.Ink?
    public init(_ font: String, align: TextStyle.Align = .left, ink: Look.Ink? = nil) { self.font = font; self.align = align; self.ink = ink }
}

extension Look {
    func title(_ style: TextStyle?) -> Lettering { Lettering(style?.face?.title ?? titleFont, align: style?.align ?? .left, ink: style?.colour?.ink) }
    func text(_ style: TextStyle?) -> Lettering { Lettering(style?.face?.text ?? textFont, align: style?.align ?? .left, ink: style?.colour?.ink) }
}
