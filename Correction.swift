import SwiftUI

struct PlayerFields: View {
  @Binding var players: Players

  func field(_ label: String, _ text: Binding<String>, player: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(label).foregroundStyle(Palette.mist)
      HStack(spacing: 4) {
        if player { Text("P").foregroundStyle(Palette.muted) }
        Field(label: player ? label + " participant" : label, text: text, prompt: player ? "No." : "Game")
      }
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .bottom, spacing: 10) {
        field("White", $players.white, player: true)
        Button {
          (players.white, players.black) = (players.black, players.white)
        } label: { Label("Swap colours", systemImage: "arrow.left.arrow.right") }
          .labelStyle(.iconOnly)
          .buttonStyle(.borderless)
          .frame(width: 26, height: 28)
          .help("Swap colours")
        field("Black", $players.black, player: true)
        field("Game", $players.number).disabled(players.test).frame(width: 58)
      }
      if players.test {
        Text("Both players are blank, so this is a test game.").font(.callout).foregroundStyle(Palette.muted)
      } else if !players.valid {
        Text("Use two different player numbers and a game number above zero.")
          .font(.callout).foregroundStyle(Palette.hornbill)
      }
    }
  }
}

struct TagFields: View {
  let text: (GameTag) -> Binding<String>

  var body: some View {
    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
      ForEach(GameTag.allCases, id: \.self) { tag in
        GridRow {
          Text(tag.label).foregroundStyle(Palette.mist)
          Field(label: tag.label, text: text(tag))
        }
      }
    }
  }
}

final class Correction: ObservableObject {
  @Published var players = Players()
  @Published var outcome: Outcome?
  @Published var tags: [GameTag: String]
  @Published var problem: String?
  let damaged: String?

  init(_ game: RecordedGame) {
    damaged = game.readable ? nil : game.information ?? "The file cannot be read."
    outcome = game.outcome
    tags = game.tags
    players.pairing = game.pairing
  }

  func repeats(_ game: RecordedGame, in games: [RecordedGame]) -> Bool {
    guard let pair = players.pairing else { return false }
    return games.contains { other in
      other.folder != game.folder && other.played?.game == pair.game && other.played?.between(pair.white, pair.black) == true
    }
  }

  @MainActor func save(_ game: RecordedGame, in monitor: Monitor) {
    do {
      try monitor.correct(game, with: self)
      monitor.correcting = nil
    } catch {
      problem = "Could not save the correction. " + error.localizedDescription
    }
  }
}

struct CorrectionForm: View {
  @ObservedObject var monitor: Monitor
  let game: RecordedGame
  @StateObject private var correction: Correction

  init(monitor: Monitor, game: RecordedGame) {
    self.monitor = monitor
    self.game = game
    _correction = StateObject(wrappedValue: Correction(game))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(alignment: .firstTextBaseline, spacing: 14) {
        Text("Correct game").font(.heading(22)).foregroundStyle(Palette.pandan)
        Text(game.start.isEmpty ? game.folder.lastPathComponent : "\(game.day)  \(game.time)")
          .font(.digits(14)).foregroundStyle(Palette.muted)
      }
      if let damaged = correction.damaged {
        Text("The game.csv of this game is damaged. Enter the values again. Scoresheet keeps a copy of the damaged file.")
          .foregroundStyle(Palette.hornbill).fixedSize(horizontal: false, vertical: true)
        Text(damaged).font(.digits(13)).textSelection(.enabled).lineLimit(4).foregroundStyle(Palette.mist)
      }
      PlayerFields(players: $correction.players)
      if correction.repeats(game, in: monitor.games) {
        Text("These players already have a game \(correction.players.number).").font(.callout).foregroundStyle(Palette.hornbill)
      }
      Picker("Result", selection: $correction.outcome) {
        Text("No result").tag(Outcome?.none)
        ForEach(Outcome.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
      }
      .foregroundStyle(Palette.mist)
      .tint(Palette.mist)
      .fixedSize()
      Divider().overlay(Palette.vine)
      TagFields { tag in $correction.tags[text: tag] }
      if let problem = correction.problem {
        Text(problem).foregroundStyle(Palette.hornbill).fixedSize(horizontal: false, vertical: true)
      }
      HStack {
        Text("Moves and times stay as recorded.").font(.callout).foregroundStyle(Palette.muted)
        Spacer()
        Button("Cancel") { monitor.correcting = nil }.hotkey(.back)
        Button("Save") { correction.save(game, in: monitor) }.confirms().disabled(!correction.players.valid)
      }
    }
    .padding(22)
    .frame(width: 440)
    .presentationBackground(Palette.raised)
  }
}
