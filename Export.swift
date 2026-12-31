import Foundation

struct GameRecord {
  static let start = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
  let game: RecordedGame
  let recorded: [Turn]
  let turns: [Turn]
  let positions: [Position]
  let comment: String?

  var fens: [String] { [Self.start] + positions.map(\.fen) }

  @MainActor init(_ game: RecordedGame, rules: Game) throws {
    self.game = game
    let file = game.folder.appendingPathComponent(Recording.moves)
    let expected = game.hasMoves || !game.opening.isEmpty || FileManager.default.fileExists(atPath: file.path)
    recorded = expected ? try Turn.read(in: game.folder) : []
    positions = try rules.replay(recorded)
    turns = Array(recorded.prefix(positions.count))
    comment = Turn.fault(in: recorded, after: positions.count) ?? (game.unresolved ? RecordedGame.pending : nil)
  }

  private var control: String? { game.tags[.timeControl].map(Self.seconds) }

  var tags: [(name: String, value: String)] {
    let details = game.tags
    let round = [details[.round], game.pairing.map { String($0.game) }].compactMap { $0 }.joined(separator: ".")
    let tags = [
      ("Event", details[.event]), ("Site", details[.venue]),
      ("Date", game.day.isEmpty ? "????.??.??" : game.day.replacingOccurrences(of: "-", with: ".")),
      ("Round", round.isEmpty ? nil : round),
      ("White", game.pairing?.codes.white), ("Black", game.pairing?.codes.black),
      ("Result", game.outcome?.rawValue ?? "*"), ("Recording", game.folder.lastPathComponent)
    ].map { (name: $0.0, value: $0.1 ?? "?") }
    let evaluations = turns.compactMap(\.evaluation)
    let extra = [
      ("TimeControl", control),
      ("Annotator", evaluations.first.map { "\($0.engine), depth \(evaluations.map(\.depth).max()!)" })
    ].compactMap { name, value in value.map { (name: name, value: $0) } }
    return tags + extra
  }

  static func seconds(_ control: String) -> String {
    guard let match = control.wholeMatch(of: /\s*(\d+)\s*(min|minutes)?(?:\s*\+\s*(\d+))?\s*/),
          let base = Int(match.1), base > 0, base < 100_000 else { return control }
    let seconds = match.2 != nil || base < 180 ? base * 60 : base
    return "\(seconds)" + (match.3.map { "+\($0)" } ?? "")
  }

  func spent(_ index: Int) -> Double? {
    guard index > 0, turns[index].monotonic >= turns[index - 1].monotonic else { return nil }
    return Double((turns[index].monotonic - turns[index - 1].monotonic + 500_000) / 1_000_000) / 1000
  }

  private func note(_ index: Int) -> [String] {
    var parts = [turns[index].evaluation?.pawns].compactMap { $0.map { "[%eval \($0)]" } }
    if let spent = spent(index) {
      let whole = Int(spent)
      let clock = String(format: "%d:%02d:%06.3f", whole / 3600, whole % 3600 / 60, spent - Double(whole / 60 * 60))
      parts.append("[%emt \(clock)]")
    }
    if index == turns.count - 1, let comment { parts += comment.split(separator: " ").map(String.init) }
    return parts
  }

  var pgn: String {
    var words = [String]()
    func add(_ note: [String]) {
      guard var first = note.first.map({ "{ " + $0 }) else { return }
      if note.count == 1 { first += " }" }
      words.append(first)
      words += note.dropFirst().dropLast()
      if note.count > 1 { words.append(note.last! + " }") }
    }
    if turns.isEmpty, let comment { add(comment.split(separator: " ").map(String.init)) }
    var numbered = true
    for (index, turn) in turns.enumerated() {
      let white = index.isMultiple(of: 2)
      if white || numbered { words.append("\(index / 2 + 1)" + (white ? "." : "...") + " " + turn.san) }
      else { words.append(turn.san) }
      let note = note(index)
      add(note)
      numbered = !note.isEmpty
    }
    words.append(game.outcome?.rawValue ?? "*")
    var lines = [""]
    for word in words {
      if lines[lines.count - 1].count + word.count + 1 > 79 { lines.append(word) }
      else { lines[lines.count - 1] += (lines[lines.count - 1].isEmpty ? "" : " ") + word }
    }
    let header = tags.map { tag in
      let value = tag.value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        .split(whereSeparator: \.isNewline).joined(separator: " ")
      return "[\(tag.name) \"\(value)\"]\n"
    }
    return header.joined() + "\n" + lines.joined(separator: "\n") + "\n\n"
  }
}

enum ExportFormat: String, CaseIterable {
  case pgn, csv

  var name: String { self == .pgn ? "PGN" : "table" }
  var hotkey: Hotkey { self == .pgn ? .export : .table }

  fileprivate var header: String { self == .pgn ? "" : GameRecord.columns.joined(separator: ",") + "\n" }
  fileprivate func text(_ record: GameRecord, number: Int) -> String {
    self == .pgn ? record.pgn : record.rows(number: number)
  }
}

extension String {
  var quoted: String { "\"" + replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
}

extension GameRecord {
  static let columns = [
    "game", "event", "site", "date", "round", "white", "black", "result", "time_control", "recording", "pair_game",
    "ply", "fen", "played", "san", "comment", "time", "spent", "cp_pgn", "mate_pgn", "best", "engine", "depth"
  ]

  func rows(number: Int) -> String {
    let details = game.tags
    let constant = [
      String(number), details[.event], details[.venue], game.day, details[.round],
      game.pairing?.codes.white, game.pairing?.codes.black, game.outcome?.rawValue,
      control, game.folder.lastPathComponent, game.pairing.map { String($0.game) }
    ]
    return fens.enumerated().map { ply, fen in
      let next = ply < turns.count ? turns[ply] : nil
      let evaluation = ply > 0 ? turns[ply - 1].evaluation : nil
      let fields = constant + [
        String(ply), fen, next?.uci, next?.san, ply == max(0, turns.count - 1) ? comment : nil, next?.clock,
        ply < turns.count ? spent(ply).map { String($0) } : nil,
        evaluation?.cp.map(String.init), evaluation?.mate.map(String.init), next?.evaluation?.best,
        evaluation?.engine, evaluation.map { String($0.depth) }
      ]
      return fields.map { field in
        guard let field, field.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return field ?? "" }
        return field.quoted
      }.joined(separator: ",") + "\n"
    }.joined()
  }
}

@MainActor
struct Export {
  private(set) var text = ""
  private(set) var count = 0
  private(set) var problems = [String]()

  static func write(_ games: [RecordedGame], as format: ExportFormat) async throws -> Self {
    let rules = try Game()
    var export = Self(text: format.header)
    for game in games {
      let name = game.folder.lastPathComponent
      do {
        let record = try GameRecord(game, rules: rules)
        if !game.readable {
          export.problems.append("\(name) has a damaged game.csv.")
        } else if record.turns.isEmpty && game.outcome == nil {
          export.problems.append(record.comment.map { "\(name): \($0)" } ?? "\(name) has no moves or result.")
        } else {
          export.count += 1
          export.text += format.text(record, number: export.count)
        }
      } catch {
        export.problems.append("\(name): \(error.localizedDescription)")
      }
      await Task.yield()
    }
    return export
  }
}
