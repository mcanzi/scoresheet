import Foundation

struct Turn {
  let san: String
  let clock: String
  var offset: Int64?
}

enum Video {
  static let movie = "board.mov"
  private static let sync = "video.csv"
  private static let header = "first_frame_monotonic_ns"

  static func exists(in folder: URL) -> Bool {
    FileManager.default.fileExists(atPath: folder.appendingPathComponent(movie).path)
  }

  static func saveStart(_ time: UInt64, in folder: URL) throws {
    let row = "\(header)\n\(time)\n"
    try row.write(to: folder.appendingPathComponent(sync), atomically: true, encoding: .utf8)
  }

  static func moves(in folder: URL, duration: Double) throws -> [Turn] {
    let url = folder.appendingPathComponent(Recording.moves)
    guard FileManager.default.fileExists(atPath: url.path) else { return [] }
    let timing = try String(contentsOf: folder.appendingPathComponent(sync), encoding: .utf8)
      .split(whereSeparator: \.isNewline)
    guard timing.count == 2, timing[0] == header, let first = UInt64(timing[1]) else {
      throw BoardError(message: "Check \(sync). The video start time is missing or invalid.")
    }
    let rows = try String(contentsOf: url, encoding: .utf8).split(whereSeparator: \.isNewline)
    let invalid = BoardError(message: "Check \(Recording.moves). A move or time is missing or invalid.")
    guard rows.first == Recording.moveHeader[...] else { throw invalid }
    return try rows.dropFirst().enumerated().map { index, row in
      let fields = row.split(separator: ",", omittingEmptySubsequences: false)
      guard fields.count == 6, Int(fields[0]) == index + 1, !fields[1].isEmpty,
            fields[3].count >= 23, let timestamp = UInt64(fields[5]) else { throw invalid }
      let offset = timestamp < first ? nil : Int64(exactly: timestamp - first)
      let playable = offset.flatMap { Double($0) / 1e9 < duration ? $0 : nil }
      return Turn(san: String(fields[1]), clock: Reading.clock(fields[3]), offset: playable)
    }
  }
}
