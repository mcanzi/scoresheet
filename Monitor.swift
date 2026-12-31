import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

@MainActor
final class Viewfinder: ObservableObject {
  @Published var frame: CGImage?
}

final class CloseGuard: NSObject, NSWindowDelegate {
  private weak var original: NSWindowDelegate?
  private unowned let monitor: Monitor

  init(_ original: NSWindowDelegate?, monitor: Monitor) {
    self.original = original
    self.monitor = monitor
  }

  override func responds(to selector: Selector!) -> Bool {
    super.responds(to: selector) || original?.responds(to: selector) == true
  }

  override func forwardingTarget(for selector: Selector!) -> Any? { original }

  func windowShouldClose(_ sender: NSWindow) -> Bool { monitor.windowShouldClose(sender) }
}

@MainActor
final class Monitor: NSObject, NSApplicationDelegate, ObservableObject {
  enum Screen { case board, clock, games }
  enum CameraStatus: String {
    case starting = "Starting camera…"
    case recording = "Recording video"
  }

  @Published var task: Task<Void, Never>?
  @Published var failure: String?
  @Published private(set) var folderError: String?
  @Published private(set) var gamesProblem: String?
  @Published private(set) var finderProblem: String?
  @Published private(set) var report: String?
  @Published var selection = Set<URL>()
  @Published var correcting: RecordedGame?
  private(set) var exporting: Task<Void, Never>?
  var chosen: [RecordedGame] {
    if let review { return [review] }
    return selection.isEmpty ? games : games.filter { selection.contains($0.folder) }
  }
  var chosenLabel: String {
    if review != nil { return "this game" }
    return selection.isEmpty ? "all games" : chosen.count == 1 ? "the selected game" : "\(chosen.count) selected games"
  }
  var position: [UInt8]? { last?.position }
  @Published var gameState = Game.State.waiting
  @Published var firstLift: Reading?
  private var confirmation: Task<Void, Error>?
  @Published var moves = [Move]()
  @Published var last: Reading?
  @Published var screen = Screen.board {
    didSet { if oldValue == .games, screen != .games { clearMessages() } }
  }
  @Published var recording: Recording?
  var file: URL? { recording?.folder }
  @Published var rotated = false
  @Published var games: [RecordedGame] = []
  private var suggestion: Pairing? { games.lazy.compactMap(\.played).first?.following }
  @Published var review: RecordedGame?
  @Published var cameraStatus: CameraStatus?
  @Published var cameraError: String?
  @Published var finishing = false
  let viewfinder = Viewfinder()
  let analysis = Analysis()
  @Published var engine = EngineSettings.load()
  private var previewCamera: MovieCapture?
  private var camera: MovieCapture?
  private var videoTask: Task<Void, Never>?
  private var videoDeadline: Task<Void, Error>?
  @Published var pairing: Pairing?
  @Published var boardName = ""
  @Published var form = GameForm()
  @Published private(set) var settings = RecordingSettings.load()
  var settingUp: Bool { file == nil && task == nil }
  private var quitting = false
  private var closeGuard: CloseGuard?
  var leave = { NSApp.reply(toApplicationShouldTerminate: true) }
  var confirmStop: () -> Bool = {
    let alert = NSAlert()
    alert.messageText = "Stop recording and quit?"
    alert.informativeText = "Scoresheet will save this game without a result."
    let stop = alert.addButton(withTitle: "Stop and quit")
    stop.hasDestructiveAction = true
    stop.keyEquivalent = ""
    alert.addButton(withTitle: "Keep recording").keyEquivalent = "\u{1b}"
    return alert.runModal() == .alertFirstButtonReturn
  }
  private var outcome: Outcome?
  var beforeFirstMove: Bool { firstLift == nil && moves.isEmpty }
  var previewID: String? { screen != .games && (settingUp || task != nil) ? form.cameraID : nil }
  var showPreview: Bool {
    guard previewID != nil, !finishing, cameraError == nil else { return false }
    return screen == .clock ? file == nil || cameraStatus != nil : beforeFirstMove
  }

  var notices: [String] {
    let camera = task != nil ? cameraError : screen == .clock && settingUp ? form.cameraError : nil
    return [folderError ?? failure, camera, finderProblem, screen == .games ? gamesProblem : nil].compactMap { $0 }
  }

  func updatePreview() async {
    if !showPreview { viewfinder.frame = nil }
    await camera?.showPreview(showPreview)
  }

  var cameraCaption: String {
    if form.cameraError != nil || cameraError != nil { return "Camera unavailable" }
    if let cameraStatus { return cameraStatus.rawValue }
    return form.cameraID == nil ? "Camera off" : "Preview"
  }

  func preview(_ id: String?) async {
    guard settingUp else { return }
    form.authorizedID = nil
    viewfinder.frame = nil
    if let previous = previewCamera {
      previewCamera = nil
      await previous.stop()
    }
    guard let id, !Task.isCancelled else { return }
    form.cameraError = nil
    let allowed = await AVCaptureDevice.requestAccess(for: .video)
    guard !Task.isCancelled, previewID == id else { return }
    guard allowed else {
      form.cameraError = "Video is off. Allow Scoresheet in System Settings under Privacy & Security, Camera."
      form.cameraID = nil
      return
    }
    let capture = MovieCapture()
    previewCamera = capture
    do {
      let frames = try await capture.open(id: id)
      let deadline = Task {
        try await Task.sleep(for: .seconds(5))
        if previewCamera === capture && viewfinder.frame == nil {
          form.cameraError = "No preview from this camera within five seconds."
          form.cameraID = nil
          await capture.stop()
        }
      }
      defer { deadline.cancel() }
      for try await frame in frames {
        guard !Task.isCancelled, previewID == id else { break }
        if showPreview {
          viewfinder.frame = frame
          if form.authorizedID == nil { form.authorizedID = id }
        }
      }
    } catch {
      if !Task.isCancelled && previewCamera === capture {
        form.cameraError = error.localizedDescription
        form.cameraID = nil
      } else if camera === capture {
        cameraError = "Preview unavailable. " + error.localizedDescription
      }
    }
    if previewCamera === capture {
      previewCamera = nil
      await capture.stop()
    }
  }

  var readyStatus: String {
    if !moves.isEmpty { return form.cameraID == nil ? "Recording" : "Recording board" }
    if cameraStatus == .starting { return "Waiting for video…" }
    if cameraError != nil { return "Board ready. Video unavailable." }
    return "Ready. Lift a white piece to begin."
  }

  func refresh(in folder: URL? = nil, corrected: Bool = false) {
    do {
      try loadGames(settings, in: folder, corrected: corrected)
    } catch {
      games = []
      selection = []
      folderError = "Could not read the recordings. " + error.localizedDescription
    }
  }

  private func loadGames(_ source: RecordingSettings, in folder: URL? = nil, corrected: Bool = false) throws {
    try source.validateFolder()
    let switching = settings.root != source.root
    let reopened = switching || (folderError != nil && settingUp)
    let numbered = form.players.pairing.map { $0.game == Pairing.next(white: $0.white, black: $0.black, in: games) } == true
    let useSuggestion = form.players.test ? reopened || suggestion == nil : form.players.pairing != nil && form.players.pairing == suggestion
    games = try RecordedGame.list(in: folder ?? source.root)
    selection.formIntersection(games.map(\.folder))
    folderError = nil
    if switching {
      analysis.stop()
      clearMessages()
    }
    if reopened {
      review = nil
      correcting = nil
    }
    if file != nil {
      if switching { resetGame() }
    } else if reopened || corrected {
      if useSuggestion { form.players.pairing = suggestion }
      else if reopened || numbered { form.players.updateNumber(in: games) }
    }
  }

  func apply(_ updated: RecordingSettings, defaults: UserDefaults = .standard) throws {
    guard task == nil else { throw BoardError(message: "Finish recording before changing Settings.") }
    try loadGames(updated)
    settings = updated
    settings.store(in: defaults)
  }

  func save(_ value: String, as tag: GameTag, defaults: UserDefaults = .standard) {
    settings.tags[text: tag] = value
    settings.store(in: defaults)
  }

  var canCorrect: Bool { correcting == nil && chosen.count == 1 }

  func startCorrection() {
    guard canCorrect, let folder = chosen.first?.folder else { return }
    refresh()
    correcting = games.first { $0.folder == folder }
    if review != nil, let correcting { review = correcting }
  }

  func correct(_ game: RecordedGame, with correction: Correction) throws {
    guard task == nil else { throw BoardError(message: "Finish recording before correcting a game.") }
    let players = correction.players
    guard players.valid else { throw BoardError(message: "Check the player numbers and the game number.") }
    try RecordedGame.save(in: game.folder, pairing: players.pairing, outcome: correction.outcome, tags: correction.tags,
                          keepingDamaged: !game.readable)
    if file == game.folder { pairing = players.pairing }
    refresh(corrected: true)
    if review?.folder == game.folder { review = games.first { $0.folder == game.folder } }
  }

  var canAnalyse: Bool { chosen.contains(where: \.hasMoves) }

  func analyse() {
    guard task == nil else { return }
    if analysis.running { return show(analysis.interrupt()) }
    guard canAnalyse else { return }
    clearMessages()
    guard let program = Engine.program(engine.program) else {
      gamesProblem = "Stockfish was not found. Install it from stockfishchess.org or Homebrew, or choose the program in Settings."
      return
    }
    analysis.start(chosen, with: program, depth: engine.depth) { [self] folder in
      if let index = games.firstIndex(where: { $0.folder == folder }) { games[index].analysed = true }
      if review?.folder == folder { review?.analysed = true }
    } finished: { [self] batch in show(batch) }
  }

  private func show(_ batch: Analysis.Batch) {
    let reports = [report, batch.report].compactMap { $0 }
    report = reports.isEmpty ? nil : reports.joined(separator: ". ")
    if !batch.problems.isEmpty { gamesProblem = "Not analysed. " + batch.problems.joined(separator: " ") }
  }

  func open(_ folder: URL) {
    finderProblem = NSWorkspace.shared.open(folder) ? nil : "Could not open \(folder.lastPathComponent) in Finder."
  }

  func export(as format: ExportFormat) {
    guard exporting == nil else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [UTType(filenameExtension: format.rawValue)!]
    panel.nameFieldStringValue = chosen.count == 1 ? chosen[0].folder.lastPathComponent : "Scoresheet games"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    export(as: format, to: url)
  }

  func export(as format: ExportFormat, to url: URL) {
    let games = Array(chosen.reversed())
    clearMessages()
    report = "Exporting…"
    exporting = Task {
      do {
        let export = try await Export.write(games, as: format)
        if export.count > 0 { try export.text.write(to: url, atomically: true, encoding: .utf8) }
        report = export.count == 0 ? nil : "Exported \(export.count == 1 ? "1 game" : "\(export.count) games") to \(url.lastPathComponent)"
        if !export.problems.isEmpty { gamesProblem = "Left out of the export. " + export.problems.joined(separator: " ") }
      } catch {
        report = nil
        gamesProblem = "Could not export the games. " + error.localizedDescription
      }
      exporting = nil
    }
  }

  private func clearMessages() {
    gamesProblem = nil
    finderProblem = nil
    report = nil
  }

  func goBack() {
    if review != nil { review = nil }
    else if screen != .board { screen = .board }
  }

  func stop(_ result: Outcome?) {
    guard let task, !task.isCancelled, !finishing else { return }
    confirmation?.cancel()
    outcome = result
    task.cancel()
  }

  func receive(_ reading: Reading, game: Game, recording: Recording) {
    if file == nil {
      self.recording = recording
      if let capture = previewCamera {
        previewCamera = nil
        if let id = form.cameraID, id == form.authorizedID, task?.isCancelled == false {
          recordVideo(capture, in: recording)
        } else {
          Task { await capture.stop() }
        }
      }
    }
    if case .result = gameState, task?.isCancelled == true { return }
    last = reading
    do {
      let changed = try game.update(reading)
      firstLift = game.firstLift
      if changed {
        moves = game.moves
        try recording.save(moves, firstLift: firstLift)
      }
      guard gameState != game.state else { return }
      confirmation?.cancel()
      gameState = game.state
      if case .result(let score) = gameState, task?.isCancelled == false {
        confirmation = Task {
          try await Task.sleep(for: .seconds(1))
          stop(score)
        }
      }
    } catch {
      failure = error.localizedDescription
      stop(nil)
    }
  }

  func recordVideo(_ capture: MovieCapture, in recording: Recording) {
    camera = capture
    cameraStatus = .starting
    videoTask = Task {
      var problem: String?
      do {
        try await capture.run(in: recording) {
          if self.camera === capture { self.cameraStatus = .recording }
        }
      } catch {
        problem = "Video interrupted. " + error.localizedDescription
      }
      if camera === capture { videoEnded(problem) }
    }
  }

  private func videoEnded(_ error: String?) {
    videoDeadline?.cancel()
    videoDeadline = nil
    camera = nil
    videoTask = nil
    if let error { cameraError = error }
    cameraStatus = nil
    viewfinder.frame = nil
    if finishing { closeGame() }
  }

  func finish(_ result: Result<Void, Error>) {
    confirmation?.cancel()
    confirmation = nil
    if case .failure(let error) = result { failure = error.localizedDescription }
    if let recording, let outcome {
      do {
        try recording.checkFile()
        try RecordedGame.save(in: recording.folder, pairing: pairing, outcome: outcome, tags: settings.tags)
      } catch {
        failure = "Could not save the result. " + error.localizedDescription
      }
    }
    guard let camera else { closeGame(); return }
    finishing = true
    Task { await camera.stop() }
    videoDeadline = Task {
      try await Task.sleep(for: .seconds(8))
      videoTask?.cancel()
      videoEnded("Video did not finish saving. Check the movie in Finder.")
    }
  }

  private func closeGame() {
    finishing = false
    task = nil
    if let recording {
      do {
        try recording.checkFile()
        let warnings = [failure, gameState == .pending ? RecordedGame.pending : nil, cameraError].compactMap { $0 }
        if !warnings.isEmpty { try RecordedGame.warn(in: recording.folder, warning: warnings.joined(separator: " ")) }
      } catch {
        failure = "Could not finish saving the game. " + error.localizedDescription
      }
      selection = [recording.folder]
      refresh(in: recording.folder.deletingLastPathComponent())
      screen = .games
    }
    if quitting { quit() }
  }

  func prepare() {
    guard task == nil else { return }
    screen = .board
    review = nil
    failure = nil
    refresh()
    resetGame()
  }

  private func resetGame() {
    cameraError = nil
    recording = nil
    last = nil
    firstLift = nil
    moves = []
    pairing = nil
    boardName = ""
    gameState = .waiting
    form = GameForm()
    form.players.pairing = suggestion
    form.scan()
  }

  func connect(_ players: Pairing?, board: BoardPort) {
    guard settingUp, folderError == nil else { return }
    let game: Game
    do {
      try settings.validateFolder()
    } catch {
      folderError = error.localizedDescription
      return
    }
    do {
      game = try Game()
    } catch {
      failure = error.localizedDescription
      return
    }
    report = nil
    finderProblem = nil
    if analysis.running { show(analysis.interrupt()) }
    failure = nil
    outcome = nil
    pairing = players
    let name = board.name
    let destination = settings
    boardName = name
    task = Task.detached {
      let result = Result {
        let port = try board.confirmed(in: boardPorts())
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Recording a chess game")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        var log: Recording?
        let stream = Result {
          try readBoard(port: port) { reading in
            let recording = try log ?? Recording(root: destination.root, start: reading, pairing: players,
                                                 board: name, tags: destination.tags)
            log = recording
            try recording.append(reading)
            DispatchQueue.main.async {
              self.receive(reading, game: game, recording: recording)
            }
          }
        }
        try log?.close()
        try stream.get()
      }
      DispatchQueue.main.async { self.finish(result) }
    }
  }

  private func quit() {
    Task {
      await analysis.ending?.value
      await previewCamera?.stop()
      await exporting?.value
      leave()
    }
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

  func guardClosing(of window: NSWindow) {
    guard !(window.delegate is CloseGuard) else { return }
    closeGuard = CloseGuard(window.delegate, monitor: self)
    window.delegate = closeGuard
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    NSApp.terminate(sender)
    return false
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if file != nil, let task, !task.isCancelled, !finishing, !confirmStop() { return .terminateCancel }
    analysis.stop()
    guard task != nil else {
      if previewCamera == nil && exporting == nil && analysis.ending == nil { return .terminateNow }
      quit()
      return .terminateLater
    }
    quitting = true
    stop(nil)
    return .terminateLater
  }
}
