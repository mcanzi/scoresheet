import Foundation

@MainActor
func moveTests(_ packet: Packet) async throws {
  var game = try Game()
  var board = Board()
  var received = 0
  let initial = Board.initial
  var monitor = Monitor()
  var recording: Recording?

  func feed(_ message: [UInt8]) throws {
    let packets = try message.compactMap { try board.receive($0) }
    precondition(packets.count == 1)
    received += 1
    let reading = Reading(date: Date(timeIntervalSince1970: Double(received)), monotonic: UInt64(received),
                          packet: packets[0], position: board.position)
    if let recording {
      try recording.append(reading)
      monitor.receive(reading, game: game, recording: recording)
    } else {
      try game.update(reading)
    }
  }

  func play(_ events: String) throws {
    for item in events.split(separator: " ") {
      let square = (0..<64).first { Board.name($0) == item.prefix(2) }!
      let piece = Board.pieces.firstIndex(of: String(item.suffix(1)))!
      try feed([0x8e, 0, 5, UInt8(square), UInt8(piece)])
    }
  }

  try feed([0x86, 0, 67] + initial)
  precondition(game.state == .ready)
  try play("e2. e3P e4P e3. d7. d5p d5. d5P e4. d5. d7q d7. d6q d8. d5q d6.")
  precondition(game.moves.map(\.san) == ["e4", "d5", "exd5", "Qxd5"])
  precondition(game.moves.map { $0.time.monotonic } == [4, 7, 9, 16])
  try play("d5. d8q d5P d5. e4P d5p d5. d7p e4. e2P")
  precondition(game.moves.isEmpty)
  try play("e4P e4P e2.")
  guard game.moves.last?.time.monotonic == UInt64(received - 2) else {
    throw BoardError(message: "Repeated destination changed the move time")
  }
  try play("e4. e2P")
  try play("d2. d2P d2. d5P")
  precondition(game.moves.isEmpty && game.state == .pending)
  try play("d5. d4P d7. d5p b1. c3N g8. f6n")
  precondition(game.moves.map(\.san) == ["d4", "d5", "Nc3", "Nf6"])
  precondition(game.moves.last?.time.monotonic == UInt64(received))
  try play("f6. g8n c3. b1N d5. d7p d4. d2P")
  precondition(game.moves.isEmpty)
  try play("e2. e4P a7. a6p e4. e5P d7. d5p e5. d6P d5.")
  precondition(game.moves.last?.san == "exd6" && game.moves.last?.time.monotonic == UInt64(received - 1))
  try play("d6. e7. d6p g1. f3N b8. c6n f1. e2B g8. f6n")
  precondition(game.moves.last?.san == "Nf6")
  try play("h1. f1R e1. g1K")
  precondition(game.moves.last?.san == "O-O" && game.moves.count == 11)
  try play("g1. e1K f1. h1R e1. g1K h1. f1R")
  precondition(game.moves.last?.uci == "e1g1" && game.moves.count == 11)
  try recordingTests(packet, game)
  try play("f6.")
  precondition(game.state == .pending)
  try play("g8n")
  precondition(game.state == .ready && game.moves.last?.san == "Ng8")
  game = try Game()
  try feed([0x86, 0, 67] + initial)
  try play("a2. a4P h7. h5p a4. a5P h5. h4p a5. a6P h4. h3p b7. a6. b7P h3. g2. g2p b7. a8. a8N")
  precondition(game.moves.last?.uci == "b7a8n" && game.moves.last?.san == "bxa8=N")
  game = try Game()
  try feed([0x86, 0, 67] + initial)
  try play("f2. f3P e7. e5p g2. g4P d8. h4q")
  precondition(game.moves.last?.san == "Qh4#")
  try play("e2. e4P")
  precondition(game.state == .pending && game.moves.count == 4)
  game = try Game()
  try feed([0x86, 0, 67] + Array(repeating: 0, count: 64))
  try play("e4P")
  try feed([0x86, 0, 67] + initial)
  try play("e2. e4P")
  guard game.moves.last?.time.monotonic == UInt64(received) else {
    throw BoardError(message: "Move reused a placement from before the board snapshot")
  }
  func reset() throws {
    game = try Game()
    try feed([0x86, 0, 67] + initial)
    precondition(game.firstLift == nil)
  }
  try reset()
  try play("e7. e7p e3. e1. e8. d5K e4k")
  precondition(game.firstLift == nil && game.state != .result(.white))
  try reset()
  try play("b1.")
  precondition(game.firstLift?.monotonic == UInt64(received) && game.moves.isEmpty)
  try play("b1N")
  precondition(game.firstLift == nil)
  try play("g1. g1. f3N")
  precondition(game.firstLift?.monotonic == UInt64(received - 2))
  precondition(game.moves.first?.time.monotonic == UInt64(received))
  try play("f3. g1N")
  guard game.firstLift == nil else { throw BoardError(message: "Takeback kept the first lift") }
  try play("a2. e2. a2P e4P")
  precondition(game.firstLift?.monotonic == UInt64(received - 2))
  try play("d2. d4P e4. e2P")
  guard game.moves.first?.san == "d4", game.firstLift?.monotonic == UInt64(received - 3) else {
    throw BoardError(message: "Wrong lift for a corrected opening move")
  }
  try play("e2. e4P d4. d2P")
  guard game.moves.first?.san == "e4", game.firstLift?.monotonic == UInt64(received - 3) else {
    throw BoardError(message: "The second correction reused the original lift")
  }
  try reset()
  try play("a2. a4P e7. e6p a4. a5P e8. e7k a5. a6P e7. d6k h2. h3P")
  precondition(game.moves.count == 7 && game.moves.last?.san == "h3")
  try play("d6. e1. e5k d4K")
  precondition(game.state == .result(.black) && game.moves.count == 7)
  try play("e1K")
  precondition(game.state == .pending)
  for (left, right, score): (String, String, Outcome) in [
    ("d5", "e4", .white), ("d4", "e5", .black), ("e4", "e5", .draw),
    ("d4", "d5", .draw), ("d4", "e4", .draw), ("d5", "e5", .draw)
  ] {
    for (white, black) in [(left, right), (right, left)] {
      try reset()
      try play("a2. a4P e1. e8. \(black)k")
      precondition(game.state == .pending)
      try play("\(white)K \(white)K")
      precondition(game.state == .result(score) && game.moves.map(\.san) == ["a4"])
      try play("\(white).")
      precondition(game.state == .pending)
    }
  }
  func begin() throws -> Recording {
    monitor = Monitor()
    let root = trialFolder()
    let connection = Reading(date: Date(timeIntervalSince1970: 0), monotonic: 0, packet: packet, position: nil)
    monitor.pairing = Pairing(white: 21, black: 42, game: 3)
    let log = try Recording(root: root, start: connection, pairing: monitor.pairing)
    recording = log
    monitor.task = Task { for await _ in AsyncStream<Void>.makeStream().stream {} }
    try reset()
    return log
  }
  defer { monitor.task?.cancel() }
  let manual = try begin()
  try play("e2.")
  monitor.stop(.white)
  try play("e4P")
  try manual.close()
  monitor.finish(.success(()))
  guard monitor.moves.first?.san == "e4" else { throw BoardError(message: "Manual stop lost the last move") }
  guard monitor.games.first?.opening == "1. e4", monitor.games.first?.outcome == .white else {
    throw BoardError(message: "Wrong games folder after stop")
  }
  let log = try begin()
  let root = log.folder.deletingLastPathComponent()
  let initialTime = monitor.last!.localTime
  precondition(monitor.readyStatus == "Ready. Lift a white piece to begin.")
  monitor.form.cameraID = "preview"
  precondition(monitor.showPreview)
  try play("b1.")
  precondition(!monitor.showPreview)
  monitor.screen = .clock
  try play("b1N")
  precondition(monitor.beforeFirstMove && !monitor.showPreview)
  monitor.goBack()
  monitor.goBack()
  precondition(monitor.screen == .board && monitor.showPreview)
  precondition(monitor.task?.isCancelled == false && monitor.file == log.folder)
  try clockTests(monitor, play: play)
  let resetGame = try RecordedGame.list(in: root)
  precondition(resetGame.first?.issue == nil && resetGame.first?.start == initialTime)
  guard resetGame.first?.hasMoves == false else { throw BoardError(message: "A takeback left an empty replay") }
  try play("a2.")
  let lift = monitor.last!
  try play("a3P e1. d5K e8. e4k e4.")
  precondition(!monitor.showPreview)
  try await Task.sleep(for: .milliseconds(1200))
  precondition(monitor.task?.isCancelled == false)
  try play("d5. d4K e5k")
  try await Task.sleep(for: .milliseconds(1200))
  precondition(monitor.task?.isCancelled == true)
  try play("e5.")
  precondition(monitor.gameState == .result(.black))
  monitor.stop(.white)
  try log.close()
  monitor.finish(.success(()))
  let games = try RecordedGame.list(in: root)
  precondition(games.count == 1 && games[0].start == lift.localTime && games[0].outcome == .black)
  let stamp = try String(contentsOf: log.folder.appendingPathComponent("start.csv"), encoding: .utf8)
  precondition(stamp == "local_time,unix_ms,monotonic_ns\n\(lift.timestamp)\n")
  precondition(games[0].opening == "1. a3" && games[0].issue == nil && games[0].pairing == monitor.pairing)
  precondition(monitor.screen == .games && monitor.failure == nil)
  monitor.review = games[0]
  monitor.goBack()
  precondition(monitor.review == nil && monitor.screen == .games)
  monitor.goBack()
  precondition(monitor.screen == .board && monitor.moves.last?.san == "a3")
  try FileManager.default.moveItem(at: log.folder.appendingPathComponent("events.csv"),
                                   to: root.appendingPathComponent("backup.csv"))
  let missing = try RecordedGame.list(in: root)
  precondition(missing.first?.issue != nil && missing.first?.outcome == .black)
  print("First lift, all king placements, automatic stop and saved result passed")
  print("Moves, timing, captures, takebacks, en passant, castling, promotion and mate passed")
}
