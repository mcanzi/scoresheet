import SwiftUI
import AVKit

@MainActor
final class Playback: ObservableObject {
  @Published var player: AVPlayer?
  @Published var turns = [Turn]()
  @Published var selected: Int?
  @Published var problem: String?
  @Published var timingProblem: String?

  func load(_ folder: URL) async {
    let source = AVURLAsset(url: folder.appendingPathComponent(Video.movie))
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
        turns = try Video.moves(in: folder, duration: duration)
      } catch {
        timingProblem = "Move links unavailable. " + error.localizedDescription
      }
    } catch {
      if !Task.isCancelled { problem = "Could not load the video. " + error.localizedDescription }
    }
  }

  func seek(_ index: Int) {
    guard let player, let offset = turns[index].offset else { return }
    selected = index
    player.pause()
    let time = CMTime(value: offset, timescale: 1_000_000_000)
    player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
  }
}

struct Review: View {
  let game: RecordedGame
  @StateObject private var playback = Playback()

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

  var notation: some View {
    VStack(spacing: 0) {
      if let problem = playback.timingProblem {
        Text(problem).foregroundStyle(Palette.hornbill).padding(18)
        Spacer()
      } else if playback.player != nil && playback.problem == nil {
        if playback.turns.contains(where: { $0.offset == nil }) {
          Text("Dimmed moves fall outside the video.").foregroundStyle(Palette.muted).padding(.top, 12)
        }
        Scoresheet(moves: playback.turns, pairing: game.pairing,
                   selected: playback.selected, seek: playback.seek)
      }
    }
    .background(Palette.raised)
  }

  var body: some View {
    GeometryReader { area in
      if area.size.width < 740 {
        VStack(spacing: 10) {
          movie.frame(height: area.size.height * 0.48)
          notation
        }
      } else {
        HStack(spacing: 18) {
          movie
          notation.frame(width: min(440, max(340, area.size.width * 0.35)))
        }
      }
    }
    .padding(18)
    .task { await playback.load(game.folder) }
    .onDisappear { playback.player?.pause() }
  }
}
