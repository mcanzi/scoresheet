import SwiftUI

@MainActor
func evaluationTests(_ packet: Packet) async throws {
  func evaluation(_ cp: Int?, _ mate: Int?) -> Evaluation { Evaluation(cp: cp, mate: mate, best: "e2e4", engine: "Fake", depth: 5) }
  let cases: [(Evaluation, Int, Double, String)] = [
    (evaluation(0, nil), 0, 0.5, "0.00"), (evaluation(100, nil), 1, 0.591, "+1.00"), (evaluation(-100, nil), 0, 0.409, "-1.00"),
    (evaluation(-3, nil), 0, 0.497, "-0.03"), (evaluation(nil, 2), 1, 1, "+M2"), (evaluation(nil, -4), 0, 0, "-M4"),
    (evaluation(nil, 0), 0, 1, "Mate"), (evaluation(nil, 0), 1, 0, "Mate")
  ]
  for (value, ply, share, label) in cases {
    try expect((value.share(after: ply) * 1000).rounded() / 1000, share, "The share of White at \(value.row) after ply \(ply)")
    try expect(value.label, label, "The label of \(value.row)")
  }

  try expect([2, -4, 0].map { evaluation(nil, $0).spoken } + [evaluation(-3, nil).spoken],
             ["White mates in 2", "Black mates in 4", "Checkmate", "-0.03"], "Evaluations read aloud")

  for (x, index) in [(-5.0, 0), (0, 0), (9.9, 0), (10, 1), (95, 9), (100, 9), (400, 9)] {
    try expect(EvaluationGraph.index(at: x, width: 100, count: 10), index, "The move under the pointer at \(x)")
  }
  func turns(_ values: [Int?]) -> [Turn] {
    values.enumerated().map { ply, cp in
      Turn(san: "e4", uci: "e2e4", clock: "", monotonic: UInt64(ply), evaluation: cp.map { evaluation($0, nil) })
    }
  }
  func lightShare(_ values: [Int?]) throws -> Double {
    let graph = EvaluationGraph(turns: turns(values), selected: nil, label: { _ in "" }, seek: { _ in }).frame(width: 200, height: 60)
    let image = try snapshot(graph)
    let light = resolved(Palette.board_light, .light)[0]
    var count = 0
    let (rows, columns) = (3..<image.pixelsHigh - 3, 3..<image.pixelsWide - 3)
    for y in rows {
      for x in columns where abs(image.colorAt(x: x, y: y)!.redComponent - light) < 0.02 { count += 1 }
    }
    return Double(count) / Double(rows.count * columns.count)
  }
  let shares = try [[1000, 1000, 1000], [0, 0, 0], [-1000, -1000, -1000], [1000, 1000, nil, nil], [500]].map(lightShare)
  guard shares[0] > 0.9, abs(shares[1] - 0.5) < 0.06, shares[2] < 0.1, abs(shares[3] - 0.5) < 0.08, shares[4] > 0.7 else {
    throw BoardError(message: "The graph gave White the shares \(shares)")
  }

  for scheme in [ColorScheme.dark, .light] {
    func shown(_ view: some View, _ x: Int, _ y: Int) throws -> [Int] {
      let colour = try snapshot(view.environment(\.colorScheme, scheme)).colorAt(x: x, y: y)!
      return [colour.redComponent, colour.greenComponent, colour.blueComponent].map { Int(($0 * 255).rounded()) }
    }
    func parts(_ colour: Color) -> [Int] { resolved(colour, scheme).map { Int(($0 * 255).rounded()) } }
    let bar = EvaluationBar(share: 0.25).frame(width: EvaluationBar.width, height: 100)
    let graph = EvaluationGraph(turns: turns([0, 0]), selected: nil, label: { _ in "" }, seek: { _ in }).frame(width: 200, height: 60)
    let rims = [try shown(bar, 0, 50), try shown(graph, 0, 30), try shown(graph, 100, 0)]
    try expect(rims, Array(repeating: parts(Palette.muted), count: 3), "The rim of the bar and the graph, \(scheme)")
    precondition((rims[0].reduce(0, +) > 380) == (scheme == .dark))
    for (y, colour) in [(20, Palette.board_dark), (60, Palette.board_dark), (90, Palette.board_light)] {
      try expect(try shown(bar, 8, y), parts(colour), "The bar at \(y), \(scheme)")
    }
    let hatched = EvaluationBar(share: nil).frame(width: EvaluationBar.width, height: 100)
    let column = try (10...90).map { try shown(hatched, 8, $0) }
    precondition(column.contains(parts(Palette.vine)) && column.contains(parts(Palette.floor)))
    precondition(!column.contains(parts(Palette.board_light)) && !column.contains(parts(Palette.board_dark)))

    let falling = EvaluationGraph(turns: turns([400, -400]), selected: nil, label: { _ in "" }, seek: { _ in }).frame(width: 200, height: 60)
    for (x, y, colour) in [(10, 7, Palette.board_dark), (10, 20, Palette.board_light), (190, 40, Palette.board_dark), (190, 54, Palette.board_light)] {
      try expect(try shown(falling, x, y), parts(colour), "The graph at \(x), \(y), \(scheme)")
    }
    let marked = EvaluationGraph(turns: turns(Array(repeating: 0, count: 10)), selected: 1, label: { _ in "" }, seek: { _ in }).frame(width: 200, height: 60)
    let gold = try (3..<197).filter { try shown(marked, $0, 10) == parts(Palette.board_last) }
    guard let first = gold.first, let last = gold.last, (30...33).contains(first), (31...34).contains(last) else {
      throw BoardError(message: "The selected move is marked at \(gold)")
    }
    let board = Color.clear.frame(width: 200, height: 200)
    for (share, colours) in [(0.25, [Palette.board_dark, Palette.board_light]), (0.95, [Palette.board_light, Palette.board_light])] {
      let beside = board.evaluationBar(share, visible: true, compact: true)
      try expect([try shown(beside, 218, 30), try shown(beside, 218, 180)], colours.map(parts), "The bar beside the board at \(share)")
    }
    try expect(try snapshot(board.evaluationBar(0.5, visible: false, compact: true)).pixelsWide, 200, "A hidden bar takes no space")
  }

  let root = trialFolder()
  let folder = try SampleGame().write(to: root, day: 1, packet: packet)
  let game = try RecordedGame.list(in: root)[0]
  let playback = Playback()
  await playback.load(game)
  playback.seek(2)
  precondition(!playback.analysed)
  let record = try GameRecord(game, rules: Game())
  try record.save((0...4).map { Score(cp: $0 * 10, mate: nil, depth: 3, best: "a2a3") }, by: "Fake")
  playback.readEvaluations(of: game)
  precondition(playback.analysed && playback.selected == 2 && playback.moveProblem == nil)
  try expect(playback.turns.map { $0.evaluation?.cp }, [10, 20, 30, 40], "Evaluations read after an analysis")
  try "broken".write(to: folder.appendingPathComponent(Recording.moves), atomically: true, encoding: .utf8)
  playback.readEvaluations(of: game)
  precondition(playback.turns.count == 4 && playback.moveProblem != nil)
  try await reviewTests(packet)
  print("Evaluation shares, labels, bar, graph, clicks and reloading passed")
}

@MainActor
final class Stage {
  private let window: NSWindow

  init(_ view: some View, _ size: CGSize) {
    window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -20000, y: -20000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
    window.orderFrontRegardless()
  }

  func drag(_ points: (Double, Double)...) async throws {
    let height = window.contentView!.bounds.height
    let types = [NSEvent.EventType.leftMouseDown] + points.dropFirst().map { _ in .leftMouseDragged } + [.leftMouseUp]
    for (type, point) in zip(types, points + [points.last!]) {
      window.sendEvent(NSEvent.mouseEvent(
        with: type, location: CGPoint(x: point.0, y: height - point.1), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!)
      try await Task.sleep(for: .milliseconds(30))
    }
  }

  func close() {
    window.contentView = nil
    window.close()
  }
}

@MainActor
private func reviewTests(_ packet: Packet) async throws {
  let turns = (0..<4).map { Turn(san: "e4", uci: "e2e4", clock: "", monotonic: UInt64($0), evaluation: nil) }
  var calls = [Int]()
  let graph = Stage(EvaluationGraph(turns: turns, selected: 2, label: { _ in "" }, seek: { calls.append($0) }), CGSize(width: 405, height: 60))
  defer { graph.close() }
  try await graph.drag((250, 30))
  try expect(calls, [2], "A click on the selected move")
  calls = []
  try await graph.drag((50, 30), (60, 30), (150, 30), (160, 30), (350, 30))
  try expect(calls, [0, 1, 3], "Dragging selects each move once")

  let root = trialFolder()
  let engine = try fakeEngine("echo 'info depth 3 score cp 50'; echo 'bestmove e2e4'", in: root)
  _ = try SampleGame().write(to: root, day: 1, packet: packet)
  let empty = try SampleGame(moves: []).write(to: root, day: 2, packet: packet)
  let games = try RecordedGame.list(in: root)
  let game = games.first(where: \.hasMoves)!
  try GameRecord(game, rules: Game()).save((0...4).map { Score(cp: $0, mate: nil, depth: 2, best: "a2a3") }, by: "Fake")
  try await withDefaults { defaults in
    let analysis = Analysis()
    let playback = Playback(), other = Playback()
    let size = CGSize(width: 900, height: 600)
    let stage = Stage(Review(game: game, analysis: analysis, playback: playback).defaultAppStorage(defaults), size)
    let second = Stage(Review(game: games.first { $0.folder == empty }!, analysis: analysis, playback: other).defaultAppStorage(defaults), size)
    defer { stage.close(); second.close() }
    try await waitUntil("Review did not open the game") { playback.analysed }
    try await Task.sleep(for: .milliseconds(100))
    try await stage.drag((333, 522))
    try expect(playback.selected, 2, "A click in the graph of Review")
    let shown = { defaults.object(forKey: "showEvaluations") as? Bool }
    try expect(shown(), nil, "The evaluations are shown at first")
    try await stage.drag((514, 568))
    try expect(shown(), false, "The chart button hides the evaluations and the choice is kept")
    try await stage.drag((80, 522))
    try expect(playback.selected, 2, "A hidden graph takes no clicks")

    var finished = false
    analysis.start([game], with: engine, depth: 3, saved: { _ in }) { _ in finished = true }
    try await waitUntil("The analysis did not finish") { finished && playback.turns[0].evaluation?.depth == 3 }
    try expect(playback.selected, 2, "The selected move after an analysis")
    try expect(other.moveProblem, nil, "Another open game after an analysis")
    let narrow = Playback()
    let compact = Stage(Review(game: game, analysis: analysis, playback: narrow).defaultAppStorage(defaults),
                        CGSize(width: 696, height: 600))
    defer { compact.close() }
    try await waitUntil("The narrow review did not open") { narrow.analysed }
    try await compact.drag((291, 454))
    try expect(shown(), true, "The whole chart button fits beside the moves in the narrowest two column view")
  }
}
