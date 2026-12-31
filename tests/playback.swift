import AVFoundation

@MainActor
func videoTests() async throws {
  precondition(GameForm().cameraID == nil)
  let root = Bundle.main.bundleURL.appendingPathComponent("trial-\(UUID().uuidString)")
  let start = Reading(date: .now, monotonic: monotonicNow(), packet: Packet(bytes: [0x86], square: "", piece: ""), position: nil)
  let log = try Recording(root: root, start: start)
  try log.append(start)
  try log.close()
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
  let moves = folder.appendingPathComponent("moves.csv")
  let noTurns = try Video.moves(in: folder, duration: 2)
  precondition(noTurns.isEmpty)
  let header = "ply,move,uci,local_time,unix_ms,monotonic_ns\n"
  let data = header + """
    1,e4,e2e4,2026-12-31T12:00:00.001+0100,5000,900000000
    2,c5,c7c5,2026-12-31T12:01:00.222+0100,2000,2123456789
    3,Nf3,g1f3,2026-12-31T12:02:00.000+0100,6000,3000000000
    """
  try data.write(to: moves, atomically: true, encoding: .utf8)
  precondition(!Video.exists(in: folder))
  do {
    _ = try Video.moves(in: folder, duration: 2)
    preconditionFailure("Accepted a movie without a start time")
  } catch let error as CocoaError where error.code == .fileReadNoSuchFile {}
  try Video.saveStart(1_000_000_000, in: folder)
  let turns = try Video.moves(in: folder, duration: 2)
  precondition(turns.map(\.san) == ["e4", "c5", "Nf3"])
  precondition(turns[1].clock == "12:01:00.222")
  precondition(turns[0].offset == nil && turns[2].offset == nil)
  precondition(turns[1].offset == 1_123_456_789)
  try (header + "1,e4,broken\n").write(to: moves, atomically: true, encoding: .utf8)
  do {
    _ = try Video.moves(in: folder, duration: 2)
    preconditionFailure("Accepted a corrupt move time")
  } catch is BoardError {}
  let monitor = Monitor()
  precondition(!monitor.showPreview)
  precondition(monitor.cameraCaption == "Camera off")
  monitor.form.cameraError = "Disconnected"
  precondition(monitor.cameraCaption == "Camera unavailable")
  monitor.form.cameraError = nil
  monitor.form.cameraID = "test"
  precondition(monitor.showPreview && monitor.file == nil && monitor.cameraStatus == nil)
  monitor.form.authorizedID = "test"
  monitor.form.cameraID = "new"
  guard monitor.form.authorizedID == nil else { throw BoardError(message: "Old camera still armed") }
  monitor.screen = .games
  precondition(!monitor.showPreview)
  monitor.form.white = "123"
  monitor.goBack()
  precondition(monitor.form.white == "123" && monitor.showPreview)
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
