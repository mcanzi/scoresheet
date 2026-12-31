import Foundation

@MainActor
func tableTests(_ packet: Packet) async throws {
  let root = trialFolder()
  func only(_ folder: URL) throws -> RecordedGame { try RecordedGame.list(in: root).first { $0.folder == folder }! }
  let sample = SampleGame(moves: Array(SampleGame.opening.prefix(2)), pairing: Pairing(white: 5, black: 6, game: 10), outcome: .draw,
                          tags: [.event: "Blitz, \"A\"", .venue: "Zürich", .round: "1", .timeControl: "10+5"])
  let first = try sample.write(to: root, day: 1, packet: packet)
  let bare = try SampleGame(moves: [("e4", "e2e4"), ("e5", "e2e4")]).write(to: root, day: 2, packet: packet)
  let silent = try SampleGame(moves: []).write(to: root, day: 3, packet: packet)
  let forfeit = try SampleGame(moves: [], outcome: .white).write(to: root, day: 4, packet: packet)
  let record = try GameRecord(only(first), rules: Game())
  try record.save([Score(cp: 20, mate: nil, depth: 9, best: "d2d4"), Score(cp: 31, mate: nil, depth: 9, best: "c7c5"), Score(cp: nil, mate: -3, depth: 8, best: "g1f3")], by: "Fake")

  let export = try await Export.write([first, bare, silent, forfeit].map(only), as: .csv)
  let lines = export.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
  let e4 = "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1"
  let e5 = "rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2"
  let game = "1,\"Blitz, \"\"A\"\"\",Zürich,2026-12-01,1,P5,P6,1/2-1/2,600+5,\(first.lastPathComponent),10,"
  let test = "2,,,2026-12-02,,,,,,\(bare.lastPathComponent),,"
  try expect(lines, [
    "game,event,site,date,round,white,black,result,time_control,recording,pair_game,ply,fen,played,san,comment,time,spent,cp_pgn,mate_pgn,best,engine,depth",
    game + "0,\(GameRecord.start),e2e4,e4,,15:00:00.000,,,,d2d4,,",
    game + "1,\(e4),e7e5,e5,,15:00:07.218,7.218,31,,c7c5,Fake,9",
    game + "2,\(e5),,,,,,,-3,,Fake,8",
    test + "0,\(GameRecord.start),e2e4,e4,\(try GameRecord(only(bare), rules: Game()).comment!),15:00:00.000,,,,,,",
    test + "1,\(e4),,,,,,,,,,",
    "3,,,2026-12-04,,,,1-0,,\(forfeit.lastPathComponent),,0,\(GameRecord.start),,,,,,,,,,",
    ""
  ], "The table of three games")
  try expect(export.count, 3, "The number of games in the table")
  try expect(export.problems.count, 1, "The games left out of the table")
  precondition(export.problems[0].contains(silent.lastPathComponent))

  let odd = try SampleGame(moves: [], outcome: .black, tags: [.event: "Two\nlines"], warning: RecordedGame.pending).write(to: root, day: 5, packet: packet)
  let single = try await Export.write([only(odd)], as: .csv).text
  guard single.contains("\n1,\"Two\nlines\",,2026-12-05,"), single.contains(",,,\(RecordedGame.pending),") else {
    throw BoardError(message: "A line break or the comment of a game without moves was lost\n\(single)")
  }
  let mate = [("f3", "f2f3"), ("e5", "e7e5"), ("g4", "g2g4"), ("Qh4#", "d8h4")]
  let mated = try SampleGame(moves: mate, outcome: .black).write(to: root, day: 6, packet: packet)
  try GameRecord(only(mated), rules: Game()).save([-1, -1, -1, -1, 0].map { Score(cp: nil, mate: $0, depth: 1, best: "d8h4") }, by: "Fake")
  let final = try await Export.write([only(mated)], as: .csv).text.split(separator: "\n").last!
  precondition(final.hasSuffix(" w KQkq - 1 3,,,,,,,0,,Fake,1"))
  try expect(ExportFormat.allCases.map(\.hotkey.label), ["E", "C"].map { "Shift + Command + " + $0 }, "The shortcuts of PGN and table")

  try await withDefaults { defaults in
    let monitor = try openMonitor(root, defaults)
    monitor.screen = .games
    monitor.selection = [first, bare]
    let file = root.appendingPathComponent("games.csv")
    monitor.export(as: .csv, to: file)
    try await waitUntil("The table was not exported") { monitor.exporting == nil }
    try expect(try String(contentsOf: file, encoding: .utf8), lines.prefix(6).joined(separator: "\n") + "\n", "The exported file, oldest game first")
    try expect(monitor.report, "Exported 2 games to games.csv", "The report of the export")
  }
  print("Table columns, quoting, evaluations by position and games left out passed")
}
