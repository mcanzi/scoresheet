import SwiftUI

struct ControlButtonStyle: ButtonStyle {
  static let iconSize: CGFloat = 32
  var bordered = false

  func makeBody(configuration: Configuration) -> some View {
    let size: CGFloat = bordered ? 36 : Self.iconSize
    let border = RoundedRectangle(cornerRadius: 7)
    configuration.label
      .font(bordered ? .nextRegular : .nextBold(16))
      .fixedSize()
      .padding(.horizontal, bordered ? 10 : 0)
      .frame(minWidth: size, minHeight: size)
      .background(configuration.isPressed ? Palette.vine : bordered ? Palette.raised : .clear, in: border)
      .overlay { if bordered { border.strokeBorder(Palette.muted) } }
      .contentShape(Rectangle())
      .modifier(ControlOpacity())
  }
}

private struct ControlOpacity: ViewModifier {
  @Environment(\.isEnabled) private var enabled
  func body(content: Content) -> some View {
    content.opacity(enabled ? 1 : 0.6)
  }
}

struct RotateButton: View {
  @ObservedObject var monitor: Monitor
  var body: some View {
    Button("Rotate", systemImage: "arrow.triangle.2.circlepath") { monitor.rotated.toggle() }
      .hotkey(.rotate)
      .help("Rotate the board")
      .accessibilityValue(Diagram.orientation(monitor.rotated))
  }
}

struct BackButton: View {
  @ObservedObject var monitor: Monitor
  var escape = false
  var body: some View {
    if monitor.screen != .board {
      let reviewing = monitor.review != nil
      Button(reviewing ? "Games" : "Board", systemImage: "chevron.left", action: monitor.goBack)
        .hotkey(escape ? .back : reviewing ? .closeReview : .board)
        .disabled(monitor.correcting != nil)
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
            .hotkey(result.hotkey)
        }
        Divider()
        Button("No result") { monitor.stop(nil) }
      } label: {
        Label("Stop", systemImage: "stop.fill")
      }
      .help("Stop recording and choose a result (Shift Command W, B or D)")
    }
  }

  var body: some View {
    actions.disabled(monitor.correcting != nil)
  }

  @ViewBuilder var actions: some View {
    if monitor.screen == .games, !monitor.games.isEmpty {
      Button("Correct…", systemImage: "pencil") { monitor.startCorrection() }
        .hotkey(.correct)
        .disabled(!monitor.canCorrect)
        .help("Correct the players, result or details of one game")
      AnalyseButton(monitor: monitor, analysis: monitor.analysis)
      ExportMenu(monitor: monitor)
      FinderButton(folder: monitor.review?.folder ?? monitor.settings.root, monitor: monitor)
    }
    if monitor.review == nil {
      if monitor.screen == .board {
        Button("Clock view", systemImage: "clock") { monitor.screen = .clock }
          .hotkey(.clock)
          .help("Enlarge the Mac clock")
        if monitor.task == nil {
          Button("Games", systemImage: "list.bullet") {
            monitor.refresh()
            monitor.screen = .games
          }
          .hotkey(.games)
          .help("Review recorded games")
        }
      }
      if monitor.task != nil {
        stop.disabled(monitor.finishing)
      } else if monitor.screen == .games || (monitor.file != nil && monitor.screen == .board) {
        Button("New game", systemImage: "plus", action: monitor.prepare)
          .hotkey(.newGame)
          .help("Set up a new game")
      }
    }
  }
}

struct Field: View {
  let label: String
  @Binding var text: String
  var prompt = "Optional"
  @FocusState private var focused: Bool

  var body: some View {
    TextField(label, text: $text, prompt: Text(prompt).foregroundColor(Palette.muted))
      .labelsHidden()
      .textFieldStyle(.plain)
      .focused($focused)
      .padding(.horizontal, 7)
      .frame(height: 26)
      .background(Palette.floor, in: RoundedRectangle(cornerRadius: 5))
      .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(focused ? Palette.pandan : Palette.muted, lineWidth: focused ? 2 : 1))
      .modifier(ControlOpacity())
      .accessibilityLabel(label)
  }
}

struct HostReader: NSViewRepresentable {
  let update: @MainActor (NSView) -> Void

  final class Probe: NSView {
    var update: (@MainActor (NSView) -> Void)?

    override func viewDidMoveToWindow() {
      guard window != nil else { return }
      DispatchQueue.main.async { [weak self] in
        if let self { update?(self) }
      }
    }
  }

  func makeNSView(context: Context) -> Probe {
    let probe = Probe()
    probe.update = update
    return probe
  }

  func updateNSView(_ probe: Probe, context: Context) {}
}

extension View {
  func iconButtons() -> some View {
    labelStyle(.iconOnly).buttonStyle(ControlButtonStyle())
  }

  func sectionHeading(_ size: CGFloat) -> some View {
    font(.heading(size)).foregroundStyle(Palette.pandan).accessibilityAddTraits(.isHeader)
  }

  func highlighted(_ active: Bool) -> some View {
    background(active ? Palette.pandan.opacity(0.10) : .clear)
      .background(active ? Palette.floor.opacity(Backdrop.opacity) : .clear)
      .overlay(alignment: .leading) {
        if active {
          Capsule().fill(Palette.pandan).frame(width: 4).padding(.vertical, 6)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
      }
  }
}
