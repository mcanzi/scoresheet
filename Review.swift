import SwiftUI
import AVKit

@MainActor
final class Playback: ObservableObject {
  @Published var player: AVPlayer?
  @Published var turns = [Turn]()
  @Published var selected: Int?
  @Published var problem: String?
  @Published var moveProblem: String?
  @Published var timingProblem: String?
  private var positions = [Position]()
  private var observer: Any?
  private var seeking = 0
  private var parked: Double? = 0

  var position: [UInt8]? {
    guard let selected else { return Board.initial }
    return positions.indices.contains(selected) ? positions[selected].cells : nil
  }
  var current: Turn? { selected.map { turns[$0] } }
  var analysed: Bool { turns.contains { $0.evaluation != nil } }

  func label(_ index: Int) -> String { turns[index].label(at: index) }

  func load(_ game: RecordedGame) async {
    if game.hasMoves {
      do {
        turns = try Turn.read(in: game.folder)
        positions = try Game().replay(turns)
        moveProblem = Turn.fault(in: turns, after: positions.count)
        if game.unresolved { selected = turns.indices.last }
      } catch {
        moveProblem = error.localizedDescription
      }
    } else {
      moveProblem = game.issue
    }
    guard game.hasVideo else { return }
    let source = AVURLAsset(url: game.folder.appendingPathComponent(Video.movie))
    do {
      let duration = try await source.load(.duration).seconds
      guard duration.isFinite, duration > 0, try await !source.loadTracks(withMediaType: .video).isEmpty else {
        throw BoardError(message: "This file has no playable video.")
      }
      guard !Task.isCancelled else { return }
      let player = AVPlayer(playerItem: AVPlayerItem(asset: source))
      player.isMuted = true
      self.player = player
      do {
        try Video.link(&turns, in: game.folder, duration: duration)
        let interval = CMTime(value: 1, timescale: 10)
        observer = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
          MainActor.assumeIsolated {
            guard let self else { return }
            self.timeChanged(to: time.seconds, playing: self.player?.timeControlStatus == .playing)
          }
        }
        if let selected { seek(selected) }
      } catch {
        timingProblem = "Move links unavailable. " + error.localizedDescription
      }
    } catch {
      if !Task.isCancelled { problem = "Could not load the video. " + error.localizedDescription }
    }
  }

  func readEvaluations(of game: RecordedGame) {
    do {
      let saved = try Turn.read(in: game.folder)
      guard saved.map(\.uci) == turns.map(\.uci) else { throw BoardError(message: "\(Recording.moves) changed. Open the game again.") }
      for index in turns.indices { turns[index].evaluation = saved[index].evaluation }
    } catch {
      moveProblem = error.localizedDescription
    }
  }

  private func timeChanged(to seconds: Double, playing: Bool) {
    guard seeking == 0 else { return }
    if !playing, let parked, abs(seconds - parked) < 0.05 { return }
    parked = nil
    follow(seconds)
  }

  func follow(_ seconds: Double) {
    let index = turns.lastIndex { turn in
      guard let offset = turn.offset else { return turn.beforeVideo }
      return Double(offset) / 1e9 <= seconds
    }
    if selected != index { selected = index }
  }

  func step(_ change: Int) {
    let index = (selected ?? -1) + change
    guard index < turns.count else { return }
    seek(index < 0 ? nil : index)
  }

  func seek(_ index: Int?) {
    selected = index
    guard let player, observer != nil else { return }
    player.pause()
    let offset = index == nil ? 0 : current?.offset
    let time = offset.map { CMTime(value: $0, timescale: 1_000_000_000) } ?? player.currentTime()
    parked = time.seconds
    seeking += 1
    player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
      Task { @MainActor in self.seeking -= 1 }
    }
  }

  func stop() {
    player?.pause()
    if let observer {
      player?.removeTimeObserver(observer)
      self.observer = nil
    }
  }
}

struct Review: View {
  let game: RecordedGame
  let analysis: Analysis
  @StateObject var playback = Playback()
  @AppStorage("showEvaluations") private var showEvaluations = true
  private var evaluated: Bool { showEvaluations && playback.analysed }

  var movie: some View {
    Group {
      if let problem = playback.problem {
        Text(problem).foregroundStyle(Palette.hornbill)
      } else if let player = playback.player, let item = player.currentItem {
        VideoPlayer(player: player)
          .onReceive(item.publisher(for: \.status).receive(on: DispatchQueue.main)) { status in
            if status == .failed {
              playback.problem = item.error?.localizedDescription ?? "Cannot play the saved video."
            }
          }
      } else {
        ProgressView("Opening video…")
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  func steps(_ width: CGFloat) -> some View {
    let ply = (playback.selected ?? -1) + 1
    let last = playback.turns.indices.last
    return HStack(spacing: 16) {
      Button("Starting position", systemImage: "backward.end.fill") { playback.seek(nil) }
        .disabled(ply == 0)
      Button("Previous move", systemImage: "chevron.left") { playback.step(-1) }
        .disabled(ply == 0)
        .hotkey(.previous)
      HStack(spacing: 10) {
        Text(playback.selected.map(playback.label) ?? "Start").font(.nextBold(16))
        if evaluated, let evaluation = playback.current?.evaluation {
          Text(evaluation.label).font(.digits(15)).foregroundStyle(Palette.mist)
            .help(evaluation.spoken).accessibilityLabel(evaluation.spoken)
        }
      }
      .lineLimit(1)
      .minimumScaleFactor(0.7)
      .frame(width: width)
      Button("Next move", systemImage: "chevron.right") { playback.step(1) }
        .disabled(ply == playback.turns.count)
        .hotkey(.next)
      Button("Last move", systemImage: "forward.end.fill") { playback.seek(last) }
        .disabled(playback.selected == last)
    }
  }

  var toggle: some View {
    Button(showEvaluations ? "Hide evaluations" : "Show evaluations", systemImage: "chart.xyaxis.line") { showEvaluations.toggle() }
      .hotkey(.evaluations)
      .help(showEvaluations ? "Hide the evaluations" : "Show the evaluations")
      .foregroundStyle(showEvaluations ? Palette.pandan : Palette.muted)
      .frame(width: 20)
  }

  var controls: some View {
    Group {
      if playback.analysed {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 12) {
            Color.clear.frame(width: 20, height: 1)
            steps(176).frame(maxWidth: .infinity)
            toggle
          }
          HStack(spacing: 12) {
            steps(120).frame(maxWidth: .infinity)
            toggle
          }
        }
      } else {
        steps(96)
      }
    }
    .buttonStyle(.plain)
    .labelStyle(.iconOnly)
    .frame(minHeight: 28)
  }

  var notation: some View {
    VStack(spacing: 0) {
      if let problem = playback.moveProblem {
        Text(problem).foregroundStyle(Palette.hornbill).padding(12)
      }
      if playback.moveProblem == nil || !playback.turns.isEmpty {
        if let problem = playback.timingProblem {
          Text(problem).foregroundStyle(Palette.hornbill).padding(12)
        } else if playback.player != nil && playback.selected != nil && playback.current?.offset == nil {
          Text("This move is outside the video.").foregroundStyle(Palette.muted).padding(.top, 12)
        }
        Scoresheet(moves: playback.turns, pairing: game.pairing, untitled: game.untitled,
                   selected: playback.selected, seek: playback.seek)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Palette.raised, in: RoundedRectangle(cornerRadius: 9))
  }

  func media(stacked: Bool, graph: Bool) -> some View {
    let compact = game.hasVideo || stacked
    let layout = stacked ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 12))
    return VStack(spacing: 6) {
      if game.unresolved && game.hasMoves { Text(RecordedGame.pending).foregroundStyle(Palette.hornbill) }
      layout {
        if !playback.turns.isEmpty {
          if let position = playback.position {
            Diagram(position: position, latest: playback.current?.uci ?? "", rotated: false, compact: compact)
              .evaluationBar(playback.selected.flatMap { playback.turns[$0].evaluation?.share(after: $0) },
                             visible: evaluated, compact: compact)
          } else {
            Text("The board stops at the faulty move.").foregroundStyle(Palette.muted)
              .frame(maxWidth: .infinity, maxHeight: .infinity)
          }
        }
        if game.hasVideo { movie }
      }
      if evaluated && graph {
        EvaluationGraph(turns: playback.turns, selected: playback.selected, label: playback.label, seek: playback.seek)
          .frame(height: 52)
          .padding(.top, 6)
      }
      if !playback.turns.isEmpty { controls }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  var body: some View {
    GeometryReader { area in
      if GameLayout(size: area.size).stacked {
        VStack(spacing: 10) {
          media(stacked: true, graph: area.size.height > 540).frame(height: area.size.height * 0.48)
          notation
        }
      } else {
        HStack(spacing: 18) {
          media(stacked: false, graph: true)
          notation.frame(width: min(440, max(340, area.size.width * 0.35)))
        }
      }
    }
    .padding(18)
    .task { await playback.load(game) }
    .onReceive(analysis.$completed.dropFirst()) { folder in
      if folder == game.folder { playback.readEvaluations(of: game) }
    }
    .onDisappear { playback.stop() }
  }
}
