import Foundation

struct Evaluation: Equatable {
  static let header = "cp,mate,best,engine,depth"
  static let columns = header.split(separator: ",").count
  static let steepness = 0.00368208
  let cp: Int?
  let mate: Int?
  let best: String
  let engine: String
  let depth: Int

  init(cp: Int?, mate: Int?, best: String, engine: String, depth: Int) {
    self.cp = cp
    self.mate = mate
    self.best = best
    self.engine = engine
    self.depth = depth
  }

  init?(_ fields: [Substring]) {
    guard fields.count == Self.columns, let depth = Int(fields[4]), !fields[2].isEmpty, !fields[3].isEmpty,
          fields[0].isEmpty != fields[1].isEmpty, Int(fields[0]) != nil || Int(fields[1]) != nil else { return nil }
    self.init(cp: Int(fields[0]), mate: Int(fields[1]), best: String(fields[2]), engine: String(fields[3]), depth: depth)
  }

  var row: String {
    [cp.map(String.init) ?? "", mate.map(String.init) ?? "", best, engine, String(depth)].joined(separator: ",")
  }

  var pawns: String? {
    if let mate { return mate == 0 ? nil : "#\(mate)" }
    return cp.map { String(format: "%.2f", Double($0) / 100) }
  }

  var label: String {
    if let mate { return mate == 0 ? "Mate" : (mate > 0 ? "+M" : "-M") + "\(abs(mate))" }
    return ((cp ?? 0) > 0 ? "+" : "") + (pawns ?? "")
  }

  var spoken: String {
    guard let mate else { return label }
    return mate == 0 ? "Checkmate" : "\(mate > 0 ? "White" : "Black") mates in \(abs(mate))"
  }

  func share(after ply: Int) -> Double {
    if let mate { return mate > 0 || (mate == 0 && ply.isMultiple(of: 2)) ? 1 : 0 }
    return 1 / (1 + exp(-Self.steepness * Double(cp ?? 0)))
  }
}

extension GameRecord {
  func analysed(by engine: String, depth: Int) -> Bool {
    let evaluations = turns.compactMap(\.evaluation)
    return evaluations.count == turns.count && evaluations.allSatisfy { $0.engine == engine } && evaluations.map(\.depth).max() == depth
  }

  func save(_ scores: [Score], by engine: String) throws {
    let file = game.folder.appendingPathComponent(Recording.moves)
    let current = try String(contentsOf: file, encoding: .utf8)
    guard try Turn.parse(current).map(\.uci) == recorded.map(\.uci) else {
      throw BoardError(message: "\(Recording.moves) changed during the analysis.")
    }
    let evaluations = recorded.indices.map { index -> Evaluation? in
      guard index < turns.count else { return nil }
      let score = scores[index + 1]
      return Evaluation(cp: score.cp, mate: score.mate, best: scores[index].best, engine: engine, depth: score.depth)
    }
    var text = "\(Recording.moveHeader),\(Evaluation.header)\n"
    for (row, evaluation) in zip(current.split(whereSeparator: \.isNewline).dropFirst(), evaluations) {
      let recorded = row.split(separator: ",", omittingEmptySubsequences: false).prefix(Turn.columns).joined(separator: ",")
      text += "\(recorded),\(evaluation?.row ?? String(repeating: ",", count: Evaluation.columns - 1))\n"
    }
    guard let written = try? Turn.parse(text), written.map(\.evaluation) == evaluations else {
      throw BoardError(message: "\(engine) gave an answer that cannot be saved.")
    }
    try text.write(to: file, atomically: true, encoding: .utf8)
  }
}

@MainActor
final class Analysis: ObservableObject {
  static let workers = max(1, ProcessInfo.processInfo.activeProcessorCount / 2)

  struct Batch {
    fileprivate(set) var saved = 0
    fileprivate(set) var problems = [String]()
    fileprivate var stopped = false
    fileprivate let requested: Int
    fileprivate let depth: Int
    fileprivate var engine = ""
    fileprivate var waiting = [GameRecord]()
    fileprivate var games = 0
    fileprivate var positions = 0
    fileprivate var evaluated = 0
    fileprivate var current = [URL: Int]()
    fileprivate var repeated = 0
    fileprivate var empty = 0

    fileprivate var status: String {
      let done = evaluated + current.values.reduce(0, +)
      if games == 1 { return "Analysing position \(min(done + 1, positions)) of \(positions)" }
      return "Analysing \(games) games, \(games - waiting.count - current.count) finished, \(100 * done / positions)%"
    }

    var report: String? {
      if stopped { return requested == 1 ? nil : "Analysis stopped, \(saved) game\(saved == 1 ? "" : "s") saved" }
      if requested == 1 { return saved == 1 ? "Analysis saved" : nil }
      let parts = [(saved, "analysed"), (repeated, "already analysed by \(engine) at depth \(depth)"), (empty, "without moves")]
        .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }
      return parts.isEmpty ? nil : "Games: " + parts.joined(separator: ", ")
    }
  }

  @Published private(set) var status: String?
  @Published private(set) var completed: URL?
  private var batch = Batch(requested: 0, depth: 0)
  private var task: Task<Void, Never>?
  private(set) var ending: Task<Void, Never>?
  private var activity: NSObjectProtocol?
  private var run = 0
  var running: Bool { task != nil }

  func start(_ games: [RecordedGame], with program: URL, depth: Int,
             workers: Int = Analysis.workers,
             saved: @escaping @MainActor (URL) -> Void, finished: @escaping @MainActor (Batch) -> Void) {
    guard task == nil else { return }
    batch = Batch(requested: games.count, depth: depth)
    status = "Starting the analysis…"
    activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Analysing chess games")
    let run = run
    task = Task {
      do {
        try await prepare(games, with: program, run)
      } catch {
        if run == self.run { batch.problems.append(error.localizedDescription) }
      }
      guard run == self.run else { return }
      await withTaskGroup(of: Void.self) { group in
        for _ in 0..<min(workers, batch.games) {
          group.addTask { await self.work(with: program, run, saved) }
        }
      }
      guard run == self.run else { return }
      stop()
      finished(batch)
    }
  }

  private func prepare(_ games: [RecordedGame], with program: URL, _ run: Int) async throws {
    let engine = try await Engine.analyse([], depth: batch.depth, with: program).name
    let rules = try Game()
    for (index, game) in games.enumerated() {
      guard run == self.run else { return }
      batch.engine = engine
      if games.count > 1 { status = "Reading game \(index + 1) of \(games.count)" }
      do {
        let record = try GameRecord(game, rules: rules)
        if record.recorded.isEmpty {
          batch.empty += 1
        } else if record.turns.isEmpty {
          batch.problems.append("\(game.folder.lastPathComponent): \(record.comment!)")
        } else if games.count > 1, record.analysed(by: engine, depth: batch.depth) {
          batch.repeated += 1
        } else {
          batch.waiting.append(record)
          batch.games += 1
          batch.positions += record.turns.count + 1
        }
      } catch {
        batch.problems.append("\(game.folder.lastPathComponent): \(error.localizedDescription)")
      }
      await Task.yield()
    }
  }

  private func work(with program: URL, _ run: Int, _ saved: @MainActor (URL) -> Void) async {
    while run == self.run, !batch.waiting.isEmpty {
      let record = batch.waiting.removeFirst()
      let folder = record.game.folder
      let fens = record.fens
      batch.current[folder] = 0
      status = batch.status
      do {
        let (name, scores) = try await Engine.analyse(fens, depth: batch.depth, with: program) { index in
          Task { @MainActor in self.show(index, of: folder, run) }
        }
        guard run == self.run else { return }
        try record.save(scores, by: name)
        batch.saved += 1
        completed = folder
        saved(folder)
      } catch {
        guard run == self.run else { return }
        batch.problems.append("\(folder.lastPathComponent): \(error.localizedDescription)")
      }
      batch.current[folder] = nil
      batch.evaluated += fens.count
      status = batch.status
    }
  }

  private func show(_ index: Int, of folder: URL, _ run: Int) {
    guard run == self.run, let seen = batch.current[folder], index > seen else { return }
    batch.current[folder] = index
    if status != batch.status { status = batch.status }
  }

  func stop() {
    run += 1
    if let task {
      task.cancel()
      ending = Task { [ending] in
        await ending?.value
        await task.value
      }
    }
    task = nil
    status = nil
    activity.map(ProcessInfo.processInfo.endActivity)
    activity = nil
  }

  func interrupt() -> Batch {
    stop()
    batch.stopped = true
    return batch
  }
}
