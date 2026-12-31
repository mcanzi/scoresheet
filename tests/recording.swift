import Foundation

let trials = Bundle.main.bundleURL.appendingPathComponent("trials", isDirectory: true)
  .appendingPathComponent(CommandLine.arguments.dropFirst().first ?? "all", isDirectory: true)

func trialFolder() -> URL { trials.appendingPathComponent(UUID().uuidString, isDirectory: true) }

func closedRecording(in root: URL, start: Reading, pairing: Pairing? = nil, tags: [GameTag: String] = [:]) throws -> Recording {
  let recording = try Recording(root: root, start: start, pairing: pairing, tags: tags)
  try recording.append(start)
  try recording.close()
  return recording
}

@MainActor
func recordingTests(_ packet: Packet, _ game: Game) throws {
  let stamp = Reading(date: Date(timeIntervalSince1970: 1798718730.616), monotonic: 92345, packet: packet, position: nil)
  guard stamp.clock.hasSuffix("30.616") else { throw BoardError(message: "Wrong millisecond: \(stamp.clock)") }
  let root = trialFolder()
  let recording = try Recording(root: root, start: stamp, board: "Lab board")
  try recording.append(stamp)
  try recording.append(stamp)
  try recording.save(game.moves)
  try recording.close()
  func contents(_ name: String) throws -> String {
    try String(contentsOf: recording.folder.appendingPathComponent(name), encoding: .utf8)
  }
  let events = try contents("events.csv").split(separator: "\n")
  precondition(events.count == 3 && events[1] == events[2])
  precondition(events[1].hasSuffix(",1798718730616,92345,a8,r,8e00050008"))
  let moves = try contents("moves.csv").split(separator: "\n")
  let list = try contents("moves.txt")
  let files = try FileManager.default.contentsOfDirectory(atPath: recording.folder.path)
  precondition(files.sorted() == ["board.txt", "events.csv", "moves.csv", "moves.txt"])
  precondition(moves[0] == "ply,move,uci,local_time,unix_ms,monotonic_ns")
  for (row, move) in zip(moves.dropFirst(), game.moves) {
    precondition(row.hasSuffix(",\(move.time.timestamp)"))
  }
  precondition(moves.count == 12 && moves.last!.contains("11,O-O,e1g1"))
  let replay = try Game().replay(Turn.read(in: recording.folder))
  precondition(replay == game.moves.map { Position(fen: $0.fen, cells: $0.position) })
  precondition(list == "e4 a6 e5 d5 exd6 exd6 Nf3 Nc6 Be2 Nf6 O-O\n")
  let existing = try RecordedGame.list(in: root)
  precondition(existing.count == 1 && existing[0].folder == recording.folder)
  precondition(existing[0].start == stamp.localTime && existing[0].outcome == nil)
  precondition(existing[0].board == "Lab board")
  precondition(existing[0].result == "No result" && stamp.clock.hasPrefix(existing[0].time))
  precondition(existing[0].day.count == 10 && existing[0].folder.lastPathComponent.hasPrefix(existing[0].day))
  precondition(existing[0].opening == "1. e4 a6 2. e5 d5 3. exd6 exd6")
  let outcomes: [Outcome] = [.white, .black, .draw]
  precondition(outcomes.map(\.rawValue) == ["1-0", "0-1", "1/2-1/2"])
  var recent = [URL]()
  for (i, outcome) in outcomes.enumerated() {
    let start = Reading(date: stamp.date.addingTimeInterval(Double(i + 1)), monotonic: UInt64(i + 1),
                        packet: packet, position: nil)
    let next = try Recording(root: root, start: start)
    try next.append(start)
    if i != 0 { try next.save(Array(game.moves.prefix(i))) }
    try next.close()
    try RecordedGame.save(in: next.folder, pairing: nil, outcome: outcome)
    recent.insert(next.folder, at: 0)
  }
  let saved = try RecordedGame.list(in: root)
  precondition(saved.map(\.folder) == recent + [recording.folder])
  precondition(saved.compactMap(\.outcome) == outcomes.reversed())
  precondition(saved.map(\.opening).prefix(3) == ["1. e4 a6", "1. e4", ""])
  let unchanged = try contents("moves.txt")
  precondition(unchanged == list)
  let pair = Pairing(white: 12, black: 9, game: 4)
  precondition(Pairing(white: 9, black: 9, game: 1) == nil)
  precondition(Pairing(white: 1, black: 2, game: 0) == nil)
  guard let pair else { throw BoardError(message: "Rejected a valid pairing") }
  try RecordedGame.save(in: recording.folder, pairing: pair)
  let history = try RecordedGame.list(in: root)
  precondition(history.last?.pairing == pair)
  precondition(Pairing.next(white: 9, black: 12, in: history) == 5)
  precondition(Pairing.next(white: 12, black: 9, in: history) == 5)
  precondition(Pairing.next(white: 12, black: 7, in: history) == 1)
  precondition(pair.following == Pairing(white: 9, black: 12, game: 5))
  precondition(outcomes.map { pair.winner($0) } == ["P12", "P9", "draw"])
  for result in outcomes {
    try RecordedGame.save(in: recording.folder, pairing: pair, outcome: result)
    let updated = try RecordedGame.list(in: root)
    precondition(updated.last?.outcome == result && updated.last?.pairing == pair)
    let csv = try contents("game.csv")
    precondition(csv.hasSuffix("4,P12,P9,\(result.rawValue),\(pair.winner(result))\n"))
  }
  let emptyGame = saved.first { $0.opening.isEmpty }!
  try RecordedGame.save(in: emptyGame.folder, pairing: pair.following)
  let noMoves = try RecordedGame.list(in: root)
  precondition(Pairing.next(white: 12, black: 9, in: noMoves) == 5)
  try RecordedGame.save(in: recent[0], pairing: pair.following)
  let played = try RecordedGame.list(in: root)
  precondition(Pairing.next(white: 12, black: 9, in: played) == 6)
  try "broken".write(to: recent[1].appendingPathComponent("game.csv"), atomically: true, encoding: .utf8)
  let damaged = try RecordedGame.list(in: root)
  precondition(damaged[1].issue != nil && damaged.last?.pairing == pair)
  guard damaged[1].untitled == "Unknown players", existing[0].untitled == "Test game" else {
    throw BoardError(message: "A game with damaged details was listed as a test")
  }
  try RecordedGame.warn(in: recent[1], warning: RecordedGame.pending)
  let unresolved = try RecordedGame.list(in: root)
  guard unresolved[1].unresolved, unresolved[1].issue != RecordedGame.pending else {
    throw BoardError(message: "One recording problem hid another")
  }
  let renamed = root.appendingPathComponent("0000 renamed game", isDirectory: true)
  try FileManager.default.moveItem(at: recent[0], to: renamed)
  let sorted = try RecordedGame.list(in: root)
  guard sorted.first?.folder == renamed else { throw BoardError(message: "Renaming a game changed its start order") }
  try RecordedGame.save(in: renamed, pairing: pair, outcome: .draw)
  try RecordedGame.warn(in: renamed, warning: "Check last move.")
  let warned = try RecordedGame.list(in: root)
  precondition(warned.first?.issue == "Check last move." && warned.first?.outcome == .draw)
  do {
    _ = try Recording(root: root, start: stamp)
    preconditionFailure("Replaced a recording")
  } catch let error as CocoaError {
    precondition(error.code == .fileWriteFileExists)
  }
  let moved = try Recording(root: root.appendingPathComponent("moved"), start: stamp)
  let raw = moved.folder.appendingPathComponent("events.csv")
  try FileManager.default.moveItem(at: raw, to: raw.deletingLastPathComponent().appendingPathComponent("old.csv"))
  for operation in [{ try moved.append(stamp) }, moved.close] {
    do {
      try operation()
      throw BoardError(message: "Missing raw file went undetected")
    } catch let error as BoardError where error.message.contains("moved") {}
  }
  let missing = try RecordedGame.list(in: moved.folder.deletingLastPathComponent())
  precondition(missing.first?.issue != nil)
  let protected = try Recording(root: root.appendingPathComponent("protected"), start: stamp)
  let monitor = Monitor()
  monitor.task = Task {}
  monitor.receive(stamp, game: game, recording: protected)
  monitor.stop(.white)
  try FileManager.default.moveItem(at: protected.folder, to: root.appendingPathComponent("original"))
  try FileManager.default.createDirectory(at: protected.folder, withIntermediateDirectories: false)
  let sentinel = protected.folder.appendingPathComponent("game.csv")
  try "Other game".write(to: sentinel, atomically: true, encoding: .utf8)
  monitor.finish(Result { try protected.close() })
  let savedGame = try String(contentsOf: sentinel, encoding: .utf8)
  guard savedGame == "Other game", monitor.failure != nil else {
    throw BoardError(message: "Stopping overwrote another game's result")
  }
  do {
    try protected.save(game.moves)
    preconditionFailure("Saved moves in a different folder")
  } catch is BoardError {}
  let remaining = try FileManager.default.contentsOfDirectory(atPath: protected.folder.path)
  precondition(remaining == ["game.csv"])
  print("Timestamps, packet and move logs, results, game list, colour swap and game numbers passed")
}
