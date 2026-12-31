import Foundation

struct SampleGame {
  static let opening = [("e4", "e2e4"), ("e5", "e7e5"), ("Nf3", "g1f3"), ("Nc6", "b8c6")]
  var moves = Self.opening
  var gap: UInt64 = 7_218_000_000
  var pairing: Pairing?
  var outcome: Outcome?
  var tags = [GameTag: String]()
  var warning: String?

  func write(to root: URL, day: Int, packet: Packet) throws -> URL {
    let date = DateComponents(calendar: .current, year: 2026, month: 12, day: day, hour: 15).date!
    let start = Reading(date: date, monotonic: 1_000_000_000, packet: packet, position: nil)
    let folder = try closedRecording(in: root, start: start).folder
    try RecordedGame.save(in: folder, pairing: pairing, outcome: outcome, tags: tags)
    if !moves.isEmpty {
      let rows = moves.enumerated().map { index, move in
        let passed = Double(Int64(bitPattern: gap)) / 1e9 * Double(index)
        let time = Reading(date: date.addingTimeInterval(passed), monotonic: start.monotonic &+ UInt64(index) &* gap, packet: packet, position: nil)
        return "\(index + 1),\(move.0),\(move.1),\(time.timestamp)\n"
      }
      try (Recording.moveHeader + "\n" + rows.joined()).write(
        to: folder.appendingPathComponent(Recording.moves), atomically: true, encoding: .utf8)
      try moves.map(\.0).joined(separator: " ").write(
        to: folder.appendingPathComponent(Recording.list), atomically: true, encoding: .utf8)
    }
    if let warning { try RecordedGame.warn(in: folder, warning: warning) }
    return folder
  }
}

func expect<Value: Equatable>(_ found: Value, _ wanted: Value, _ rule: String) throws {
  guard found == wanted else { throw BoardError(message: "\(rule)\nExpected \(wanted)\nFound    \(found)") }
}

@MainActor
func exportTests(_ packet: Packet) async throws {
  let root = trialFolder()
  var sample = SampleGame()
  sample.pairing = Pairing(white: 5, black: 6, game: 2)
  sample.outcome = .white
  sample.tags = [.event: "Blitz \"A\" \\ B", .venue: "Zürich", .round: "1", .timeControl: "10+5"]
  let folder = try sample.write(to: root, day: 1, packet: packet)
  func only(_ folder: URL) throws -> RecordedGame { try RecordedGame.list(in: root).first { $0.folder == folder }! }
  let complete = try await Export.write([try only(folder)], as: .pgn)
  try expect(complete.text, """
    [Event "Blitz \\"A\\" \\\\ B"]
    [Site "Zürich"]
    [Date "2026.12.01"]
    [Round "1.2"]
    [White "P5"]
    [Black "P6"]
    [Result "1-0"]
    [Recording "\(folder.lastPathComponent)"]
    [TimeControl "600+5"]

    1. e4 e5 { [%emt 0:00:07.218] } 2. Nf3 { [%emt 0:00:07.218] } 2... Nc6
    { [%emt 0:00:07.218] } 1-0


    """, "A complete game in PGN")
  try expect(complete.count, 1, "Games exported")
  try expect(complete.problems, [], "Problems in a complete game")

  var partial = sample
  partial.tags = [.venue: "Zürich"]
  let part = try await Export.write([try only(try partial.write(to: root, day: 9, packet: packet))], as: .pgn).text
  guard part.contains("[Event \"?\"]\n[Site \"Zürich\"]"), part.contains("[Round \"2\"]"), !part.contains("TimeControl") else {
    throw BoardError(message: "Details left blank were exported as\n\(part)")
  }

  let blank = try SampleGame(warning: RecordedGame.pending).write(to: root, day: 2, packet: packet)
  let unfinished = try await Export.write([try only(blank)], as: .pgn).text
  for line in ["[Event \"?\"]", "[Site \"?\"]", "[Round \"?\"]", "[White \"?\"]", "[Result \"*\"]"] {
    guard unfinished.contains(line + "\n") else { throw BoardError(message: "Missing \(line) in\n\(unfinished)") }
  }
  guard !unfinished.contains("TimeControl"), unfinished.hasSuffix("*\n\n"),
        unfinished.replacingOccurrences(of: "\n", with: " ").contains(RecordedGame.pending) else {
    throw BoardError(message: "An unfinished test game was exported as\n\(unfinished)")
  }

  var faulty = SampleGame()
  faulty.moves[2] = ("Nf3", "g1h3")
  let stopped = try await Export.write([try only(try faulty.write(to: root, day: 3, packet: packet))], as: .pgn)
  let flat = stopped.text.replacingOccurrences(of: "\n", with: " ")
  guard flat.contains("2. Nf3 is illegal"), !flat.contains("Nc6"), flat.contains("1. e4 e5 {"), stopped.count == 1 else {
    throw BoardError(message: "A faulty move was exported as\n\(stopped.text)")
  }

  let silent = try SampleGame(moves: []).write(to: root, day: 4, packet: packet)
  let forfeit = try SampleGame(moves: [], outcome: .black).write(to: root, day: 5, packet: packet)
  let damaged = try sample.write(to: root, day: 6, packet: packet)
  try "broken".write(to: damaged.appendingPathComponent(Recording.moves), atomically: true, encoding: .utf8)
  let mixed = try await Export.write(try [silent, forfeit, damaged, folder].map(only), as: .pgn)
  try expect(mixed.count, 2, "Games exported from a list with one empty and one damaged game")
  try expect(mixed.text.components(separatedBy: "[Event ").count, 3, "Event tags")
  guard mixed.text.contains("\n\n0-1\n\n"), mixed.problems.count == 2,
        mixed.problems[0].contains(silent.lastPathComponent), mixed.problems[1].contains(damaged.lastPathComponent) else {
    throw BoardError(message: "Games left out were not named. \(mixed.problems)")
  }

  for (text, wanted) in [("10+5", "600+5"), ("10 + 5", "600+5"), ("3+0", "180+0"), ("600+5", "600+5"), ("180+2", "180+2"),
                         ("90 min", "5400"), ("5", "300"), ("300", "300"), ("40/90", "40/90"), ("Rapid", "Rapid"),
                         ("0+1", "0+1"), ("99999999999999999999+1", "99999999999999999999+1")] {
    try expect(GameRecord.seconds(text), wanted, "Time control \(text)")
  }

  let slow = try SampleGame(gap: 3_725_500_000_000).write(to: root, day: 10, packet: packet)
  let hours = try await Export.write([try only(slow)], as: .pgn).text
  guard hours.contains("[%emt 1:02:05.500]") else { throw BoardError(message: "An hour between moves was exported as\n\(hours)") }
  var first = faulty
  first.moves[0] = ("e4", "e2e5")
  let unread = try sample.write(to: root, day: 11, packet: packet)
  try "broken".write(to: unread.appendingPathComponent("game.csv"), atomically: true, encoding: .utf8)
  let named = try await Export.write([try only(try first.write(to: root, day: 12, packet: packet)), try only(unread)], as: .pgn)
  guard named.count == 0, named.problems[0].contains("1. e4 is illegal"), named.problems[1].contains("game.csv") else {
    throw BoardError(message: "Games left out were explained as \(named.problems)")
  }

  var long = SampleGame()
  long.moves = (0..<40).flatMap { _ in [("Nf3", "g1f3"), ("Nf6", "g8f6"), ("Ng1", "f3g1"), ("Ng8", "f6g8")] }
  let lines = try await Export.write([try only(try long.write(to: root, day: 7, packet: packet))], as: .pgn).text.split(separator: "\n")
  guard lines.allSatisfy({ $0.count < 80 }), lines.contains(where: { $0.contains("80... Ng8") }),
        !lines.contains(where: { $0.hasSuffix("[%emt") }) else {
    throw BoardError(message: "Long lines or split commands in a game of 160 half moves")
  }

  var backwards = SampleGame()
  backwards.gap = UInt64(bitPattern: -1000)
  let reversed = try await Export.write([try only(try backwards.write(to: root, day: 8, packet: packet))], as: .pgn).text
  guard !reversed.contains("emt"), reversed.contains("2... Nc6") || reversed.contains("2. Nf3 Nc6") else {
    throw BoardError(message: "Times that run backwards were exported as\n\(reversed)")
  }
  try await withDefaults { try await exportFromGames(root, [folder, forfeit, silent], $0) }
  print("PGN tags, times, unfinished, damaged and long games passed")
}

@MainActor
func exportFromGames(_ root: URL, _ folders: [URL], _ defaults: UserDefaults) async throws {
  let monitor = try openMonitor(root, defaults)
  monitor.screen = .games
  let file = root.appendingPathComponent("chosen.pgn")
  func export() async throws -> [String] {
    monitor.export(as: .pgn, to: file)
    precondition(monitor.exporting != nil)
    await monitor.exporting?.value
    precondition(monitor.exporting == nil)
    return try String(contentsOf: file, encoding: .utf8).split(separator: "\n").filter { $0.hasPrefix("[Recording ") }.map(String.init)
  }
  let all = try await export()
  precondition(all.count > 5 && all == all.sorted())
  monitor.selection = Set(folders)
  try expect(monitor.chosenLabel, "3 selected games", "The number of selected games")
  let some = try await export()
  try expect(some, folders.prefix(2).map { "[Recording \"\($0.lastPathComponent)\"]" }, "Selected games from oldest to newest")
  try expect(monitor.report, "Exported 2 games to chosen.pgn", "The report of an export")
  guard monitor.gamesProblem?.contains(folders[2].lastPathComponent) == true else { throw BoardError(message: "A game left out was not named") }
  monitor.review = monitor.games.first { $0.folder == folders[1] }
  let one = try await export()
  precondition(one.count == 1 && one[0].contains(folders[1].lastPathComponent))
  monitor.review = nil
  monitor.export(as: .pgn, to: root.appendingPathComponent("missing/games.pgn"))
  monitor.goBack()
  await monitor.exporting?.value
  precondition(monitor.report == nil && monitor.gamesProblem?.contains("Could not export") == true)
  monitor.connect(nil, board: BoardPort(path: "/dev/none", product: "None", serial: nil, vendor: 0, model: 0))
  guard monitor.notices.isEmpty, monitor.report == nil else { throw BoardError(message: "An export message stayed during a recording") }
  try await waitUntil("The connection did not end") { monitor.task == nil }
  func named() -> Bool { monitor.notices.contains { $0.contains("Could not export") } }
  monitor.screen = .games
  guard named() else { throw BoardError(message: "Games does not name an export that failed before a recording") }
  monitor.goBack()
  monitor.screen = .games
  guard !named() else { throw BoardError(message: "A message already seen in Games came back") }
  monitor.goBack()
  let away = root.deletingLastPathComponent().appendingPathComponent("away \(UUID().uuidString)")
  try FileManager.default.moveItem(at: root, to: away)
  monitor.refresh()
  precondition(monitor.games.isEmpty && monitor.selection.isEmpty)
  try FileManager.default.moveItem(at: away, to: root)
}
