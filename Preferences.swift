import SwiftUI

struct Preferences: View {
  @ObservedObject var monitor: Monitor
  @AppStorage("lightMode") private var lightMode = false
  @StateObject private var attempt = Attempt()

  private final class Attempt: ObservableObject {
    @Published var problem: String?
    @Published var engine: Result<String, Error>?
  }

  func save(in folder: URL?) {
    var updated = monitor.settings
    updated.folder = folder
    do {
      try monitor.apply(updated)
      attempt.problem = nil
    } catch {
      attempt.problem = error.localizedDescription
    }
  }

  func chooseFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.directoryURL = monitor.settings.root
    panel.prompt = "Choose"
    if panel.runModal() == .OK, let url = panel.url { save(in: url.resolvingSymlinksInPath()) }
  }

  func chooseEngine() {
    let panel = NSOpenPanel()
    panel.directoryURL = Engine.program(monitor.engine.program)?.deletingLastPathComponent()
    panel.prompt = "Choose"
    if panel.runModal() == .OK, let url = panel.url { monitor.engine.program = url }
  }

  func checkEngine() async {
    attempt.engine = nil
    guard monitor.task == nil, let program = Engine.program(monitor.engine.program) else { return }
    do {
      let name = try await Engine.analyse([], depth: 1, with: program).name
      attempt.engine = .success(name)
    } catch {
      if !Task.isCancelled { attempt.engine = .failure(error) }
    }
  }

  @ViewBuilder var stockfish: some View {
    let program = Engine.program(monitor.engine.program)
    VStack(alignment: .leading, spacing: 10) {
      if let program {
        switch attempt.engine {
        case .success(let name): Text(name).help(program.path)
        case .failure(let error): Text(error.localizedDescription).foregroundStyle(Palette.hornbill)
        case nil: Text(monitor.task == nil ? "Checking \(program.lastPathComponent)…" : "Not checked during a recording")
        }
      } else {
        Text(monitor.engine.program == nil ? "Not installed" : "The chosen program is missing.")
      }
      HStack {
        Button("Choose program…", action: chooseEngine)
        if monitor.engine.program != nil {
          Button("Find automatically") { monitor.engine.program = nil }
        }
      }
      if program == nil {
        Link("Get Stockfish", destination: URL(string: "https://stockfishchess.org/download/")!)
          .font(.nextBold(16)).foregroundStyle(Palette.pandan)
      }
      Stepper("Depth \(monitor.engine.depth)", value: $monitor.engine.depth, in: EngineSettings.depths)
      Text("Optional. Analyse in Games evaluates every move to this depth, several games at once. Each step deeper takes longer.")
        .font(.callout).foregroundStyle(Palette.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
    .task(id: [monitor.engine.program?.path, monitor.task == nil ? nil : "recording"]) { await checkEngine() }
    .onChange(of: monitor.engine) { monitor.engine.store() }
  }

  var body: some View {
    let recording = monitor.task != nil
    let path = monitor.settings.root.path
    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 20, verticalSpacing: 22) {
      GridRow {
        Text("Appearance").gridColumnAlignment(.trailing)
        Picker("Appearance", selection: $lightMode) {
          Text("Dark").tag(false)
          Text("Light").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
      }
      GridRow {
        Text("Recordings")
        VStack(alignment: .leading, spacing: 10) {
          Text((path as NSString).abbreviatingWithTildeInPath)
            .textSelection(.enabled).lineLimit(2).truncationMode(.middle).help(path)
          HStack {
            Button("Choose folder…", action: chooseFolder)
            if monitor.settings.folder != nil {
              Button("Use default") { save(in: nil) }
            }
          }
          .disabled(recording)
          Text(recording ? "Finish recording to change the folder."
            : "New games and video go to this folder. Existing files stay where they are.")
            .font(.callout).foregroundStyle(Palette.muted)
            .fixedSize(horizontal: false, vertical: true)
          if let problem = attempt.problem ?? monitor.folderError {
            Text(problem).foregroundStyle(Palette.hornbill).fixedSize(horizontal: false, vertical: true)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      GridRow {
        Text("Stockfish")
        stockfish
      }
    }
    .padding(24)
    .frame(width: 500)
    .onAppear { attempt.problem = nil }
  }
}
