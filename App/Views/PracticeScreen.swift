import PianoCore
import QuartzCore
import SwiftUI

/// 練習画面（上から トップバー／譜面／落下レーン／鍵盤）
struct PracticeScreen: View {
    @Bindable var model: PracticeModel
    let onBack: () -> Void

    static let topBarHeight: CGFloat = 56
    static let keyboardHeight: CGFloat = 150
    /// 譜面：レーン = 248：380（基準 1194×834）
    static let scoreShare: CGFloat = 248.0 / (248 + 380)

    var body: some View {
        GeometryReader { geo in
            let rest = geo.size.height - Self.topBarHeight - Self.keyboardHeight
            let scoreHeight = (rest * Self.scoreShare).rounded()
            let laneHeight = rest - scoreHeight
            let layout = KeyboardLayout(range: KeyboardLayout.autoRange(for: model.score.midiRange),
                                        width: geo.size.width)

            VStack(spacing: 0) {
                TopBar(model: model, onBack: onBack)
                    .frame(height: Self.topBarHeight)
                TimelineView(.animation(paused: !model.isPlaying)) { context in
                    let _ = (model.seekRevision, model.inputRevision)
                    let host = Self.hostTime(for: context.date)
                    let beat = model.clock.beat(atHost: host)
                    PlayField(model: model, layout: layout, beat: beat, host: host,
                              judge: model.judge.snapshot(),
                              scoreHeight: scoreHeight, laneHeight: laneHeight)
                }
            }
        }
        .background(Theme.bg)
        .ignoresSafeArea()
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onChange(of: model.isPlaying) { _, playing in
            UIApplication.shared.isIdleTimerDisabled = playing
        }
    }

    /// TimelineView の表示予定時刻をホスト時刻（CACurrentMediaTime）に直す
    static func hostTime(for date: Date) -> Double {
        CACurrentMediaTime() + date.timeIntervalSinceNow
    }
}

/// 1フレームぶんの譜面・レーン・鍵盤。現在の拍は1回だけ求めて全部に渡す。
private struct PlayField: View {
    let model: PracticeModel
    let layout: KeyboardLayout
    let beat: Double
    let host: Double
    let judge: JudgeSnapshot
    let scoreHeight: CGFloat
    let laneHeight: CGFloat

    var body: some View {
        let settings = model.settings
        let highlights = KeyStates.compute(score: model.score, beat: beat, hands: settings.hands)
        VStack(spacing: 0) {
            ScoreCanvas(score: model.score, engraving: model.engraving, beat: beat, settings: settings,
                        scroll: model.scroll, fixedPage: model.scrubPage)
                .frame(height: scoreHeight)
                .contentShape(Rectangle())
                .gesture(
                    // 流す表示: 左右のドラッグで譜面を動かす（左へ引くと先へ）、タップでその位置を中央へ。
                    // ページ送り: タップでその位置へ、ドラッグで再生位置を動かす。どちらもレーンと鍵盤が追従する
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let geometry = ScoreGeometry(size: CGSize(width: layout.width, height: scoreHeight))
                            if !settings.scrollScore {
                                model.scrub(toX: value.location.x, geometry: geometry)
                            } else if model.isDraggingScore || abs(value.translation.width) > 6 {
                                model.scrubScore(translation: value.translation.width, geometry: geometry)
                            }
                        }
                        .onEnded { value in
                            if settings.scrollScore, !model.isDraggingScore {
                                let geometry = ScoreGeometry(size: CGSize(width: layout.width, height: scoreHeight))
                                model.tapScore(atX: value.location.x, geometry: geometry)
                            }
                            model.endScrub()
                        }
                )
            LaneCanvas(score: model.score, layout: layout, beat: beat, settings: settings, judge: judge)
                .frame(height: laneHeight)
                .overlay(alignment: .topTrailing) {
                    VStack(alignment: .trailing, spacing: 8) {
                        NextChip(notes: KeyStates.nextNotes(score: model.score, beat: beat, hands: settings.hands),
                                 naming: settings.naming)
                        if judge.judged > 0 {
                            AccuracyChip(hits: judge.hits, judged: judge.judged)
                        }
                    }
                    .padding(.top, 28)
                    .padding(.trailing, 16)
                }
                .overlay(alignment: .top) {
                    if judge.isWaiting {
                        Text("正しい鍵を押すと進みます")
                            .font(.ui(14, .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 32)
                            .background(Theme.ink.opacity(0.85), in: Capsule())
                            .padding(.top, 28)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    // 上下にドラッグして再生位置を動かす（下へ引くと先へ進む）
                    DragGesture(minimumDistance: 6)
                        .onChanged { value in
                            model.scrubLane(translation: value.translation.height,
                                            pointsPerBeat: laneHeight / CGFloat(settings.lookaheadBeats))
                        }
                        .onEnded { _ in model.endScrub() }
                )
            KeyboardCanvas(layout: layout, highlights: highlights,
                           showGuides: settings.showStaffGuides, naming: settings.naming,
                           pressed: judge.pressed, recentWrong: judge.recentWrong, host: host,
                           chord: settings.showChords ? model.score.chordSymbol(atBeat: beat) : nil)
                .frame(height: PracticeScreen.keyboardHeight)
                .overlay {
                    KeyboardTouchView(layout: layout, blackLength: KeyboardCanvas.blackKeyLength) { event in
                        model.handleTouch(event)
                    }
                }
        }
    }
}
