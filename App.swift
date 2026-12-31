import SwiftUI

struct Diagram: View {
  static let images = Board.pieces[1...12].map { piece in
    let name = (piece == piece.uppercased() ? "w" : "b") + piece.uppercased()
    let url = Bundle.main.url(forResource: name, withExtension: "png")!
    return Image(nsImage: NSImage(contentsOf: url)!)
  }

  let position: [UInt8]
  let latest: String
  let rotated: Bool

  var body: some View {
    GeometryReader { area in
      let width = Board.displaySide(in: area.size)
      let side = width / 8
      let images = Self.images
      Canvas { context, _ in
        for cell in 0..<64 {
          let index = rotated ? 63 - cell : cell
          let row = cell / 8
          let col = cell % 8
          let rect = CGRect(x: CGFloat(col) * side, y: CGFloat(row) * side, width: side, height: side)
          let light = Board.isLight(index)
          let square = Board.name(index)
          let path = Path(rect)
          context.fill(path, with: .color(light ? Palette.board_light : Palette.board_dark))
          if latest.contains(square) {
            context.fill(path, with: .color(Palette.board_last.opacity(Palette.alpha)))
          }
          let value = position[index]
          if value != 0 {
            if value <= images.count {
              context.draw(images[Int(value) - 1], in: rect)
            } else {
              context.draw(Text(Board.pieces[Int(value)]).font(.nextBold(side / 2)), at: CGPoint(x: rect.midX, y: rect.midY))
            }
          }
        }
      }
      .frame(width: width, height: width)
      .clipShape(RoundedRectangle(cornerRadius: 5))
      .position(x: area.size.width / 2, y: area.size.height / 2)
      Canvas { context, size in
        let edge = CGPoint(x: (size.width - width) / 2, y: (size.height - width) / 2)
        let font = Font.digits(min(17, max(10, side * 0.20)))
        let gap = min(18, width * 0.045)
        for i in 0..<8 {
          let mark = Board.name((rotated ? 7 - i : i) * 9)
          let mid = side * (CGFloat(i) + 0.5)
          context.draw(Text(mark.suffix(1)).font(font).foregroundColor(Palette.muted),
            at: CGPoint(x: edge.x - gap, y: edge.y + mid))
          context.draw(Text(mark.prefix(1)).font(font).foregroundColor(Palette.muted),
            at: CGPoint(x: edge.x + mid, y: edge.y + width + gap))
        }
      }
    }
    .aspectRatio(1, contentMode: .fit)
    .accessibilityLabel("Board position")
  }
}

@main
struct ScoresheetApp: App {
  @NSApplicationDelegateAdaptor(Monitor.self) var monitor

  init() {
    for ext in ["ttf", "woff2"] {
      for font in Bundle.main.urls(forResourcesWithExtension: ext, subdirectory: nil) ?? [] {
        precondition(CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil), "Could not load \(font.lastPathComponent)")
      }
    }
  }
  var body: some Scene {
    Window("Scoresheet", id: "board") {
      Panel(monitor: monitor)
        .focusedSceneObject(monitor)
        .onDisappear { monitor.stop(nil) }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeMainNotification)) { event in
          guard let window = event.object as? NSWindow, window.identifier?.rawValue == "board",
                let toolbar = window.toolbar else { return }
          if #available(macOS 15, *) { toolbar.allowsDisplayModeCustomization = false }
          toolbar.displayMode = .iconOnly
        }
        .onAppear(perform: monitor.prepare)
    }
    .windowResizability(.contentMinSize)
    .windowToolbarStyle(.unified(showsTitle: false))
    .commands { GameMenu() }
    .defaultSize(width: 1080, height: 720)

    Settings { Preferences(monitor: monitor) }
      .windowResizability(.contentSize)
  }
}

struct GameMenu: Commands {
  @FocusedObject var monitor: Monitor?

  var body: some Commands {
    CommandMenu("Game") {
      if let monitor {
        BackButton(monitor: monitor)
        GameActions(monitor: monitor)
        if monitor.screen == .board {
          RotateButton(monitor: monitor)
          if monitor.settingUp {
            Button(monitor.form.cameraID == nil ? "Turn video on" : "Turn video off") {
              monitor.form.toggleVideo()
            }
            .keyboardShortcut("v", modifiers: [])
          }
        }
      }
    }
  }
}
