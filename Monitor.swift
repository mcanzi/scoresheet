import SwiftUI
import AVFoundation

@MainActor
final class Viewfinder: ObservableObject {
  @Published var frame: CGImage?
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
  var position: [UInt8]? { last?.position }
  @Published var gameState = Game.State.waiting
  @Published var firstLift: Reading?
  private var confirmation: Task<Void, Error>?
  @Published var moves = [Move]()
  @Published var last: Reading?
  @Published var screen = Screen.board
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
  private var outcome: Outcome?
  var beforeFirstMove: Bool { firstLift == nil && moves.isEmpty }
  var previewID: String? { screen == .board || task != nil ? form.cameraID : nil }
  var showPreview: Bool {
    screen == .board && previewID != nil && beforeFirstMove &&
      cameraError == nil && (settingUp || task != nil)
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

  func refresh(in folder: URL? = nil) {
    do {
      try loadGames(settings, in: folder)
    } catch {
      games = []
      folderError = "Could not read the recordings. " + error.localizedDescription
    }
  }

  private func loadGames(_ source: RecordingSettings, in folder: URL? = nil) throws {
    try source.validateFolder()
    let switching = settings.root != source.root
    let updateForm = switching || (folderError != nil && settingUp)
    let useSuggestion = form.test || (form.pairing != nil && form.pairing == suggestion)
    games = try RecordedGame.list(in: folder ?? source.root)
    folderError = nil
    guard updateForm else { return }
    review = nil
    if file != nil {
      resetGame()
    } else if useSuggestion {
      form.pairing = suggestion
    } else {
      form.updateNumber(in: games)
    }
  }

  func apply(_ updated: RecordingSettings, defaults: UserDefaults = .standard) throws {
    guard task == nil else { throw BoardError(message: "Finish recording before changing Settings.") }
    try loadGames(updated)
    settings = updated
    settings.store(in: defaults)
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
      let wasPreviewing = beforeFirstMove
      firstLift = game.firstLift
      if changed {
        moves = game.moves
        try recording.save(moves, firstLift: firstLift)
      }
      if let camera, wasPreviewing != beforeFirstMove {
        let visible = beforeFirstMove
        if !visible { viewfinder.frame = nil }
        Task { await camera.showPreview(visible) }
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
      refresh(in: recording.folder.deletingLastPathComponent())
      screen = .games
    }
    if quitting { NSApp.reply(toApplicationShouldTerminate: true) }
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
    form.pairing = suggestion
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

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if let previewCamera, task == nil {
      Task {
        await previewCamera.stop()
        NSApp.reply(toApplicationShouldTerminate: true)
      }
      return .terminateLater
    }
    guard task != nil else { return .terminateNow }
    quitting = true
    stop(nil)
    return .terminateLater
  }
}
