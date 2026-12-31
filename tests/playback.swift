import AVFoundation

@MainActor
func videoTests() async throws {
  precondition(GameForm().cameraID == nil)
  let root = trialFolder()
  let start = Reading(date: .now, monotonic: monotonicNow(), packet: Packet(bytes: [0x86], square: "", piece: ""), position: nil)
  let log = try closedRecording(in: root, start: start)
  let folder = log.folder
  let movie = folder.appendingPathComponent(Video.movie)
  let preview = PreviewFrames()
  let feed: AVCaptureVideoDataOutputSampleBufferDelegate = preview
  precondition(feed.captureOutput(_:didOutput:from:) != nil)
  var image: CVPixelBuffer?
  guard CVPixelBufferCreate(nil, 160, 90, kCVPixelFormatType_32BGRA, nil, &image) == kCVReturnSuccess else {
    throw BoardError(message: "Cannot create preview fixture")
  }
  preview.append(image, at: .zero)
  preview.frames.continuation.finish()
  var images = preview.frames.stream.makeAsyncIterator()
  let first = try await images.next()
  precondition(first?.width == 160 && first?.height == 90)
  precondition(!Video.exists(in: folder))
  let sink = MovieDelegate()
  let delegate: AVCaptureFileOutputDelegate = sink
  precondition(delegate.fileOutput != nil)
  precondition(delegate.fileOutputShouldProvideSampleAccurateRecordingStart(AVCaptureMovieFileOutput()))
  let output = MovieCapture.makeOutput()
  precondition(output.minFreeDiskSpaceLimit >= 100 * 1024 * 1024)
  precondition(MovieCapture.isVideoOnly([.video]))
  guard MovieCapture.isVideoOnly([.video, .metadata]), MovieCapture.isVideoOnly([.timecode, .video]) else {
    throw BoardError(message: "Rejected a silent camera with an auxiliary stream")
  }
  precondition(!MovieCapture.isVideoOnly([.metadata]))
  precondition(!MovieCapture.isVideoOnly([.video, .muxed]))
  precondition(!MovieCapture.isVideoOnly([.video, .audio]))
  precondition(!MovieCapture.isVideoOnly([.muxed]) && !MovieCapture.isVideoOnly([]))
  let callback: AVCaptureFileOutputRecordingDelegate = sink
  guard let started = callback.fileOutput(_:didStartRecordingTo:from:) else {
    throw BoardError(message: "No video confirmation callback")
  }
  started(output, movie, [])
  sink.events.continuation.finish()
  var frames = sink.events.stream.makeAsyncIterator()
  guard case .writing = await frames.next() else {
    throw BoardError(message: "Camera writing was not confirmed")
  }
  let capture = MovieCapture()
  await capture.stop()
  await capture.stop()
  do {
    try await capture.run(in: log) { preconditionFailure("Started an abandoned recording") }
    preconditionFailure("Opened the camera after Stop")
  } catch is BoardError {}
  let host = CMClockGetHostTimeClock()
  let before = monotonicNow()
  let pts = CMClockGetTime(host) - CMTime(seconds: 0.075, preferredTimescale: 1_000_000_000)
  let time = try Camera.timestamp(pts: pts, clock: host)
  precondition(time + 76_000_000 >= before && time + 74_000_000 <= monotonicNow())
  do {
    _ = try Camera.timestamp(pts: .invalid, clock: host)
    preconditionFailure("Accepted an invalid presentation time")
  } catch is BoardError {}
  let moves = folder.appendingPathComponent(Recording.moves)
  let blank = Playback()
  await blank.load(try RecordedGame.list(in: root)[0])
  var noTurns = blank.turns
  try Video.link(&noTurns, in: folder, duration: 2)
  precondition(noTurns.isEmpty && blank.moveProblem == nil)
  let header = "ply,move,uci,local_time,unix_ms,monotonic_ns\n"
  let data = header + """
    1,e4,e2e4,2026-12-31T12:00:00.001+0100,5000,900000000
    2,c5,c7c5,2026-12-31T12:01:00.222+0100,2000,2123456789
    3,Nf3,g1f3,2026-12-31T12:02:00.000+0100,6000,3000000000
    """
  try data.write(to: moves, atomically: true, encoding: .utf8)
  precondition(!Video.exists(in: folder))
  let original = try RecordedGame.list(in: root)[0]
  let backup = folder.appendingPathComponent("moved.csv")
  try FileManager.default.moveItem(at: moves, to: backup)
  let missing = Playback()
  await missing.load(original)
  try FileManager.default.moveItem(at: backup, to: moves)
  guard missing.moveProblem != nil else { throw BoardError(message: "Review hid a missing move file") }
  func openReview() async throws -> Playback {
    let game = try RecordedGame.list(in: root)[0]
    precondition(game.hasMoves && !game.hasVideo)
    let playback = Playback()
    await playback.load(game)
    return playback
  }
  let normal = try await openReview()
  precondition(normal.selected == nil && normal.position == Board.initial && normal.turns.count == 3)
  try RecordedGame.warn(in: folder, warning: RecordedGame.pending)
  let review = try await openReview()
  guard review.turns.map(\.san) == ["e4", "c5", "Nf3"], review.selected == 2, review.player == nil else {
    throw BoardError(message: "Review without video expected Nf3 after an unresolved position. Loaded \(review.turns.count) moves")
  }
  precondition(review.position?[45] == 3 && review.position?[62] == 0)
  for index in [1, 0, 0, 2] {
    review.seek(index)
    precondition(review.selected == index && review.position?[36] == 1)
    precondition(review.position?[26] == (index >= 1 ? 7 : 0))
    precondition(review.position?[45] == (index == 2 ? 3 : 0))
  }
  review.seek(nil)
  precondition(review.position == Board.initial)
  let steps = [1, 1, 1, 1, -1, -1, -1, -1].map { change in
    review.step(change)
    return review.selected
  }
  guard steps == [0, 1, 2, 2, 1, 0, nil, nil] else {
    throw BoardError(message: "Stepping through three moves and back gave \(steps)")
  }
  let unchanged = try String(contentsOf: moves, encoding: .utf8)
  precondition(data == unchanged)
  var turns = review.turns
  do {
    try Video.link(&turns, in: folder, duration: 2)
    preconditionFailure("Accepted a movie without a start time")
  } catch let error as CocoaError where error.code == .fileReadNoSuchFile {}
  try Video.saveStart(1_000_000_000, in: folder)
  try Video.link(&turns, in: folder, duration: 2)
  precondition(turns.map(\.san) == ["e4", "c5", "Nf3"])
  precondition(turns[1].clock == "12:01:00.222")
  precondition(turns[0].offset == nil && turns[2].offset == nil)
  precondition(turns[1].offset == 1_123_456_789)
  try await scrubTests(root, movie: movie)
  review.turns = turns
  review.follow(1.2)
  precondition(review.current?.san == "c5")
  review.follow(0.5)
  guard review.current?.san == "e4" else {
    throw BoardError(message: "Playback missed the opening move before the first frame")
  }
  review.seek(nil)
  precondition(review.current == nil)
  for (move, bad, faulty) in [("e2e4", "e2e5", 0), ("e2e4", "d2d4", 0), ("e2e4", "", 0), ("g1f3", "g1h3", 2), (",Nf3,", ",Nf3+,", 2)] {
    let invalid = data.replacingOccurrences(of: move, with: bad)
    try invalid.write(to: moves, atomically: true, encoding: .utf8)
    let corrupt = try await openReview()
    guard corrupt.turns.count == 3, corrupt.moveProblem?.contains(corrupt.label(faulty)) == true else {
      throw BoardError(message: "One faulty move hid the others. \(corrupt.turns.count) listed, \(corrupt.moveProblem ?? "no message")")
    }
    for index in 0..<3 {
      corrupt.seek(index)
      precondition((corrupt.position == nil) == (index >= faulty))
    }
  }
  let list = folder.appendingPathComponent(Recording.list)
  try "e4 c5 Nf3".write(to: list, atomically: true, encoding: .utf8)
  try FileManager.default.removeItem(at: moves)
  let lost = Playback()
  await lost.load(try RecordedGame.list(in: root)[0])
  guard lost.moveProblem?.contains("Missing moves.csv") == true else {
    throw BoardError(message: "Review said that a game without its move file had no moves")
  }
  try FileManager.default.removeItem(at: list)
  try (header + "1,e4,broken\n").write(to: moves, atomically: true, encoding: .utf8)
  do {
    _ = try Turn.read(in: folder)
    preconditionFailure("Accepted a corrupt move time")
  } catch is BoardError {}
  let monitor = Monitor()
  precondition(!monitor.showPreview)
  precondition(monitor.cameraCaption == "Camera off")
  monitor.form.cameraError = "Disconnected"
  precondition(monitor.cameraCaption == "Camera unavailable")
  monitor.screen = .clock
  precondition(monitor.notices == [monitor.form.cameraError] && !monitor.showPreview)
  monitor.goBack()
  monitor.form.cameraError = nil
  monitor.form.cameraID = "test"
  precondition(monitor.showPreview && monitor.file == nil && monitor.cameraStatus == nil)
  monitor.form.authorizedID = "test"
  monitor.form.cameraID = "new"
  guard monitor.form.authorizedID == nil else { throw BoardError(message: "Old camera still armed") }
  monitor.screen = .games
  precondition(!monitor.showPreview)
  monitor.form.players.white = "123"
  monitor.goBack()
  precondition(monitor.form.players.white == "123" && monitor.showPreview)
  monitor.form.cameraID = nil
  precondition(!monitor.showPreview)
  monitor.task = Task {}
  monitor.recording = log
  monitor.recordVideo(MovieCapture(), in: log)
  precondition(monitor.readyStatus == "Waiting for video…")
  monitor.stop(.white)
  monitor.stop(.black)
  monitor.finish(.success(()))
  let score = try String(contentsOf: folder.appendingPathComponent("game.csv"), encoding: .utf8)
  precondition(monitor.finishing && score.hasSuffix(",,,1-0,\n"))
  while monitor.task != nil { await Task.yield() }
  precondition(monitor.cameraError != nil && monitor.failure == nil && monitor.screen == .games)
  let saved = try String(contentsOf: folder.appendingPathComponent("game.csv"), encoding: .utf8)
  precondition(saved == score)
  print("Optional video, saved moves, clock changes and out of range seeks passed")
}

func writeMovie(to url: URL, seconds: Int) async throws {
  let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
  let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 160, AVVideoHeightKey: 90])
  let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
  writer.add(input)
  guard writer.startWriting() else { throw writer.error ?? BoardError(message: "Cannot write the video fixture") }
  writer.startSession(atSourceTime: .zero)
  for frame in 0..<(seconds * 10) {
    var image: CVPixelBuffer?
    CVPixelBufferCreate(nil, 160, 90, kCVPixelFormatType_32BGRA, nil, &image)
    while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
    guard let image, adaptor.append(image, withPresentationTime: CMTime(value: Int64(frame), timescale: 10)) else {
      throw writer.error ?? BoardError(message: "Cannot write a video fixture frame")
    }
  }
  input.markAsFinished()
  writer.endSession(atSourceTime: CMTime(value: Int64(seconds), timescale: 1))
  await writer.finishWriting()
  if let error = writer.error { throw error }
}

@MainActor
func scrubTests(_ root: URL, movie: URL) async throws {
  try await writeMovie(to: movie, seconds: 2)
  let playback = Playback()
  await playback.load(try RecordedGame.list(in: root)[0])
  guard let player = playback.player, playback.timingProblem == nil else {
    throw BoardError(message: "Could not open the video fixture. \(playback.problem ?? playback.timingProblem ?? "")")
  }
  func expect(_ san: String?, _ action: String) async throws {
    try await Task.sleep(for: .milliseconds(400))
    guard playback.current?.san == san else {
      throw BoardError(message: "\(action) showed \(playback.current?.san ?? "the start"), expected \(san ?? "the start")")
    }
  }
  func scrub(_ seconds: Double) async {
    await player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
  }
  try await expect("Nf3", "Opening an unresolved game")
  await scrub(1.5)
  try await expect("c5", "Scrubbing the paused video forward")
  await scrub(0.5)
  try await expect("e4", "Scrubbing the paused video back")
  playback.seek(nil)
  try await expect(nil, "Returning to the start")
  playback.seek(1)
  try await expect("c5", "Selecting a move")
  playback.seek(2)
  try await expect("Nf3", "Selecting a move outside the video")
  await scrub(1.0)
  player.play()
  playback.seek(2)
  try await expect("Nf3", "Selecting a move outside the video during playback")
  precondition(player.rate == 0)
  playback.stop()
  let sync = movie.deletingLastPathComponent().appendingPathComponent("video.csv")
  let timing = try Data(contentsOf: sync)
  try FileManager.default.removeItem(at: sync)
  let unlinked = Playback()
  await unlinked.load(try RecordedGame.list(in: root)[0])
  unlinked.player?.play()
  unlinked.seek(1)
  guard unlinked.timingProblem != nil, unlinked.current?.san == "c5", unlinked.player?.rate == 1 else {
    throw BoardError(message: "Stepping through moves stopped a video without timing")
  }
  unlinked.stop()
  try timing.write(to: sync)
  try FileManager.default.removeItem(at: movie)
  print("Paused scrubbing, move selection and unlinked video passed")
}
