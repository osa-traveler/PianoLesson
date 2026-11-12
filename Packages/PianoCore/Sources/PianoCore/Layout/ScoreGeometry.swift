import CoreGraphics

/// 譜面パネルの座標（仕様 5.1）。基準 1194×248pt の値を、パネルの大きさに合わせて伸縮する。
public struct ScoreGeometry: Sendable {
    public static let baseSize = CGSize(width: 1194, height: 248)
    public static let measuresPerPage = 4

    public let size: CGSize
    /// 横方向の倍率
    public let sx: CGFloat
    /// 記号の大きさの倍率（縦横で小さい方）
    public let scale: CGFloat
    private let yOffset: CGFloat

    public init(size: CGSize) {
        self.size = size
        sx = size.width / Self.baseSize.width
        scale = min(sx, size.height / Self.baseSize.height)
        yOffset = (size.height - Self.baseSize.height * scale) / 2
    }

    /// 五線の間隔 G
    public var space: CGFloat { 11 * scale }
    /// 半間隔 S
    public var halfSpace: CGFloat { space / 2 }

    public var staffLeft: CGFloat { 36 * sx }
    public var staffRight: CGFloat { 1176 * sx }
    /// 1小節目の開始 X0
    public var firstMeasureX: CGFloat { 146 * sx }
    public var measureWidth: CGFloat { (staffRight - firstMeasureX) / CGFloat(Self.measuresPerPage) }

    /// staff 1（ト音）・2（ヘ音）の第1線の y
    public func bottomLineY(staff: Int) -> CGFloat {
        yOffset + (staff == 1 ? 98 : 210) * scale
    }

    public func topLineY(staff: Int) -> CGFloat { bottomLineY(staff: staff) - 4 * space }

    public func y(diatonic: Int, staff: Int, bottomDiatonic: Int) -> CGFloat {
        bottomLineY(staff: staff) - CGFloat(diatonic - bottomDiatonic) * halfSpace
    }

    public func measureX(slot: Int) -> CGFloat { firstMeasureX + CGFloat(slot) * measureWidth }

    /// 小節内の位置（0…1）の x
    public func x(slot: Int, fraction: Double) -> CGFloat {
        measureX(slot: slot) + 18 * sx + CGFloat(fraction) * (measureWidth - 26 * sx)
    }

    /// 現在小節ハイライトと再生位置線の縦の範囲（五線の上下に 1.6G はみ出す）
    public var systemTop: CGFloat { topLineY(staff: 1) - 1.6 * space }
    public var systemBottom: CGFloat { bottomLineY(staff: 2) + 1.6 * space }
}

/// 譜めくり（4小節ごとのページ。切り替え時は 0.25 秒で横にスライド）
public enum ScorePaging {
    public static let slideSeconds = 0.25

    public static func page(ofMeasure index: Int) -> Int { index / ScoreGeometry.measuresPerPage }

    /// 表示するページと、前のページからのスライドの進み具合（0…1、スライド中でなければ nil）
    public static func state(score: Score, beat: Double, rate: Double) -> (page: Int, slide: Double?) {
        guard !score.measures.isEmpty else { return (0, nil) }
        let measure = beat < 0 ? 0 : score.measureIndex(atBeat: beat)
        let page = page(ofMeasure: measure)
        guard page > 0, rate > 0 else { return (page, nil) }
        let boundary = score.startBeat(of: score.measures[page * ScoreGeometry.measuresPerPage])
        let elapsed = (score.tempoMap.seconds(atBeat: beat) - score.tempoMap.seconds(atBeat: boundary)) / rate
        guard elapsed >= 0, elapsed < slideSeconds else { return (page, nil) }
        return (page, elapsed / slideSeconds)
    }
}

extension ScorePaging {
    /// 譜面の x 座標（そのページ上）に当たる拍。ページの外は前後の小節へ続ける
    public static func beat(atX x: CGFloat, page: Int, score: Score, geometry g: ScoreGeometry) -> Double {
        guard !score.measures.isEmpty else { return 0 }
        let slot = Int(((x - g.firstMeasureX) / g.measureWidth).rounded(.down))
        let index = page * ScoreGeometry.measuresPerPage + slot
        if index < 0 { return score.startBeat(of: score.measures[0]) }
        if index >= score.measures.count { return score.lengthBeats }
        let m = score.measures[index]
        let inner = g.measureWidth - 26 * g.sx
        let local = x - g.measureX(slot: slot) - 18 * g.sx
        let fraction = min(max(Double(local / inner), 0), 0.999)
        return score.startBeat(of: m) + fraction * score.beat(ofTick: m.lengthTicks)
    }

    /// 一番近い拍（拍子記号の1拍）にそろえる
    public static func snapToBeat(_ beat: Double, score: Score) -> Double {
        guard !score.measures.isEmpty, beat >= 0 else { return beat }
        let m = score.measures[score.measureIndex(atBeat: beat)]
        let start = score.startBeat(of: m)
        let unit = m.time.beatUnit
        let snapped = start + ((beat - start) / unit).rounded() * unit
        return min(snapped, score.endBeat(of: m))
    }
}

/// 譜面を流す表示（再生位置の線を中央に固定し、譜面が右から左へ流れる）の座標。
/// 小節を横一列に並べ、小節 i を「slot = i」の位置に置いた帯の x を使う。
///
/// 音符は小節線の前後に余白を取って置いているため（仕様 5.1）、拍と x を単純に比例させると
/// 小節線のたびに譜面が跳ぶ。そこで、各小節の最後に始まる音までは音符の x と完全に一致させ、
/// 最後の音から次の小節の頭までの間で余白のぶんを吸収する。これで、どの音もちょうど
/// 鳴り始めるときに中央の線に来て、流れも途切れない。
public struct ScoreScroll: Sendable {
    private let starts: [Double]
    private let lengths: [Double]
    /// 各小節で最後に始まる音・休符の位置（小節内 0…1）
    private let lastOnsets: [Double]

    public init(score: Score) {
        starts = score.measures.map { score.startBeat(of: $0) }
        lengths = score.measures.map { score.beat(ofTick: $0.lengthTicks) }
        var last = [Double](repeating: 0, count: score.measures.count)
        for n in score.notes {
            let i = score.measureIndex(atBeat: score.beat(ofTick: n.startTick))
            guard last.indices.contains(i), lengths[i] > 0 else { continue }
            let f = (score.beat(ofTick: n.startTick) - starts[i]) / lengths[i]
            last[i] = max(last[i], min(max(f, 0), 0.999))
        }
        lastOnsets = last
    }

    public var measureCount: Int { starts.count }

    /// 再生位置の線の x（音部記号の右から五線の右端までの中央）
    public static func playheadX(_ g: ScoreGeometry) -> CGFloat { (g.firstMeasureX + g.staffRight) / 2 }

    /// 帯の上での拍の x
    public func x(beat: Double, geometry g: ScoreGeometry) -> CGFloat {
        guard !starts.isEmpty else { return g.firstMeasureX }
        let i = measureIndex(atBeat: beat)
        let f = lengths[i] > 0 ? (beat - starts[i]) / lengths[i] : 0
        let last = lastOnsets[i]
        if i == starts.count - 1 || f <= last { return g.x(slot: i, fraction: f) }
        let a = g.x(slot: i, fraction: last), b = g.x(slot: i + 1, fraction: 0)
        return a + (b - a) * CGFloat(min((f - last) / (1 - last), 1))
    }

    /// 帯の上の x にある拍（x(beat:) の逆）。曲の前後は最初・最後の小節の間隔で延ばす
    public func beat(atX x: CGFloat, geometry g: ScoreGeometry) -> Double {
        guard !starts.isEmpty else { return 0 }
        let n = starts.count
        let i = min(max(Int(((x - g.x(slot: 0, fraction: 0)) / g.measureWidth).rounded(.down)), 0), n - 1)
        let inner = g.measureWidth - 26 * g.sx
        let last = lastOnsets[i]
        let f: Double
        let lastX = g.x(slot: i, fraction: last)
        if i == n - 1 || x <= lastX {
            f = Double((x - g.x(slot: i, fraction: 0)) / inner)
        } else {
            let nextX = g.x(slot: i + 1, fraction: 0)
            f = last + Double((x - lastX) / (nextX - lastX)) * (1 - last)
        }
        return starts[i] + f * lengths[i]
    }

    /// 譜面をどれだけ横にずらして描くか（帯の x + offset = 画面の x）
    public func offset(beat: Double, geometry g: ScoreGeometry) -> CGFloat {
        Self.playheadX(g) - x(beat: beat, geometry: g)
    }

    /// 画面に見える小節（左右に1小節ずつ余分に含める）
    public func visibleMeasures(offset: CGFloat, geometry g: ScoreGeometry) -> Range<Int> {
        guard !starts.isEmpty else { return 0..<0 }
        let lo = Int(((-offset - g.firstMeasureX) / g.measureWidth).rounded(.down)) - 1
        let hi = Int(((g.size.width - offset - g.firstMeasureX) / g.measureWidth).rounded(.down)) + 2
        let a = min(max(lo, 0), starts.count), b = min(max(hi, a), starts.count)
        return a..<b
    }

    /// 帯の上の x を含む小節（曲の前後は最初・最後の小節）
    public func measureIndex(atX x: CGFloat, geometry g: ScoreGeometry) -> Int {
        guard !starts.isEmpty else { return 0 }
        return min(max(Int(((x - g.firstMeasureX) / g.measureWidth).rounded(.down)), 0), starts.count - 1)
    }

    private func measureIndex(atBeat beat: Double) -> Int {
        var lo = 0, hi = starts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if starts[mid] <= beat { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }
}
