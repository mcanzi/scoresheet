import AVFoundation
import VideoToolbox

struct Camera: Identifiable, Sendable {
  let id: String
  let name: String

  static func list() -> [Camera] {
    AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external],
      mediaType: .video, position: .unspecified).devices.map {
      Camera(id: $0.uniqueID, name: $0.localizedName)
    }
  }

  static func timestamp(pts: CMTime, clock: CMClock) throws -> UInt64 {
    let host = CMClockGetHostTimeClock()
    let presentation = CMSyncConvertTime(pts, from: clock, to: host)
    let now = CMClockGetTime(host)
    let receipt = monotonicNow()
    let age = CMTimeSubtract(now, presentation).convertScale(1_000_000_000, method: .default)
    guard age.isNumeric, age.value >= 0, UInt64(age.value) <= receipt else {
      throw BoardError(message: "Invalid camera timestamp.")
    }
    return receipt - UInt64(age.value)
  }
}

final class PreviewFrames: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
  let frames = AsyncThrowingStream<CGImage, Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
  private var last = CMTime.invalid

  func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
    append(sample.imageBuffer, at: sample.presentationTimeStamp)
  }

  func append(_ buffer: CVPixelBuffer?, at time: CMTime) {
    if last.isNumeric, (time - last).seconds < 1 / 15.0 { return }
    last = time
    guard let buffer else {
      frames.continuation.finish(throwing: BoardError(message: "Camera delivered no preview image."))
      return
    }
    var frame: CGImage?
    let status = VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &frame)
    guard status == noErr, let frame else {
      frames.continuation.finish(throwing: BoardError(message: "Cannot display the camera preview (\(status))."))
      return
    }
    frames.continuation.yield(frame)
  }
}

final class MovieDelegate: NSObject, AVCaptureFileOutputDelegate, AVCaptureFileOutputRecordingDelegate {
  enum Event: Sendable {
    case firstFrame(UInt64)
    case writing
    case finished(String?)
  }

  let events = AsyncStream<Event>.makeStream()
  private let lock = NSLock()
  private var target: (CMClock, Recording)?
  private var started = false

  func arm(_ clock: CMClock, recording: Recording) {
    lock.withLock { target = (clock, recording) }
  }

  func disarm() -> Bool {
    lock.withLock {
      target = nil
      return started
    }
  }

  func fileOutputShouldProvideSampleAccurateRecordingStart(_ output: AVCaptureFileOutput) -> Bool { true }

  func fileOutput(_ output: AVCaptureFileOutput, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                  from connection: AVCaptureConnection) {
    lock.withLock {
      guard let (clock, recording) = target else { return }
      target = nil
      do {
        let start = try Camera.timestamp(pts: sampleBuffer.presentationTimeStamp, clock: clock)
        try recording.checkFile()
        started = true
        events.continuation.yield(.firstFrame(start))
        output.startRecording(to: recording.folder.appendingPathComponent(Video.movie), recordingDelegate: self)
      } catch {
        events.continuation.yield(.finished(error.localizedDescription))
      }
    }
  }

  func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL,
                  from connections: [AVCaptureConnection]) {
    events.continuation.yield(.writing)
  }

  func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                  from connections: [AVCaptureConnection], error: Error?) {
    events.continuation.yield(.finished(error?.localizedDescription))
  }
}

actor MovieCapture {
  private lazy var session = AVCaptureSession()
  private lazy var output = Self.makeOutput()
  private let delegate = MovieDelegate()
  private let feed = AVCaptureVideoDataOutput()
  private let preview = PreviewFrames()
  private var stopping = false
  private var recording = false

  static func makeOutput() -> AVCaptureMovieFileOutput {
    let output = AVCaptureMovieFileOutput()
    output.minFreeDiskSpaceLimit = 100 * 1024 * 1024
    return output
  }

  static func isVideoOnly(_ types: [AVMediaType]) -> Bool {
    types.contains(.video) && !types.contains(.audio) && !types.contains(.muxed)
  }

  func showPreview(_ visible: Bool) {
    feed.connection(with: .video)?.isEnabled = visible
  }

  func stop() {
    guard !stopping else { return }
    stopping = true
    if delegate.disarm() {
      output.stopRecording()
    } else {
      delegate.events.continuation.yield(.finished("Stopped before the first video frame."))
      shutdown()
    }
  }

  private func shutdown() {
    if session.isRunning { session.stopRunning() }
    feed.setSampleBufferDelegate(nil, queue: nil)
    preview.frames.continuation.finish()
    output.delegate = nil
    delegate.events.continuation.finish()
  }

  private func timeout() {
    guard !recording, !stopping else { return }
    delegate.events.continuation.yield(.finished("No video confirmed within five seconds."))
    stop()
  }

  func open(id: String) throws -> AsyncThrowingStream<CGImage, Error> {
    guard !stopping else { throw BoardError(message: "Stopped before video capture began.") }
    guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
      throw BoardError(message: "Camera access is off in System Settings.")
    }
    guard let device = AVCaptureDevice(uniqueID: id), device.isConnected,
          Self.isVideoOnly([.video, .audio, .muxed].filter(device.hasMediaType)) else {
      throw BoardError(message: "The selected camera is unavailable.")
    }
    let input = try AVCaptureDeviceInput(device: device)
    guard session.canAddInput(input) else { throw BoardError(message: "Could not open the selected camera.") }
    session.addInputWithNoConnections(input)
    if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
    guard let video = input.ports.first(where: { $0.mediaType == .video }) else {
      throw BoardError(message: "No video port on \(device.localizedName).")
    }
    for destination: AVCaptureOutput in [output, feed] {
      guard session.canAddOutput(destination) else { throw BoardError(message: "Cannot preview and record this camera.") }
      session.addOutputWithNoConnections(destination)
      let connection = AVCaptureConnection(inputPorts: [video], output: destination)
      guard session.canAddConnection(connection) else {
        throw BoardError(message: "Could not connect \(device.localizedName) to Scoresheet.")
      }
      session.addConnection(connection)
    }
    let types = output.connections.flatMap { $0.inputPorts.map(\.mediaType) }
    guard Self.isVideoOnly(types) else { throw BoardError(message: "Could not isolate silent video on \(device.localizedName).") }
    try Task.checkCancellation()
    feed.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    feed.alwaysDiscardsLateVideoFrames = true
    feed.setSampleBufferDelegate(preview, queue: DispatchQueue(label: "Scoresheet.preview"))
    output.delegate = delegate
    session.startRunning()
    guard session.isRunning else {
      shutdown()
      throw BoardError(message: "Camera did not start.")
    }
    return preview.frames.stream
  }

  func run(in log: Recording, onStart: @MainActor @Sendable () -> Void) async throws {
    defer { shutdown() }
    guard !stopping, session.isRunning, let clock = session.synchronizationClock else {
      throw BoardError(message: "Camera stopped before recording began.")
    }
    delegate.arm(clock, recording: log)
    let deadline = Task {
      try await Task.sleep(for: .seconds(5))
      timeout()
    }
    defer { deadline.cancel() }
    var timingFailure: Error?
    for await event in delegate.events.stream {
      switch event {
      case .firstFrame(let first):
        do {
          try log.checkFile()
          try Video.saveStart(first, in: log.folder)
        }
        catch { timingFailure = error; stop() }
      case .writing:
        recording = true
        if !stopping { await onStart() }
      case .finished(let error):
        if let timingFailure { throw timingFailure }
        if let error { throw BoardError(message: error) }
        guard recording else { throw BoardError(message: "The camera did not write any video.") }
        guard stopping else { throw BoardError(message: "Camera stopped before the end of the game.") }
        return
      }
    }
    try Task.checkCancellation()
  }
}
