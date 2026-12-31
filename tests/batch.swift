import Foundation

@MainActor
func batchTests(_ packet: Packet, _ defaults: UserDefaults) async throws {
  let root = trialFolder()
  func engine(_ name: String, depth: Int = 5, before: String = ":") throws -> URL {
    try fakeEngine("""
      \(before); echo "info depth \(depth) score cp $(echo "$fen" | cksum | cut -c1-3)"; echo 'bestmove e2e4'
      """, greeting: "echo 'id name \(name)'; echo uciok", in: root)
  }
  let openings = [("e4", "e2e4"), ("d4", "d2d4"), ("c4", "c2c4"), ("Nf3", "g1f3"), ("g3", "g2g3"), ("b3", "b2b3")]
  let folders = try (1...8).map { day in
    let moves = day == 7 ? [] : [openings[day % 6], ("e5", "e7e5")]
    return try SampleGame(moves: moves, pairing: Pairing(white: 1, black: 2, game: day)).write(to: root, day: day, packet: packet)
  }
  let failing = 1
  func file(_ day: Int) -> URL { folders[day - 1].appendingPathComponent(Recording.moves) }
  func text(_ day: Int) throws -> String { try String(contentsOf: file(day), encoding: .utf8) }
  func depths(_ day: Int) throws -> [Int?] { try Turn.read(in: folders[day - 1]).map { $0.evaluation?.depth } }
  let damaged = try text(8).replacingOccurrences(of: "\n1,", with: "\n9,")
  try damaged.write(to: file(8), atomically: true, encoding: .utf8)
  let monitor = try openMonitor(root, defaults)
  monitor.engine.program = try engine("Fake")
  monitor.engine.depth = 5
  monitor.screen = .games
  func analysed() -> Set<Int> { Set(monitor.games.filter(\.analysed).map { $0.pairing!.game }) }
  func analyseSecond() async throws {
    monitor.selection = [folders[1]]
    monitor.analyse()
    try await waitUntil("The analysis did not end") { !monitor.analysis.running }
  }

  try await analyseSecond()
  try expect(monitor.report, "Analysis saved", "The report of one game")
  try expect(analysed(), [2], "Only the selected game is analysed")
  let edited = try text(2).replacingOccurrences(of: "1,c4,c2c4", with: "1,a3,a2a3")
  try expect(edited == text(2), false, "The edited move is missing")
  try edited.write(to: file(2), atomically: true, encoding: .utf8)
  try await analyseSecond()
  try expect(monitor.report, "Analysis saved", "The report of a game analysed again")
  try (text(2) + "3,Nf3,g1f3,2026-12-02T10:00:09.000+01:00,1796202009000,9000000000\n").write(to: file(2), atomically: true, encoding: .utf8)
  try expect(try depths(2), [5, 5, nil], "A move added by hand to an analysed game")
  try (text(2).split(separator: "\n").dropLast().joined(separator: "\n") + "\n").write(to: file(2), atomically: false, encoding: .utf8)
  let once = try FileManager.default.attributesOfItem(atPath: file(2).path)[.systemFileNumber] as? Int

  monitor.engine.program = try engine("Fake", before: "case \"$fen\" in *3P4*) exit 3;; esac; sleep 0.05")
  monitor.selection = []
  monitor.analyse()
  var shown = [String]()
  while monitor.analysis.running {
    if let status = monitor.analysis.status, status != shown.last { shown.append(status) }
    await Task.yield()
  }
  try expect(monitor.report, "Games: 4 analysed, 1 already analysed by Fake at depth 5, 1 without moves", "The report of a batch")
  try expect(analysed(), [2, 3, 4, 5, 6], "The games marked as analysed")
  for day in [failing, 8] {
    guard monitor.gamesProblem?.contains(folders[day - 1].lastPathComponent) == true else {
      throw BoardError(message: "Game \(day) was not named. \(monitor.gamesProblem ?? "")")
    }
  }
  try expect(try text(8), damaged, "A damaged game stays as it is")
  precondition(monitor.games.first { $0.folder == folders[7] }!.issue?.contains(Recording.moves) == true)
  try expect(try FileManager.default.attributesOfItem(atPath: file(2).path)[.systemFileNumber] as? Int, once, "A repeated game is not written again")
  var different = Set<[Int?]>()
  for day in 2...6 {
    let game = monitor.games.first { $0.folder == folders[day - 1] }!
    let direct = try await Engine.analyse(GameRecord(game, rules: Game()).fens, depth: 5, with: monitor.engine.program!).scores.map(\.cp)
    try expect(try Turn.read(in: game.folder).map { $0.evaluation?.cp }, Array(direct.dropFirst()), "The evaluations of game \(day)")
    different.insert(direct)
  }
  try expect(different.count, 5, "Games with evaluations of their own")
  let progress = shown.compactMap { $0.wholeMatch(of: /Analysing 5 games, (\d) finished, (\d+)%/) }.map { [Int($0.1)!, Int($0.2)!] }
  guard shown.contains("Reading game 8 of 8"), progress.count > 3, progress.map({ $0[0] }).max()! >= 3, progress.allSatisfy({ $0[1] <= 100 }),
        zip(progress, progress.dropFirst()).allSatisfy({ $0[0] <= $1[0] && $0[1] <= $1[1] }) else {
    throw BoardError(message: "The progress was \(shown)")
  }

  monitor.engine.program = try engine("Other")
  try await analyseSecond()
  try expect(try Turn.read(in: folders[1])[0].evaluation?.engine, "Other", "Another engine analyses the game again")

  let log = root.appendingPathComponent("runs.txt")
  monitor.engine.program = try engine("Fake", depth: 6, before: "echo go >> '\(log.path)'; if [ $(grep -c go '\(log.path)') -gt 3 ]; then sleep 20; fi")
  monitor.engine.depth = 6
  let before = try (2...6).map(text)
  var saved = [URL]()
  monitor.analysis.start(monitor.games.filter { (2...6).contains($0.pairing!.game) }, with: monitor.engine.program!, depth: 6, workers: 1) {
    saved.append($0)
  } finished: { _ in preconditionFailure("A stopped batch finished") }
  try await waitUntil("The first game was not saved") { saved.count == 1 }
  monitor.analyse()
  precondition(monitor.report?.hasSuffix("Analysis stopped, 1 game saved") == true)
  await monitor.analysis.ending?.value
  try expect(try engines(in: root), 0, "Engines after stopping a batch")
  let changed = try (2...6).filter { try text($0) != before[$0 - 2] }
  try expect(changed.map { folders[$0 - 1] }, saved, "Only the finished game was written")
  try expect(try depths(changed[0]), [6, 6], "A deeper analysis replaces the evaluations")

  monitor.engine.program = try engine("Fake", before: "case \"$fen\" in *3P4*) exit 3;; *' w KQkq - 0 1') ;; *) sleep 20;; esac")
  let connect = { monitor.connect(nil, board: BoardPort(path: "/dev/none", product: "None", serial: nil, vendor: 0, model: 0)) }
  func named() -> Bool { monitor.notices.contains { $0.contains(folders[failing - 1].lastPathComponent) } }
  for (rule, screen, stop) in [("pressing Analyse again", Monitor.Screen.games, monitor.analyse), ("connecting a board", .board, connect)] {
    monitor.screen = .games
    monitor.selection = [folders[failing - 1], folders[2]]
    monitor.analyse()
    try await waitUntil("The failing game was not finished") { monitor.analysis.status?.contains("1 finished") == true }
    monitor.screen = screen
    stop()
    try await waitUntil("The connection did not end") { monitor.task == nil }
    try expect(monitor.report, "Analysis stopped, 0 games saved", "The report after \(rule)")
    if screen == .board {
      precondition(!named())
      monitor.prepare()
      connect()
      try await waitUntil("The second connection did not end") { monitor.task == nil }
    }
    monitor.screen = .games
    monitor.open(root.appendingPathComponent("missing"))
    guard named(), monitor.notices.contains(where: { $0.contains("missing") }) else {
      throw BoardError(message: "Games shows only \(monitor.notices) after \(rule)")
    }
  }
  var one: Analysis.Batch?
  let pair = [failing, 3].map { day in monitor.games.first { $0.folder == folders[day - 1] }! }
  monitor.analysis.start(pair, with: try engine("Fake", depth: 7, before: "case \"$fen\" in *3P4*) exit 3;; esac"), depth: 7, workers: 1) { _ in
  } finished: { one = $0 }
  try await waitUntil("The analysis after a failed game did not end") { one != nil }
  precondition(one!.saved == 1 && one!.problems.count == 1)
  try expect(try depths(3), [7, 7], "One engine goes on after a failed game")

  monitor.selection = []
  monitor.analyse()
  while monitor.analysis.status != "Reading game 3 of 8" {
    guard monitor.analysis.running else { throw BoardError(message: "The analysis never read the third game") }
    await Task.yield()
  }
  monitor.analyse()
  precondition(!monitor.analysis.running && monitor.analysis.status == nil && monitor.report == "Analysis stopped, 0 games saved")

  let many = trialFolder()
  let count = Analysis.workers + 3
  for day in 1...count { _ = try SampleGame(moves: [openings[0]]).write(to: many, day: day, packet: packet) }
  var most = 0
  var left = try RecordedGame.list(in: many)
  let deleted = left.last!.folder
  for workers in [2, Analysis.workers] {
    var result: Analysis.Batch?
    monitor.analysis.start(left, with: try engine("Fake \(workers)", before: "sleep 0.1"), depth: 5, workers: workers) { _ in
      if FileManager.default.fileExists(atPath: deleted.path) { try! FileManager.default.removeItem(at: deleted) }
    } finished: { result = $0 }
    most = 0
    while monitor.analysis.running {
      most = max(most, try engines(in: root))
      try await Task.sleep(for: .milliseconds(5))
    }
    guard most <= workers, most > 1 || workers == 1 else { throw BoardError(message: "\(most) engines ran at once. \(workers) were allowed") }
    if workers == 2 {
      try expect(result?.saved, count - 1, "Games saved when one is deleted meanwhile")
      precondition(result?.problems.count == 1 && result?.problems[0].contains(deleted.lastPathComponent) == true)
      precondition(!FileManager.default.fileExists(atPath: deleted.path))
      left.removeLast()
    }
  }
  print("Batch analysis, skipped, failed, damaged and deleted games, progress and stopping passed")
}
