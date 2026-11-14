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

// MARK: - 構成音

extension ChordSymbol {
    /// 根音の音高クラス（C = 0）。N.C. なら nil
    public var rootPitchClass: Int? {
        rootStep.map { Self.pitchClass($0, rootAlter) }
    }

    /// 分数コードのベース音の音高クラス
    public var bassPitchClass: Int? {
        bassStep.map { Self.pitchClass($0, bassAlter) }
    }

    /// コードを作る音の音高クラス（C = 0 … B = 11）。ベース音も含む。N.C. なら空
    public var pitchClasses: Set<Int> {
        guard let root = rootPitchClass else { return [] }
        var intervals = Self.intervals(kind)
        for d in degrees {
            let base = Self.degreeSemitones(d.value)
            switch d.kind {
            case .add:
                intervals.insert(base + d.alter)
            case .alter, .subtract:
                // 同じ度数の音（半音上下も含む）を除いてから、変化した音を入れる
                intervals = intervals.filter { ![-1, 0, 1].map { (base + $0) % 12 }.contains($0 % 12) }
                if d.kind == .alter { intervals.insert(base + d.alter) }
            }
        }
        var result = Set(intervals.map { ((root + $0) % 12 + 12) % 12 })
        if let bass = bassPitchClass { result.insert(bass) }
        return result
    }

    static func pitchClass(_ step: Step, _ alter: Int) -> Int {
        let natural = [0, 2, 4, 5, 7, 9, 11][step.rawValue]
        return ((natural + alter) % 12 + 12) % 12
    }

    /// 度数（1〜13）の半音数。7 は短7度（コードの「7」）
    static func degreeSemitones(_ value: Int) -> Int {
        let table = [1: 0, 2: 2, 3: 4, 4: 5, 5: 7, 6: 9, 7: 10, 9: 14, 11: 17, 13: 21]
        return table[value] ?? 0
    }

    /// MusicXML の kind ごとの、根音からの半音数
    static func intervals(_ kind: String) -> Set<Int> {
        switch kind {
        case "minor": [0, 3, 7]
        case "augmented": [0, 4, 8]
        case "diminished": [0, 3, 6]
        case "dominant": [0, 4, 7, 10]
        case "major-seventh": [0, 4, 7, 11]
        case "minor-seventh": [0, 3, 7, 10]
        case "diminished-seventh": [0, 3, 6, 9]
        case "augmented-seventh": [0, 4, 8, 10]
        case "half-diminished": [0, 3, 6, 10]
        case "major-minor": [0, 3, 7, 11]
        case "major-sixth": [0, 4, 7, 9]
        case "minor-sixth": [0, 3, 7, 9]
        case "dominant-ninth": [0, 4, 7, 10, 14]
        case "major-ninth": [0, 4, 7, 11, 14]
        case "minor-ninth": [0, 3, 7, 10, 14]
        case "dominant-11th": [0, 4, 7, 10, 14, 17]
        case "major-11th": [0, 4, 7, 11, 14, 17]
        case "minor-11th": [0, 3, 7, 10, 14, 17]
        case "dominant-13th": [0, 4, 7, 10, 14, 21]
        case "major-13th": [0, 4, 7, 11, 14, 21]
        case "minor-13th": [0, 3, 7, 10, 14, 21]
        case "suspended-second": [0, 2, 7]
        case "suspended-fourth": [0, 5, 7]
        case "power": [0, 7]
        case "none": []
        default: [0, 4, 7]
        }
    }
}

extension Score {
    /// 拍位置で効いているコードネーム（直前に書かれたもの）。曲の前後や N.C. の扱いは呼ぶ側で
    public func chordSymbol(atBeat beat: Double) -> ChordSymbol? {
        guard beat >= 0, beat < lengthBeats else { return nil }
        let tick = beat * Double(ticksPerQuarter)
        var lo = 0, hi = chordSymbols.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if Double(chordSymbols[mid].tick) <= tick + 1e-6 { lo = mid + 1 } else { hi = mid }
        }
        return lo > 0 ? chordSymbols[lo - 1] : nil
    }
}
