import SwiftUI

struct RotateButton: View {
  @ObservedObject var monitor: Monitor
  var body: some View {
    Button("Rotate", systemImage: "arrow.triangle.2.circlepath") { monitor.rotated.toggle() }
      .keyboardShortcut("r")
      .help("Rotate the board")
  }
}

struct BackButton: View {
  @ObservedObject var monitor: Monitor
  var escape = false
  var body: some View {
    if monitor.screen != .board {
      let reviewing = monitor.review != nil
      Button(reviewing ? "Games" : "Board", systemImage: "chevron.left", action: monitor.goBack)
        .keyboardShortcut(escape ? .cancelAction : KeyboardShortcut(reviewing ? "[" : "1"))
        .help(reviewing ? "Return to recorded games (Esc)" : "Return to the board (Esc)")
    }
  }
}

struct GameActions: View {
  @ObservedObject var monitor: Monitor

  @ViewBuilder var stop: some View {
    if monitor.file == nil {
      Button("Cancel", systemImage: "xmark") { monitor.stop(nil) }
        .help("Cancel connection")
    } else {
      Menu {
        ForEach(Outcome.allCases, id: \.self) { result in
          Button(result.label) { monitor.stop(result) }
            .keyboardShortcut(KeyEquivalent(result.shortcut), modifiers: [])
        }
        Divider()
        Button("No result") { monitor.stop(nil) }
      } label: {
        Label("Stop", systemImage: "stop.fill")
      }
      .help("Stop recording and choose a result (W, B or D)")
    }
  }

  var body: some View {
    if let game = monitor.review {
      FinderButton(folder: game.folder, monitor: monitor)
    } else {
      if monitor.screen == .board {
        Button("Clock view", systemImage: "clock") { monitor.screen = .clock }
          .keyboardShortcut("2")
          .help("Enlarge the Mac clock")
        if monitor.task == nil {
          Button("Games", systemImage: "list.bullet") {
            monitor.refresh()
            monitor.screen = .games
          }
          .keyboardShortcut("3")
          .help("Review recorded games")
        }
      }
      if monitor.task != nil {
        stop.disabled(monitor.finishing)
      } else if monitor.screen == .games || (monitor.file != nil && monitor.screen == .board) {
        Button("New game", systemImage: "plus", action: monitor.prepare)
          .keyboardShortcut("n")
          .help("Set up a new game")
      }
    }
  }
}
