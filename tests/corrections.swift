import Foundation

@MainActor
func correctionTests(_ packet: Packet, _ defaults: UserDefaults) throws {
  let root = trialFolder()
  let sample = SampleGame(pairing: Pairing(white: 5, black: 8, game: 1), outcome: .white, tags: [.event: "Pilot", .round: "2"])
  let folder = try sample.write(to: root, day: 3, packet: packet)
  let older = SampleGame(pairing: Pairing(white: 6, black: 5, game: 3), outcome: .draw)
  _ = try older.write(to: root, day: 1, packet: packet)
  let monitor = try openMonitor(root, defaults)
  monitor.form.players.pairing = Pairing(white: 8, black: 5, game: 2)
  func contents(_ name: String) throws -> String {
    try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
  }
  let recorded = try [Recording.moves, Recording.events].map(contents)
  func game() -> RecordedGame { monitor.games.first { $0.folder == folder }! }

  let first = Correction(game())
  try expect(first.players.pairing, sample.pairing, "The form starts with the saved players")
  try expect(first.outcome, .white, "The form starts with the saved result")
  try expect(first.tags, sample.tags, "The form starts with the saved details")
  monitor.screen = .games
  monitor.review = game()
  first.players.black = "6"
  first.players.number = "4"
  first.outcome = .black
  first.tags[text: .event] = "Blitz, \"B\""
  first.tags[text: .round] = ""
  try monitor.correct(game(), with: first)
  try expect(contents("game.csv"), """
    game,player_white,player_black,result,winner,event,venue,round,time_control
    4,P5,P6,0-1,P6,"Blitz, ""B""\","","",""

    """, "The corrected game.csv")
  try expect(monitor.review?.pairing, first.players.pairing, "Review shows the corrected players")
  try expect(monitor.review?.tags, [.event: "Blitz, \"B\""], "Review shows the corrected details")
  try expect(monitor.form.players.pairing, Pairing(white: 6, black: 5, game: 5), "The next pairing follows a correction")
  try expect(recorded, try [Recording.moves, Recording.events].map(contents), "Recorded files stay as they were")

  monitor.form.players.pairing = Pairing(white: 1, black: 2, game: 7)
  let second = Correction(game())
  second.outcome = nil
  second.tags = [:]
  try monitor.correct(game(), with: second)
  try expect(contents("game.csv"), "game,player_white,player_black,result,winner\n4,P5,P6,,\n", "A result removed")
  try expect(monitor.form.players.pairing, Pairing(white: 1, black: 2, game: 7), "Players typed by hand stay")

  monitor.form.players.pairing = Pairing(white: 5, black: 6, game: 5)
  let third = Correction(game())
  third.players.number = "6"
  try monitor.correct(game(), with: third)
  try expect(monitor.form.players.number, "7", "An automatic number follows the correction")
  monitor.form.players.pairing = Pairing(white: 6, black: 5, game: 9)
  third.players.number = "4"
  try monitor.correct(game(), with: third)
  try expect(monitor.form.players.number, "9", "A number typed by hand stays")
  monitor.form.players.pairing = nil
  try monitor.correct(game(), with: third)
  precondition(monitor.form.players.test)

  let before = try contents("game.csv")
  for (white, black, number) in [("5", "5", "1"), ("5", "", "1"), ("5", "6", "0"), ("x", "6", "1")] {
    let wrong = Correction(game())
    wrong.players.white = white
    wrong.players.black = black
    wrong.players.number = number
    do {
      try monitor.correct(game(), with: wrong)
      preconditionFailure("Saved players \(white) and \(black), game \(number)")
    } catch is BoardError {}
  }
  try expect(contents("game.csv"), before, "Rejected players change nothing")

  let twin = Correction(game())
  precondition(!twin.repeats(game(), in: monitor.games))
  twin.players.pairing = Pairing(white: 5, black: 6, game: 3)
  guard twin.repeats(game(), in: monitor.games) else { throw BoardError(message: "A repeated game number was not noticed") }

  _ = try SampleGame(moves: [], pairing: Pairing(white: 5, black: 6, game: 8)).write(to: root, day: 2, packet: packet)
  monitor.refresh()
  twin.players.number = "8"
  precondition(!twin.repeats(game(), in: monitor.games))

  monitor.review = game()
  try "4;P5;P6;1-0;P5\n".write(to: folder.appendingPathComponent("game.csv"), atomically: true, encoding: .utf8)
  monitor.startCorrection()
  precondition(!monitor.canCorrect && monitor.review?.readable == false)
  guard let opened = monitor.correcting else { throw BoardError(message: "The form did not open") }
  precondition(opened.issue != nil)
  let repair = Correction(opened)
  precondition(repair.players.test && repair.outcome == nil)
  try expect(repair.damaged, "4;P5;P6;1-0;P5\n", "The form shows a damaged file")
  monitor.review = nil
  repair.players.pairing = Pairing(white: 5, black: 6, game: 4)
  repair.outcome = .draw
  func others() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("game-") } }
  var limit = rlimit()
  getrlimit(RLIMIT_FSIZE, &limit)
  var full = rlimit(rlim_cur: 4, rlim_max: limit.rlim_max)
  signal(SIGXFSZ, SIG_IGN)
  setrlimit(RLIMIT_FSIZE, &full)
  repair.save(opened, in: monitor)
  setrlimit(RLIMIT_FSIZE, &limit)
  precondition(repair.problem != nil && monitor.correcting != nil)
  try expect(contents("game.csv"), "4;P5;P6;1-0;P5\n", "The damaged file after a repair on a full disk")
  try expect(try others(), [], "Files left by a repair on a full disk")
  repair.save(opened, in: monitor)
  precondition(game().issue == nil && game().outcome == .draw && monitor.correcting == nil && Correction(game()).damaged == nil)
  try expect(try others().map(contents), ["4;P5;P6;1-0;P5\n"], "The damaged file is kept")
  try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.appendingPathComponent("game.csv").path)
  monitor.refresh()
  for number in [5, 6] {
    repair.players.pairing = Pairing(white: 5, black: 6, game: number)
    try RecordedGame.save(in: folder, pairing: repair.players.pairing, outcome: .draw, keepingDamaged: true)
    monitor.refresh()
    precondition(game().readable && game().pairing?.game == number)
  }
  try expect(try others().count, 3, "Two repairs at once after a file that could not be read")

  let blank = Correction(game())
  blank.players.pairing = nil
  try monitor.correct(game(), with: blank)
  precondition(game().pairing == nil && game().title == "Test game" && game().outcome == .draw)

  monitor.task = Task {}
  do {
    try monitor.correct(game(), with: repair)
    preconditionFailure("Corrected a game during a recording")
  } catch is BoardError {}
  monitor.task = nil

  monitor.recording = try Recording(root: root, start: Reading(date: .now, monotonic: 5, packet: packet, position: nil), pairing: Pairing(white: 7, black: 8, game: 1))
  monitor.pairing = Pairing(white: 7, black: 8, game: 1)
  monitor.refresh()
  let finished = monitor.games.first { $0.folder == monitor.file }!
  let last = Correction(finished)
  last.players.pairing = Pairing(white: 8, black: 7, game: 1)
  try monitor.correct(finished, with: last)
  try expect(monitor.pairing, last.players.pairing, "The finished game on the board shows the correction")
  try monitor.recording?.close()
  monitor.recording = nil

  monitor.selection = Set(monitor.games.map(\.folder))
  precondition(!monitor.canCorrect)
  monitor.selection = [folder]
  monitor.startCorrection()
  precondition(monitor.correcting?.folder == folder)
  let other = trialFolder()
  try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
  var moved = monitor.settings
  moved.folder = other
  try monitor.apply(moved, defaults: defaults)
  precondition(monitor.correcting == nil && monitor.selection.isEmpty)
  moved.folder = root
  try monitor.apply(moved, defaults: defaults)

  let gone = game()
  try FileManager.default.removeItem(at: folder)
  repair.save(gone, in: monitor)
  guard repair.problem != nil else { throw BoardError(message: "A failed correction said nothing") }
  do {
    try monitor.correct(gone, with: repair)
    preconditionFailure("Corrected a missing game")
  } catch {}
  precondition(!FileManager.default.fileExists(atPath: folder.path))
  print("Corrected players, results, details, repaired files and next pairings passed")
}
