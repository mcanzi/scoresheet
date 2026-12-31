import Foundation

struct Turn {
  let san: String
  let uci: String
  let clock: String
  let monotonic: UInt64
  var offset: Int64?
  var beforeVideo = false
  var evaluation: Evaluation?
  static let columns = Recording.moveHeader.split(separator: ",").count

  func label(at index: Int) -> String {
    "\(index / 2 + 1)\(index.isMultiple(of: 2) ? "." : "…") \(san)"
  }

  static func fault(in turns: [Turn], after legal: Int) -> String? {
    guard legal < turns.count else { return nil }
    return "Check \(Recording.moves). \(turns[legal].label(at: legal)) is illegal or its two notations disagree."
  }

  static func read(in folder: URL) throws -> [Turn] {
    try parse(String(contentsOf: folder.appendingPathComponent(Recording.moves), encoding: .utf8))
  }

  static func parse(_ text: String) throws -> [Turn] {
    let rows = text.split(whereSeparator: \.isNewline)
    let invalid = BoardError(message: "Check \(Recording.moves). A move or time is missing or invalid.")
    let analysed = rows.first == "\(Recording.moveHeader),\(Evaluation.header)"
    guard analysed || rows.first == Recording.moveHeader[...] else { throw invalid }
    return try rows.dropFirst().enumerated().map { index, row in
      let fields = row.split(separator: ",", omittingEmptySubsequences: false)
      guard fields.count == columns || (analysed && fields.count == columns + Evaluation.columns), Int(fields[0]) == index + 1, !fields[1].isEmpty,
            fields[3].count >= 23, let timestamp = UInt64(fields[5]) else { throw invalid }
      let extra = Array(fields.dropFirst(columns))
      let evaluation = Evaluation(extra)
      guard evaluation != nil || extra.allSatisfy(\.isEmpty) else { throw invalid }
      return Turn(san: String(fields[1]), uci: String(fields[2]), clock: Reading.clock(fields[3]), monotonic: timestamp,
                  evaluation: evaluation)
    }
  }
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

  static func link(_ turns: inout [Turn], in folder: URL, duration: Double) throws {
    guard !turns.isEmpty else { return }
    let timing = try String(contentsOf: folder.appendingPathComponent(sync), encoding: .utf8)
      .split(whereSeparator: \.isNewline)
    guard timing.count == 2, timing[0] == header, let first = UInt64(timing[1]) else {
      throw BoardError(message: "Check \(sync). The video start time is missing or invalid.")
    }
    for index in turns.indices {
      let timestamp = turns[index].monotonic
      turns[index].beforeVideo = timestamp < first
      let offset = turns[index].beforeVideo ? nil : Int64(exactly: timestamp - first)
      turns[index].offset = offset.flatMap { Double($0) / 1e9 < duration ? $0 : nil }
    }
  }
}
