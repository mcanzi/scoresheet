import Foundation
import JavaScriptCore

struct Move {
  let san: String
  let uci: String
  let time: Reading
  let position: [UInt8]
  let fen: String
}

struct Position: Decodable, Equatable {
  let fen: String
  let cells: [UInt8]
}

@MainActor
final class Game {
  enum State: Equatable { case waiting, ready, pending, result(Outcome) }
  private(set) var state = State.waiting
  private(set) var moves = [Move]()
  private var openingLifts = [String: Reading]()
  var firstLift: Reading? {
    if let first = moves.first { return openingLifts[String(first.uci.prefix(2))] }
    return openingLifts.values.min { $0.monotonic < $1.monotonic }
  }
  private var placed = [String: Reading]()
  private let rules: JSValue

  private struct Choice: Decodable {
    let san: String
    let lan: String
    let after: String
    let to: String
  }

  init() throws {
    let path = Bundle.main.resourceURL!.appendingPathComponent("chess.js")
    let source = try String(contentsOf: path, encoding: .utf8)
    guard let context = JSContext(), let rules = context.evaluateScript(source + """

      ;({
        cells(fen) {
          return fen.split(' ')[0].replaceAll('/', '').replace(/[1-8]/g, n => '.'.repeat(Number(n)));
        },
        choice(fen, square, target) {
          const board = new Chess(fen || DEFAULT_POSITION);
          const match = board.moves({square, verbose: true}).find(move => this.cells(move.after) === target);
          return match ? JSON.stringify(match) : '';
        },
        replay(turns, pieces) {
          const board = new Chess();
          const positions = [];
          for (const [san, uci] of turns) {
            let move;
            try { move = board.move({from: uci.slice(0, 2), to: uci.slice(2, 4), promotion: uci.slice(4)}); } catch { break; }
            if (move.lan !== uci || move.san !== san) break;
            positions.push({fen: move.after, cells: Array.from(this.cells(move.after), piece => pieces.indexOf(piece))});
          }
          return JSON.stringify(positions);
        }
      })
      """), context.exception == nil, rules.isObject else {
      throw BoardError(message: "Could not load the chess rules.")
    }
    self.rules = rules
  }

  func replay(_ turns: [Turn]) throws -> [Position] {
    let pairs = turns.map { [$0.san, $0.uci] }
    guard let result = rules.invokeMethod("replay", withArguments: [pairs, Board.pieces]),
          result.isString, let json = result.toString() else {
      throw BoardError(message: "Could not replay the moves.")
    }
    return try JSONDecoder().decode([Position].self, from: Data(json.utf8))
  }

  private func choice(for position: [UInt8], at ply: Int) throws -> Choice? {
    let last = ply == 0 ? nil : moves[ply - 1]
    let before = last?.position ?? Board.initial
    let own: ClosedRange<UInt8> = ply.isMultiple(of: 2) ? 1...6 : 7...12
    var source: Int?
    var destination = false
    for i in position.indices where position[i] != before[i] {
      if own.contains(position[i]) { destination = true }
      if position[i] == 0, own.contains(before[i]), source == nil || Board.isKing(before[i]) {
        source = i
      }
    }
    guard let source, destination else { return nil }
    let cells = position.map { Board.pieces[Int($0)] }.joined()
    let args = [last?.fen ?? "", Board.name(source), cells]
    guard let result = rules.invokeMethod("choice", withArguments: args), result.isString, let json = result.toString() else {
      throw BoardError(message: "Could not read the legal moves.")
    }
    if json.isEmpty { return nil }
    return try JSONDecoder().decode(Choice.self, from: Data(json.utf8))
  }

  @discardableResult
  func update(_ reading: Reading) throws -> Bool {
    guard let position = reading.position else { return false }
    if reading.packet.bytes[0] == 0x86 { placed.removeAll(keepingCapacity: true) }
    let square = reading.packet.square
    if !square.isEmpty, placed[square]?.packet.piece != reading.packet.piece {
      placed[square] = reading.packet.piece == "." ? nil : reading
    }
    if position == Board.initial, moves.count <= 1 {
      openingLifts.removeAll(keepingCapacity: true)
    } else if state != .waiting, moves.count <= 1, !square.isEmpty, moves.first?.uci.hasPrefix(square) != true {
      let original = Board.initial[Int(reading.packet.bytes[3])]
      if original == 1 || original == 3 {
        openingLifts[square] = reading.packet.piece == "." ? openingLifts[square] ?? reading : nil
      }
    }
    if position == (moves.last?.position ?? Board.initial) {
      state = .ready
      return false
    }
    guard state != .waiting else { return false }
    if !moves.isEmpty, let outcome = Outcome(centre: position) {
      state = .result(outcome)
      return false
    }
    var candidate = try choice(for: position, at: moves.count)
    if candidate == nil, !moves.isEmpty {
      if position == (moves.dropLast().last?.position ?? Board.initial) {
        moves.removeLast()
        state = .ready
        return true
      }
      candidate = try choice(for: position, at: moves.count - 1)
      if candidate != nil { moves.removeLast() }
    }
    guard let candidate else {
      state = .pending
      return false
    }
    guard let placement = placed[candidate.to] else {
      throw BoardError(message: "Missing placement on \(candidate.to). Check the raw events.")
    }
    let time = candidate.san.hasPrefix("O-O") ? reading : placement
    if moves.isEmpty {
      openingLifts = openingLifts.filter { candidate.lan.hasPrefix($0.key) }
    }
    moves.append(Move(san: candidate.san, uci: candidate.lan, time: time, position: position, fen: candidate.after))
    state = .ready
    return true
  }
}
