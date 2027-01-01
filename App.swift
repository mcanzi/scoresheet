import SwiftUI

private extension View {
  func configureWindow(_ update: @escaping @MainActor (NSWindow) -> Void) -> some View {
    background(HostReader { $0.window.map(update) })
  }
}

@main
struct ScoresheetApp: App {
  @NSApplicationDelegateAdaptor(Monitor.self) var monitor
  @AppStorage("lightMode") private var lightMode = false

  init() {
    UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])
    let graphite = ["AppleAccentColor": -1]
    let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
    UserDefaults.standard.setVolatileDomain(arguments.merging(graphite) { $1 }, forName: UserDefaults.argumentDomain)
    for ext in ["ttf", "woff2"] {
      for font in Bundle.main.urls(forResourcesWithExtension: ext, subdirectory: nil) ?? [] {
        precondition(CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil), "Could not load \(font.lastPathComponent)")
      }
    }
  }

  private func useIcons(in window: NSWindow) {
    if #available(macOS 15, *) { window.toolbar?.allowsDisplayModeCustomization = false }
    window.toolbar?.displayMode = .iconOnly
  }

  var body: some Scene {
    Window("Opening Scoresheet", id: "launch") {
      Launch().scoresheetStyle(lightMode)
        .ignoresSafeArea()
        .configureWindow { window in
          window.isMovable = false
          window.styleMask.remove(.closable)
          if let screen = window.screen {
            window.setFrameOrigin(Splash.origin(for: window.frame.size, on: screen.frame))
          }
          for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
          }
        }
    }
    .windowStyle(.hiddenTitleBar)
    .windowResizability(.contentSize)
    .defaultPosition(.center)
    .commandsRemoved()

    Window("Scoresheet", id: "board") {
      Panel(monitor: monitor)
        .scoresheetStyle(lightMode)
        .configureWindow { window in
          monitor.guardClosing(of: window)
          window.makeFirstResponder(nil)
          useIcons(in: window)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeMainNotification)) { note in
          if let window = note.object as? NSWindow, window.identifier?.rawValue == "board" { useIcons(in: window) }
        }
        .focusedSceneObject(monitor)
        .onAppear(perform: monitor.prepare)
    }
    .windowResizability(.contentMinSize)
    .windowToolbarStyle(.unified(showsTitle: false))
    .commands {
      GameMenu(monitor: monitor)
      CommandGroup(replacing: .appInfo) {
        Button("About Scoresheet") {
          let credits = NSAttributedString(string: """
            Scoresheet uses the MIT Licence. Chess pieces by sadsnake1 (Tatiana, CC BY-NC-SA 4.0). Chess rules from chess.js by Jeff Hlywa \
            (BSD 2-Clause). Theme Serif and Atkinson Hyperlegible use the SIL Open Font Licence.
            """, attributes: [.foregroundColor: NSColor.labelColor, .font: NSFont.systemFont(ofSize: 11)])
          NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
        }
      }
      CommandGroup(replacing: .help) { HotkeysButton().hotkey(.help) }
      CommandGroup(after: .toolbar) {
        Toggle("Light mode", isOn: $lightMode).hotkey(.theme)
      }
    }
    .defaultSize(width: 1080, height: 720)

    Window("Keyboard shortcuts", id: HotkeysButton.window) { Hotkeys().scoresheetStyle(lightMode) }
      .windowResizability(.contentSize)
      .commandsRemoved()

    Settings { Preferences(monitor: monitor).scoresheetStyle(lightMode) }
      .windowResizability(.contentSize)
  }
}

struct Launch: View {
  private final class Opening: ObservableObject {
    let start = Date.now
    @Published var finished = false
  }

  @Environment(\.openWindow) private var openWindow
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @StateObject private var opening = Opening()

  var body: some View {
    TimelineView(.animation(paused: reduceMotion || opening.finished)) { tick in
      let fraction = min(1, max(0, tick.date.timeIntervalSince(opening.start) / Splash.duration))
      Splash(progress: reduceMotion ? 0 : fraction)
    }
    .task {
      do {
        if !reduceMotion { try await Task.sleep(for: .seconds(Splash.duration)) }
      } catch { return }
      opening.finished = true
      openWindow(id: "board")
      NSApp.windows.first { $0.identifier?.rawValue == "launch" }?.close()
    }
  }
}

struct GameMenu: Commands {
  @ObservedObject var monitor: Monitor
  @FocusedObject private var focused: Monitor?

  var body: some Commands {
    CommandMenu("Game") {
      BackButton(monitor: monitor)
      GameActions(monitor: monitor)
      if monitor.screen == .board {
        RotateButton(monitor: monitor)
        if monitor.settingUp {
          Button(monitor.form.cameraID == nil ? "Turn video on" : "Turn video off") {
            monitor.form.toggleVideo()
          }
          .hotkey(.video)
          .disabled(focused == nil)
        }
      }
    }
  }
}
