import Foundation

@main
struct Check {
  static func main() async {
    do { try await run() }
    catch {
      print(error.localizedDescription)
      exit(1)
    }
  }

  @MainActor static func run() async throws {
    try releaseTests()
    try await retryTest()
    try await videoTests()
    try portTests()
    let empty = [UInt8](repeating: 0, count: 64)
    let snapshot: [UInt8] = [0x86, 0, 67] + empty
    let place: [UInt8] = [0x8e, 0, 5, 52, 1]
    let lift: [UInt8] = [0x8e, 0, 5, 52, 0]
    let bytes = snapshot + place + place + lift
    for cut in 0...bytes.count {
      var board = Board()
      var frames = try bytes.prefix(cut).compactMap { try board.receive($0) }
      frames += try bytes.dropFirst(cut).compactMap { try board.receive($0) }
      precondition(frames.map(\.bytes) == [snapshot, place, place, lift])
      precondition(frames[1].square == "e2" && frames[1].piece == "P")
      precondition(frames[3].piece == "." && board.position == empty)
    }
    var board = Board()
    let edges: [UInt8] = [0x8e, 0, 5, 0, 8, 0x8e, 0, 5, 63, 6]
    let frames = try (snapshot + edges).compactMap { try board.receive($0) }
    precondition(frames[1].square == "a8" && frames[1].piece == "r")
    try settingsTests(frames[1])
    precondition(frames[2].square == "h1" && frames[2].piece == "Q")
    precondition(board.position?.first == 8 && board.position?.last == 6)
    for broken: [UInt8] in [[0x86,0,2], [0x86,0,4], [0x8e,0,5,64,1], [0x8e,0,5,1,16],
                           [0x86,0,67,255], [0x86,0,67,16] + empty.dropFirst(), [0x8e,0,5,0,0x93]] {
      var decoder = Board()
      do {
        _ = try (snapshot + broken).compactMap { try decoder.receive($0) }
        preconditionFailure("Accepted bad data: \(broken)")
      } catch is BoardError {}
    }
    try await connection(bytes, expect: bytes)
    try await connection(bytes, expect: bytes, problem: "disconnected", unplug: true)
    try await connection(bytes + [4], expect: bytes, problem: "boundary")
    try await connection(bytes + [0x8e, 0], expect: bytes, problem: "Incomplete")
    try await connection(bytes + place.prefix(2), expect: bytes + place, tail: Array(place.dropFirst(2)))
    try await moveTests(frames[1])
    for frame in [CGSize(width: 350, height: 700), CGSize(width: 800, height: 430),
                  CGSize(width: 1400, height: 1400)] {
      let side = Board.displaySide(in: frame)
      precondition(side > 0 && side < min(frame.width, frame.height))
    }
    print("Packet splits, repeated updates, position and bad data passed")
  }
}
