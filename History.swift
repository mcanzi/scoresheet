import Foundation
import TabularData

enum Outcome: String, CaseIterable {
  case white = "1-0", black = "0-1", draw = "1/2-1/2"

  init?(centre position: [UInt8]) {
    let kings = position.indices.filter { Board.isKing(position[$0]) }
    guard kings.count == 2, position[kings[0]] != position[kings[1]] else { return nil }
    guard kings.allSatisfy({ (3...4).contains($0 / 8) && (3...4).contains($0 % 8) }) else { return nil }
    let light = kings.filter(Board.isLight).count
    self = light == 2 ? .white : light == 0 ? .black : .draw
  }

  var label: String {
    switch self {
    case .white: "White won"
    case .black: "Black won"
    case .draw: "Draw"
    }
  }
}

struct Pairing: Equatable {
  let white: Int
  let black: Int
  let game: Int

  init?(white: Int, black: Int, game: Int) {
    guard white > 0, black > 0, white != black, game > 0, game < Int.max else { return nil }
    self.white = white
    self.black = black
    self.game = game
  }

  func between(_ one: Int, _ other: Int) -> Bool { (white, black) == (one, other) || (white, black) == (other, one) }

  var following: Self? { Self(white: black, black: white, game: game + 1) }

  static func next(white: Int, black: Int, in history: [RecordedGame]) -> Int {
    for entry in history {
      guard let pair = entry.played else { continue }
      if pair.between(white, black) { return pair.game + 1 }
    }
    return 1
  }

  var codes: (white: String, black: String) { ("P\(white)", "P\(black)") }
  var label: String { "Game \(game)    White \(codes.white)    Black \(codes.black)" }

  func winner(_ outcome: Outcome) -> String {
    switch outcome {
    case .white: codes.white
    case .black: codes.black
    case .draw: "draw"
    }
  }
}

struct RecordedGame: Identifiable {
  let folder: URL
  var id: URL { folder }
  let start: String
  private let milliseconds: Int64
  let opening: String
  let pairing: Pairing?
  let tags: [GameTag: String]
  let board: String?
  let hasVideo: Bool
  let hasMoves: Bool
  var analysed: Bool
  let outcome: Outcome?
  let issue: String?
  let readable: Bool

  var day: String { String(start.prefix(10)) }
  var time: String { String(start.dropFirst(11).prefix(8)) }
  var result: String { outcome?.label ?? "No result" }
  var untitled: String { readable ? "Test game" : "Unknown players" }
  var title: String { pairing?.label ?? (start.isEmpty ? folder.lastPathComponent : untitled) }
  var reviewable: Bool { hasVideo || hasMoves }
  var unresolved: Bool { issue?.contains(Self.pending) == true }
  var played: Pairing? { opening.isEmpty && outcome == nil ? nil : pairing }

  private static let info = "game.csv"
  private static let alert = "warning.txt"
  static let pending = "Stopped with an unresolved position. Check the last move."
  private static let columns = ["game", "player_white", "player_black", "result", "winner"]
  private static let extended = columns + GameTag.allCases.map(\.rawValue)
  private static let types = Dictionary(uniqueKeysWithValues: extended.map { ($0, CSVType.string) })

  static func save(in folder: URL, pairing: Pairing?, outcome: Outcome? = nil, tags: [GameTag: String] = [:], keepingDamaged: Bool = false) throws {
    let players = pairing.map { "\($0.game),\($0.codes.white),\($0.codes.black)" } ?? ",,"
    let winner = outcome.flatMap { pairing?.winner($0) } ?? ""
    var row = "\(players),\(outcome?.rawValue ?? ""),\(winner)"
    let header = (tags.isEmpty ? columns : extended).joined(separator: ",")
    if !tags.isEmpty {
      for tag in GameTag.allCases { row += "," + (tags[tag] ?? "").quoted }
    }
    let file = folder.appendingPathComponent(info)
    let text = "\(header)\n\(row)\n"
    guard keepingDamaged else { return try text.write(to: file, atomically: true, encoding: .utf8) }
    let files = FileManager.default
    let repaired = folder.appendingPathComponent("game-repaired.csv")
    let damaged = folder.appendingPathComponent("game-damaged-\(Int(Date().timeIntervalSince1970 * 1000)).csv")
    defer { try? files.removeItem(at: repaired) }
    try text.write(to: repaired, atomically: true, encoding: .utf8)
    try files.moveItem(at: file, to: damaged)
    do {
      try files.moveItem(at: repaired, to: file)
    } catch {
      try files.moveItem(at: damaged, to: file)
      throw error
    }
  }

  var information: String? { try? String(contentsOf: folder.appendingPathComponent(Self.info), encoding: .utf8) }

  static func warn(in folder: URL, warning: String) throws {
    try warning.write(to: folder.appendingPathComponent(alert), atomically: true, encoding: .utf8)
  }

  private static func details(_ url: URL) throws -> (Pairing?, Outcome?, [GameTag: String]) {
    let invalid = BoardError(message: "Check game.csv")
    let table = try DataFrame(contentsOfCSVFile: url, types: types, options: CSVReadingOptions(nilEncodings: [""]))
    let names = table.columns.map(\.name)
    guard table.rows.count == 1, names == columns || names == extended else { throw invalid }
    let cells = table.columns.map { $0[0] as? String ?? "" }
    let result = Outcome(rawValue: cells[3])
    guard cells[3].isEmpty || result != nil else { throw invalid }
    var tags = [GameTag: String]()
    if names == extended { for tag in GameTag.allCases { tags[text: tag] = table[tag.rawValue][0] as? String ?? "" } }
    if cells.prefix(3).allSatisfy(\.isEmpty), cells[4].isEmpty { return (nil, result, tags) }
    guard let game = Int(cells[0]), cells[1].first == "P", cells[2].first == "P",
          let white = Int(cells[1].dropFirst()), let black = Int(cells[2].dropFirst()),
          let pair = Pairing(white: white, black: black, game: game),
          cells[4] == (result.map(pair.winner) ?? "") else { throw invalid }
    return (pair, result, tags)
  }

  static func list(in root: URL) throws -> [Self] {
    let files = FileManager.default
    guard files.fileExists(atPath: root.path) else { return [] }
    let folders = try files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
    return folders.filter(\.hasDirectoryPath).compactMap { folder -> Self? in
      let events = folder.appendingPathComponent(Recording.events)
      let url = folder.appendingPathComponent(info)
      guard folder.lastPathComponent.prefixMatch(of: /\d{4}-\d{2}-\d{2}T\d{6}\.\d{3}/) != nil ||
            files.fileExists(atPath: events.path) || files.fileExists(atPath: url.path) ||
            files.fileExists(atPath: folder.appendingPathComponent(Recording.list).path) else { return nil }
      var milliseconds = Int64.min
      var start = ""
      var opening = ""
      var pairing: Pairing?
      var tags = [GameTag: String]()
      var board: String?
      var hasMoves = false
      var analysed = false
      var outcome: Outcome?
      var readable = true
      var warnings = [String]()
      func beginning(of url: URL) throws -> [Substring] {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        return String(decoding: try file.read(upToCount: 512) ?? Data(), as: UTF8.self).split(whereSeparator: \.isNewline)
      }
      func inspect(_ read: () throws -> Void) {
        do { try read() }
        catch { warnings.append(error.localizedDescription) }
      }
      inspect {
        func readStart(_ url: URL) throws {
          let fields = try beginning(of: url).dropFirst().first?.split(separator: ",", omittingEmptySubsequences: false)
          guard let fields, fields.count >= 3, fields[0].count >= 19, let time = Int64(fields[1]),
                UInt64(fields[2]) != nil else {
            throw BoardError(message: "Missing start time in \(url.lastPathComponent)")
          }
          start = String(fields[0])
          milliseconds = time
        }
        try readStart(events)
        let moves = folder.appendingPathComponent(Recording.list)
        if files.fileExists(atPath: moves.path) {
          let text = try String(contentsOf: moves, encoding: .utf8)
          opening = text.split(whereSeparator: \.isWhitespace).prefix(6).enumerated().map { i, move in
            i.isMultiple(of: 2) ? "\(i / 2 + 1). \(move)" : String(move)
          }.joined(separator: " ")
        }
        let lift = folder.appendingPathComponent(Recording.start)
        if !opening.isEmpty, files.fileExists(atPath: lift.path) { try readStart(lift) }
      }
      inspect {
        guard files.fileExists(atPath: url.path) else { return }
        readable = false
        (pairing, outcome, tags) = try details(url)
        readable = true
      }
      inspect {
        if files.fileExists(atPath: folder.appendingPathComponent(Recording.moves).path) {
          hasMoves = !opening.isEmpty
          let turns = try Turn.read(in: folder)
          hasMoves = hasMoves || !turns.isEmpty
          analysed = turns.contains { $0.evaluation != nil }
        } else if !opening.isEmpty {
          warnings.append("Missing \(Recording.moves).")
        }
      }
      func note(_ name: String) throws -> String? {
        let path = folder.appendingPathComponent(name)
        return files.fileExists(atPath: path.path) ? try String(contentsOf: path, encoding: .utf8) : nil
      }
      inspect { board = try note(Recording.device) }
      inspect { if let warning = try note(alert) { warnings.append(warning) } }
      let issue = warnings.isEmpty ? nil : warnings.joined(separator: " ")
      return Self(folder: folder, start: start, milliseconds: milliseconds, opening: opening,
                  pairing: pairing, tags: tags, board: board, hasVideo: Video.exists(in: folder),
                  hasMoves: hasMoves, analysed: analysed, outcome: outcome, issue: issue, readable: readable)
    }.sorted { $0.milliseconds > $1.milliseconds }
  }
}
