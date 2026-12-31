import Foundation

func fakeEngine(_ search: String, greeting: String = "echo 'id name Fake 2, test'; echo uciok", log: URL? = nil, in root: URL) throws -> URL {
  try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
  let program = root.appendingPathComponent("engine-\(UUID().uuidString)")
  try """
    #!/bin/sh
    while read -r line; do
      \(log.map { "echo \"$line\" >> '\($0.path)'" } ?? ":")
      case "$line" in
        uci) \(greeting);;
        isready) echo readyok;;
        position*) fen="$line";;
        go*) \(search);;
        quit) exit 0;;
      esac
    done
    """.write(to: program, atomically: true, encoding: .utf8)
  try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
  return program
}

func engines(in root: URL) throws -> Int {
  let search = Process(), output = Pipe()
  search.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
  search.arguments = ["-P", String(ProcessInfo.processInfo.processIdentifier), "-f", root.lastPathComponent + "/engine-"]
  search.standardOutput = output
  try search.run()
  let found = output.fileHandleForReading.readDataToEndOfFile()
  search.waitUntilExit()
  return found.count { $0 == 10 }
}

@MainActor
func waitUntil(_ rule: String, _ done: () -> Bool) async throws {
  let deadline = Date.now.addingTimeInterval(10)
  while !done() {
    guard Date.now < deadline else { throw BoardError(message: "Waited ten seconds. \(rule)") }
    try await Task.sleep(for: .milliseconds(20))
  }
}

@MainActor
func analysisTests(_ packet: Packet, _ defaults: UserDefaults) async throws {
  let root = trialFolder()
  let start = GameRecord.start
  let black = start.replacingOccurrences(of: " w ", with: " b ")
  let log = root.appendingPathComponent("commands.txt")
  let steady = try fakeEngine("""
    echo 'info depth 1 score cp 5 pv a2a3'; echo 'info string score of nothing'; echo 'info depth 9 string final score'
    echo 'info depth 7 seldepth 9 multipv 1 score cp 31 nodes 5 pv e2e4 e7e5'; echo 'info depth 8 score cp 400 lowerbound nodes 9'
    case "$fen" in *' w '*) echo 'bestmove e2e4 ponder e7e5';; *) echo 'bestmove e7e5';; esac
    """, log: log, in: root)
  let (name, scores) = try await Engine.analyse([start, black], depth: 8, with: steady)
  try expect(name, "Fake 2 test", "The engine name without the comma that would split a column")
  try expect(scores, [Score(cp: 31, mate: nil, depth: 7, best: "e2e4"), Score(cp: -31, mate: nil, depth: 7, best: "e7e5")],
             "Scores from the side of White, without bounds")
  func search(_ fen: String) -> [String] { ["ucinewgame", "position fen \(fen)", "isready", "go depth 8"] }
  try expect(try String(contentsOf: log, encoding: .utf8).split(separator: "\n").map(String.init),
             ["uci", "setoption name Threads value 1"] + search(start) + search(black), "The commands for two positions")
  for (greeting, name) in [("echo 'id name '; echo uciok", nil), ("echo 'id name A\u{2028}B , C'; echo uciok", "A B C")] {
    let program = try fakeEngine("exit 0", greeting: greeting, in: root)
    try expect(try await Engine.analyse([], depth: 1, with: program).name, name ?? program.lastPathComponent, "A name that fits in one column")
  }
  let mating = try fakeEngine("echo 'info depth 3 score mate -2 pv e2e4'; echo 'bestmove e2e4'", in: root)
  try expect(try await Engine.analyse([start, black], depth: 3, with: mating).scores.map(\.mate), [-2, 2], "Mates from the side of White")

  let broken: [(String, URL)] = [
    ("stopped", try fakeEngine("exit 3", in: root)),
    ("no evaluation", try fakeEngine("echo 'bestmove e2e4'", in: root)),
    ("did not answer", try fakeEngine("exit 3", greeting: "exit 0", in: root)),
    ("did not answer", try fakeEngine("exit 3", greeting: "sleep 30", in: root)),
    ("did not answer", try fakeEngine("exit 3", greeting: "trap '' TERM; while :; do :; done", in: root))
  ]
  for (reason, program) in broken {
    do {
      _ = try await Engine.analyse([start], depth: 1, with: program, patience: 1)
      preconditionFailure("Accepted an engine that \(reason)")
    } catch let error as BoardError {
      guard error.message.contains(reason) else { throw BoardError(message: "Expected \(reason). Found \(error.message)") }
    }
  }
  do {
    _ = try await Engine.analyse([start], depth: 1, with: root.appendingPathComponent("missing"))
    preconditionFailure("Started a missing engine")
  } catch {}

  let sample = SampleGame(pairing: Pairing(white: 5, black: 6, game: 1), outcome: .white)
  let folder = try sample.write(to: root, day: 1, packet: packet)
  let file = folder.appendingPathComponent(Recording.moves)
  func rows() throws -> [String] { try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map(String.init) }
  func recorded(_ rows: [String]) -> [String] { rows.map { $0.split(separator: ",", omittingEmptySubsequences: false).prefix(6).joined(separator: ",") } }
  let original = try rows()
  let monitor = try openMonitor(root, defaults)
  monitor.engine.depth = 8
  monitor.engine.program = steady
  monitor.screen = .games
  precondition(monitor.games.first?.analysed == false)
  func analyse() async throws {
    monitor.analyse()
    precondition(monitor.analysis.running)
    try await waitUntil("The analysis did not end") { !monitor.analysis.running }
  }
  try await analyse()
  try expect(monitor.gamesProblem, nil, "Problems of a complete analysis")
  let analysed = try rows()
  try expect(recorded(analysed), original, "The recorded columns stay as they were")
  try expect(analysed[0], "ply,move,uci,local_time,unix_ms,monotonic_ns,cp,mate,best,engine,depth", "The header with evaluations")
  for (ply, row) in analysed.dropFirst().enumerated() {
    guard row.hasSuffix(ply.isMultiple(of: 2) ? ",-31,,e2e4,Fake 2 test,7" : ",31,,e7e5,Fake 2 test,7") else {
      throw BoardError(message: "Wrong evaluation in \(row)")
    }
  }
  precondition(monitor.games.first?.analysed == true)
  let listed = try RecordedGame.list(in: root)
  precondition(listed.first?.analysed == true && listed.first?.issue == nil)
  let turns = try Turn.read(in: folder)
  try expect(turns[1].evaluation, Evaluation(cp: 31, mate: nil, best: "e7e5", engine: "Fake 2 test", depth: 7), "The saved evaluation")
  let text = try await Export.write(listed, as: .pgn).text.replacingOccurrences(of: "\n", with: " ")
  guard text.contains("[Annotator \"Fake 2 test, depth 7\"]"), text.contains("1. e4 { [%eval -0.31] } 1... e5 { [%eval 0.31] [%emt 0:00:07.218] }") else {
    throw BoardError(message: "Evaluations were exported as\n\(text)")
  }

  monitor.engine.program = mating
  try await analyse()
  try expect(recorded(try rows()), original, "The recorded columns after a second analysis")
  try expect(try rows()[1].hasSuffix(",,2,e2e4,Fake 2 test,3"), true, "A second analysis replaces the first")
  let mates = try await Export.write(listed, as: .pgn).text
  precondition(mates.contains("[%eval #2]"))

  let kept = try rows()
  monitor.engine.program = broken[0].1
  try await analyse()
  guard monitor.gamesProblem?.contains("stopped") == true, try rows() == kept else {
    throw BoardError(message: "A failed analysis changed the file or said nothing. \(monitor.gamesProblem ?? "")")
  }

  monitor.engine.program = try fakeEngine("echo 'info depth 1 score cp 1'; echo 'bestmove (none)'", in: root)
  try await analyse()
  guard monitor.gamesProblem?.contains("cannot be saved") == true, try rows() == kept else {
    throw BoardError(message: "An answer without a best move changed the file. \(monitor.gamesProblem ?? "")")
  }

  let slow = try fakeEngine("sleep 20; echo 'info depth 1 score cp 1'; echo 'bestmove e2e4'", in: root)
  let other = trialFolder()
  try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
  func open(_ folder: URL) throws {
    var settings = monitor.settings
    settings.folder = folder
    try monitor.apply(settings, defaults: defaults)
  }
  var left = 0
  monitor.leave = { left += 1 }
  for (rule, stop) in [
    ("pressing Analyse again", { monitor.analyse() }),
    ("switching folders", { try open(other); try open(root) }),
    ("quitting", { precondition(monitor.applicationShouldTerminate(.shared) == .terminateLater) })
  ] as [(String, () throws -> Void)] {
    monitor.engine.program = slow
    monitor.analyse()
    try await waitUntil("The slow engine did not start") { monitor.analysis.status?.contains("position") == true && (try? engines(in: root)) == 1 }
    try stop()
    precondition(!monitor.analysis.running)
    try await waitUntil("The engine still ran after \(rule)") { (try? engines(in: root)) == 0 }
    try expect(try rows(), kept, "The file after \(rule)")
    precondition(monitor.gamesProblem == nil && monitor.report == nil)
  }
  try await waitUntil("The app did not quit after stopping the analysis") { left == 1 }
  monitor.engine.program = try fakeEngine("while :; do :; done", greeting: "trap '' TERM; echo uciok", in: root)
  for stopped in [false, true] {
    monitor.analyse()
    try await waitUntil("The deaf engine did not start") { monitor.analysis.status?.contains("position") == true }
    if stopped { monitor.analyse() }
    let before = left
    guard monitor.applicationShouldTerminate(.shared) == .terminateLater, left == before else {
      throw BoardError(message: "The app quit while an engine was still running, analysis stopped before \(stopped)")
    }
    try await waitUntil("The app did not quit") { left == before + 1 }
    try expect(try engines(in: root), 0, "Engines that ignore SIGTERM after quitting")
  }
  monitor.engine.program = slow
  monitor.analyse()
  precondition(monitor.analysis.running)
  monitor.connect(nil, board: BoardPort(path: "/dev/none", product: "None", serial: nil, vendor: 0, model: 0))
  precondition(!monitor.analysis.running)
  monitor.analyse()
  guard !monitor.analysis.running else { throw BoardError(message: "The engine ran during a recording") }
  try await waitUntil("The connection did not end") { monitor.task == nil }

  let added = recorded(original)[4].replacingOccurrences(of: "4,Nc6,b8c6", with: "5,Bb5,f1b5") + ",,,,,"
  monitor.engine.program = try fakeEngine("grep -q Bb5 '\(file.path)' || echo '\(added)' >> '\(file.path)'; echo 'info depth 1 score cp 1'; echo 'bestmove e2e4'", in: root)
  monitor.screen = .games
  try await analyse()
  guard monitor.gamesProblem?.contains("changed during") == true, try rows() == kept + [added] else {
    throw BoardError(message: "An analysis overwrote a file that changed meanwhile. \(monitor.gamesProblem ?? "")")
  }
  try (rows().dropLast() + [added.replacingOccurrences(of: "f1b5", with: "f1f8")]).joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
  monitor.engine.program = steady
  try await analyse()
  guard try rows()[4].hasSuffix(",31,,e7e5,Fake 2 test,7"), try rows()[5].hasSuffix(",,,,,"), monitor.gamesProblem == nil else {
    throw BoardError(message: "Wrong rows around a faulty move\n\(try rows().joined(separator: "\n"))")
  }
  for damaged in [",,,e2e4,Fake,3", ",1,2,e2e4,Fake,3", ",x,,e2e4,Fake,3", ",1,,e2e4,Fake,", ",1,,e2e4,Fake"] {
    try ([analysed[0], recorded(analysed)[1] + damaged].joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
    do {
      _ = try Turn.read(in: folder)
      preconditionFailure("Accepted the evaluation \(damaged)")
    } catch is BoardError {}
  }

  monitor.engine.program = root.appendingPathComponent("missing")
  precondition(Engine.program(monitor.engine.program) == nil)
  monitor.analyse()
  guard !monitor.analysis.running, monitor.gamesProblem?.contains("Stockfish") == true else {
    throw BoardError(message: "A missing engine was not reported")
  }
  let stored = EngineSettings(program: steady, depth: 14)
  stored.store(in: defaults)
  precondition(EngineSettings.load(from: defaults) == stored)
  defaults.set(4000, forKey: "engineDepth")
  precondition(EngineSettings.depths.contains(EngineSettings.load(from: defaults).depth))

  if let stockfish = Engine.program(nil) {
    let mate = "6k1/5ppp/8/8/8/8/8/R3K3 w - - 0 1", mated = "R5k1/5ppp/8/8/8/8/8/4K3 b - - 1 1", stalemate = "7k/5Q2/6K1/8/8/8/8/8 b - - 0 1"
    let (name, scores) = try await Engine.analyse([mate, mated, stalemate, start], depth: 8, with: stockfish)
    precondition(name.hasPrefix("Stockfish") && scores[0].mate == 1 && scores[0].best == "a1a8")
    try expect(scores[1], Score(cp: nil, mate: 0, depth: 0, best: ""), "A checkmate")
    try expect(scores[2], Score(cp: 0, mate: nil, depth: 0, best: ""), "A stalemate")
    precondition(scores[3].depth == 8 && abs(scores[3].cp!) < 100)
    print("Engine errors, saved evaluations, cancelling and \(name) passed")
  } else {
    print("Engine errors, saved evaluations and cancelling passed. Stockfish is not installed, so it was not tested.")
  }
}
