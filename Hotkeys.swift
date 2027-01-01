import SwiftUI

enum Hotkey: CaseIterable {
  case connect, video, newGame
  case whiteWon, blackWon, draw
  case board, clock, games, back, rotate, theme, help
  case correct, analyse, export, table
  case previous, next, evaluations, closeReview

  enum Section: String, CaseIterable {
    case newGame = "New game", recording = "Recording", views = "Views", games = "Games", review = "Review"
  }

  private var entry: (section: Section, key: KeyEquivalent, modifiers: EventModifiers, action: String) {
    switch self {
    case .connect: (.newGame, .return, .command, "Connect the board and start recording.")
    case .video: (.newGame, "v", [.shift, .command], "Switch video off or return to the selected camera.")
    case .newGame: (.newGame, "n", [.shift, .command], "Set up the next game after stopping.")
    case .whiteWon: (.recording, "w", [.shift, .command], "Stop recording and save a White win.")
    case .blackWon: (.recording, "b", [.shift, .command], "Stop recording and save a Black win.")
    case .draw: (.recording, "d", [.shift, .command], "Stop recording and save a draw.")
    case .board: (.views, "1", .command, "Return to the board from Games or Clock view.")
    case .clock: (.views, "2", .command, "Enlarge the Mac clock.")
    case .games: (.views, "3", .command, "Open Games when idle.")
    case .back: (.views, .escape, [], "Go back one view. Recording continues.")
    case .rotate: (.views, "r", [.shift, .command], "Rotate the board.")
    case .theme: (.views, "t", [.shift, .command], "Switch between dark and light mode.")
    case .help: (.views, "?", [], "Show the keyboard shortcuts.")
    case .correct: (.games, "i", [.shift, .command], "Correct the players, result or details of the selected game.")
    case .analyse: (.games, "a", [.shift, .command], "Analyse the selected games with Stockfish, or stop the analysis.")
    case .export: (.games, "e", [.shift, .command], "Export the selected games as PGN.")
    case .table: (.games, "c", [.shift, .command], "Export the selected games as a table for R or Excel.")
    case .previous: (.review, .leftArrow, [], "Step back one move.")
    case .next: (.review, .rightArrow, [], "Step forward one move.")
    case .evaluations: (.review, "g", [.shift, .command], "Show or hide the evaluations.")
    case .closeReview: (.review, "[", .command, "Return to Games.")
    }
  }

  var section: Section { entry.section }
  var action: String { entry.action }
  var shortcut: KeyboardShortcut { KeyboardShortcut(entry.key, modifiers: entry.modifiers) }

  var label: String {
    let key = switch entry.key {
    case .return: "Return"
    case .escape: "Esc"
    case .leftArrow: "Left arrow"
    case .rightArrow: "Right arrow"
    default: String(entry.key.character).uppercased()
    }
    let modifiers = [(EventModifiers.shift, "Shift"), (.command, "Command")].filter { entry.modifiers.contains($0.0) }
    return (modifiers.map(\.1) + [key]).joined(separator: " + ")
  }
}

extension Outcome {
  var hotkey: Hotkey {
    switch self {
    case .white: .whiteWon
    case .black: .blackWon
    case .draw: .draw
    }
  }
}

extension View {
  func hotkey(_ hotkey: Hotkey) -> some View { keyboardShortcut(hotkey.shortcut) }
  func confirms() -> some View { keyboardShortcut(.defaultAction) }
}

struct HotkeysButton: View {
  static let window = "hotkeys"
  var hint = false
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    Button { openWindow(id: Self.window) } label: {
      HStack(spacing: 8) {
        if hint { Text(Hotkey.help.label).accessibilityHidden(true) }
        Text("Keyboard shortcuts")
      }
    }
  }
}

struct Hotkeys: View {
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let sections = Hotkey.Section.allCases
    HStack(alignment: .top, spacing: 44) {
      ForEach([sections.prefix(3), sections.dropFirst(3)], id: \.self) { column in
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 22, verticalSpacing: 9) {
          ForEach(column, id: \.self) { section in
            Text(section.rawValue).sectionHeading(20)
              .padding(.top, section == column.first ? 0 : 12)
            ForEach(Hotkey.allCases.filter { $0.section == section }, id: \.self) { hotkey in
              GridRow {
                Text(hotkey.label).font(.nextBold(15))
                  .accessibilityLabel("\(hotkey.label), \(hotkey.action)")
                  .accessibilityElement(children: .contain)
                Text(hotkey.action).foregroundStyle(Palette.mist)
                  .frame(width: 280, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                  .accessibilityHidden(true)
              }
            }
          }
        }
        .accessibilityElement(children: .contain)
      }
    }
    .fixedSize()
    .padding(.horizontal, 28)
    .padding(.vertical, 24)
    .background {
      Button("Close") { dismiss() }.hotkey(.back).opacity(0).accessibilityHidden(true)
    }
  }
}
