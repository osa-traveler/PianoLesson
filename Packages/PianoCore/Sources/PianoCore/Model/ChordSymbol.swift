/// コードネーム（MusicXML の harmony）。譜面の五線の上に表示するだけで、発音や判定には使わない。
public struct ChordSymbol: Hashable, Sendable, Codable {
    /// 付加・変化・省略する音（MusicXML の degree）
    public struct Degree: Hashable, Sendable, Codable {
        public enum Kind: String, Sendable, Codable { case add, alter, subtract }
        public var value: Int
        public var alter: Int
        public var kind: Kind

        public init(value: Int, alter: Int = 0, kind: Kind) {
            self.value = value
            self.alter = alter
            self.kind = kind
        }
    }

    /// 書かれている位置
    public var tick: Int
    /// 書かれている小節の index
    public var measureIndex: Int
    /// 根音（nil = N.C.）
    public var rootStep: Step?
    public var rootAlter: Int
    /// MusicXML の kind の値（major、minor-seventh など）
    public var kind: String
    /// kind の text 属性（楽譜に書かれた表記。あればこれを優先する）
    public var kindText: String?
    public var bassStep: Step?
    public var bassAlter: Int
    public var degrees: [Degree]

    public init(tick: Int, measureIndex: Int, rootStep: Step?, rootAlter: Int = 0, kind: String,
                kindText: String? = nil, bassStep: Step? = nil, bassAlter: Int = 0, degrees: [Degree] = []) {
        self.tick = tick
        self.measureIndex = measureIndex
        self.rootStep = rootStep
        self.rootAlter = rootAlter
        self.kind = kind
        self.kindText = kindText
        self.bassStep = bassStep
        self.bassAlter = bassAlter
        self.degrees = degrees
    }

    /// 表示する文字列（例: F♯m7(11)、C/E、N.C.）
    public var displayName: String {
        guard let rootStep else { return "N.C." }
        var s = Self.noteName(rootStep, rootAlter)
        s += kindText ?? Self.suffix(kind)
        let shown = degrees.map { d -> String in
            switch d.kind {
            case .add, .alter: Self.accidental(d.alter) + String(d.value)
            case .subtract: "omit" + String(d.value)
            }
        }
        if !shown.isEmpty { s += "(" + shown.joined(separator: ",") + ")" }
        if let bassStep { s += "/" + Self.noteName(bassStep, bassAlter) }
        return s
    }

    static func noteName(_ step: Step, _ alter: Int) -> String { step.letter + accidental(alter) }

    static func accidental(_ alter: Int) -> String {
        switch alter {
        case 1: "♯"
        case 2: "𝄪"
        case -1: "♭"
        case -2: "𝄫"
        default: ""
        }
    }

    /// kind の値から表記を決める（text 属性が無いとき）
    static func suffix(_ kind: String) -> String {
        switch kind {
        case "major": ""
        case "minor": "m"
        case "augmented": "aug"
        case "diminished": "dim"
        case "dominant": "7"
        case "major-seventh": "maj7"
        case "minor-seventh": "m7"
        case "diminished-seventh": "dim7"
        case "augmented-seventh": "aug7"
        case "half-diminished": "m7♭5"
        case "major-minor": "m(maj7)"
        case "major-sixth": "6"
        case "minor-sixth": "m6"
        case "dominant-ninth": "9"
        case "major-ninth": "maj9"
        case "minor-ninth": "m9"
        case "dominant-11th": "11"
        case "major-11th": "maj11"
        case "minor-11th": "m11"
        case "dominant-13th": "13"
        case "major-13th": "maj13"
        case "minor-13th": "m13"
        case "suspended-second": "sus2"
        case "suspended-fourth": "sus4"
        case "power": "5"
        default: ""
        }
    }
}
