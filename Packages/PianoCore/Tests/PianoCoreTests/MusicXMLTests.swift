import Foundation
import Testing
@testable import PianoCore

@Suite struct MusicXMLTests {
    private func fixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    private func check(_ result: ImportResult) {
        let score = result.score
        #expect(score.title == "Test Piece")
        #expect(score.composer == "PianoPractice")
        #expect(score.tempoMap.initialBPM == 90)
        // 弱起（1拍）＋ 3/4 が2小節
        #expect(score.measures.map(\.lengthTicks) == [480, 1440, 1440])
        #expect(score.measures[0].key.fifths == 1)
        #expect(score.measures[1].time == TimeSignature(beats: 3, beatType: 4))
        // 2つ目のパート（Piano, staves=2）を使う
        #expect(score.notes.contains { $0.hand == .left })
        // タイは1本: G3 が 6 拍
        let g3 = score.playNotes.filter { $0.midi == 55 }
        #expect(g3.count == 1)
        #expect(g3.first?.lengthBeats == 6)
        #expect(g3.first?.hand == .left)
        // 和音 C5+E5 は同時
        let chord = score.playNotes.filter { $0.startBeat == 3 }
        #expect(chord.map(\.midi) == [72, 76])
        // 明記された臨時記号・連桁・符幹・指番号
        let f = score.notes.first { $0.spelling?.step == .f }
        #expect(f?.accidental == .natural)
        #expect(f?.fingering == 2)
        #expect(score.notes.first { $0.spelling?.step == .g && $0.staff == 1 }?.beams[1] == .begin)
        // 休符の表示位置 D3
        #expect(score.notes.first { $0.isRest }?.restDiatonic == 22)
        // 装飾音は読み飛ばし、警告を出す
        #expect(!score.notes.contains { $0.spelling?.step == .a && $0.durationTicks == 0 })
        #expect(result.warnings.contains { $0.contains("装飾音") })
        #expect(result.warnings.contains { $0.contains("繰り返し") })
        #expect(result.warnings.contains { $0.contains("Piano") })
    }

    @Test func plainXML() throws {
        check(try MusicXMLImporter.load(data: fixture("test-piece.musicxml"), fallbackTitle: "x"))
    }

    @Test func compressedMXL() throws {
        check(try MusicXMLImporter.load(data: fixture("test-piece.mxl"), fallbackTitle: "x"))
    }

    @Test func engravesImportedScore() throws {
        let score = try MusicXMLImporter.load(data: fixture("test-piece.musicxml"), fallbackTitle: "x").score
        let e = EngravedScore(score: score)
        #expect(e.measures[1].beams.count == 1)
        #expect(e.measures[1].ties.first?.toChord != nil)
        // ト長調で F♮ に明記のナチュラル
        #expect(e.measures[2].chords.first { $0.staff == 1 }?.heads.first?.accidental == .natural)
    }

    @Test func readsChordSymbols() throws {
        func harmony(_ inner: String, offset: Int? = nil) -> String {
            "<harmony>\(inner)\(offset.map { "<offset>\($0)</offset>" } ?? "")</harmony>"
        }
        let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>whole</type></note>"
        let m1 = harmony("<root><root-step>F</root-step><root-alter>1</root-alter></root><kind text=\"m7\">minor-seventh</kind>"
                         + "<degree><degree-value>11</degree-value><degree-alter>0</degree-alter><degree-type>add</degree-type></degree>")
            + harmony("<root><root-step>C</root-step></root><kind>major</kind><bass><bass-step>E</bass-step></bass>", offset: 2)
            + note
        let m2 = harmony("<root><root-step>B</root-step><root-alter>-1</root-alter></root><kind>dominant</kind>")
            + harmony("<kind>none</kind>", offset: 3)
            + harmony("<root><root-step>D</root-step></root><kind>major</kind>").replacingOccurrences(of: "<harmony>", with: "<harmony print-object=\"no\">")
            + note
        let xml = """
        <score-partwise><part-list><score-part id="P1"><part-name>P</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>\(m1)</measure>
        <measure number="2">\(m2)</measure></part></score-partwise>
        """
        let score = try MusicXMLImporter.load(data: Data(xml.utf8), fallbackTitle: "x").score
        #expect(score.chordSymbols.map(\.displayName) == ["F♯m7(11)", "C/E", "B♭7", "N.C."])
        #expect(score.chordSymbols.map(\.tick) == [0, 960, 1920, 1920 + 1440])
        #expect(score.chordSymbols.map(\.measureIndex) == [0, 0, 1, 1])

        // 構成音（C = 0）: F♯m7(11) = F♯ A C♯ E + B、C/E = C E G、B♭7 = B♭ D F A♭、N.C. = なし
        #expect(score.chordSymbols.map(\.pitchClasses) == [[6, 9, 1, 4, 11], [0, 4, 7], [10, 2, 5, 8], []])
        #expect(score.chordSymbols[0].rootPitchClass == 6)
        #expect(score.chordSymbols[1].bassPitchClass == 4)
        // 拍位置で効いているコード
        #expect(score.chordSymbol(atBeat: 0)?.displayName == "F♯m7(11)")
        #expect(score.chordSymbol(atBeat: 1.9)?.displayName == "F♯m7(11)")
        #expect(score.chordSymbol(atBeat: 2)?.displayName == "C/E")
        #expect(score.chordSymbol(atBeat: 5)?.displayName == "B♭7")
        #expect(score.chordSymbol(atBeat: 7.5)?.displayName == "N.C.")
        #expect(score.chordSymbol(atBeat: 8) == nil)
    }

    @Test func chordAlterations() {
        // C7(♭9)、C7(♭5)（5度を置き換え）、Cmaj7(omit3)
        let flat9 = ChordSymbol(tick: 0, measureIndex: 0, rootStep: .c, kind: "dominant",
                                degrees: [.init(value: 9, alter: -1, kind: .add)])
        #expect(flat9.pitchClasses == [0, 4, 7, 10, 1])
        let flat5 = ChordSymbol(tick: 0, measureIndex: 0, rootStep: .c, kind: "dominant",
                                degrees: [.init(value: 5, alter: -1, kind: .alter)])
        #expect(flat5.pitchClasses == [0, 4, 6, 10])
        let omit3 = ChordSymbol(tick: 0, measureIndex: 0, rootStep: .c, kind: "major-seventh",
                                degrees: [.init(value: 3, kind: .subtract)])
        #expect(omit3.pitchClasses == [0, 7, 11])
    }

    @Test func rejectsTimewise() {
        let xml = Data("<score-timewise><part-list/></score-timewise>".utf8)
        #expect(throws: MusicXMLError.self) { try MusicXMLImporter.load(data: xml, fallbackTitle: "x") }
    }

    /// 手元にある実際の楽譜（git 管理外）を、止まらずに読めるか確認する
    @Test func localSampleIfPresent() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().appendingPathComponent("../../../../private/sample.mxl").standardized
        guard let data = try? Data(contentsOf: url) else { return }
        let result = try MusicXMLImporter.load(data: data, fallbackTitle: "sample")
        #expect(result.score.measures.count == 16)
        #expect(result.score.notes.contains { $0.hand == .left })
        _ = EngravedScore(score: result.score)
        print("sample warnings:", result.warnings)
    }
}
