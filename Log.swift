import Foundation

struct Reading {
  let date: Date
  let monotonic: UInt64
  let packet: Packet
  let position: [UInt8]?
  static let times = "local_time,unix_ms,monotonic_ns"
  var localTime: String { String(timestamp.prefix { $0 != "," }) }
  let timestamp: String

  init(date: Date, monotonic: UInt64, packet: Packet, position: [UInt8]?) {
    self.date = date
    self.monotonic = monotonic
    self.packet = packet
    self.position = position
    let milliseconds = Int64((date.timeIntervalSince1970 * 1000).rounded())
    let second = Date(timeIntervalSince1970: Double(milliseconds / 1000))
    let stamp = second.formatted(Date.ISO8601FormatStyle(timeZone: .current))
    let local = stamp.prefix(19) + String(format: ".%03d", Int(milliseconds % 1000)) + stamp.dropFirst(19)
    timestamp = "\(local),\(milliseconds),\(monotonic)"
  }

  static func clock(_ stamp: Substring) -> String { String(stamp.dropFirst(11).prefix(12)) }
  var clock: String { Self.clock(timestamp[...]) }
}

struct Recording {
  static let root = directory(for: Bundle.main.bundleURL).resolvingSymlinksInPath()

  static func directory(for app: URL) -> URL {
    let parent = app.deletingLastPathComponent()
    let applications = FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
    let translocated = app.path.contains("/AppTranslocation/")
    let installed = translocated || applications.contains { parent.path == $0.path || parent.path.hasPrefix($0.path + "/") }
    let base = installed ? URL.applicationSupportDirectory.appending(path: "Scoresheet", directoryHint: .isDirectory) : parent
    return base.appendingPathComponent("recordings", isDirectory: true)
  }
  let folder: URL
  private let file: FileHandle
  private let identity: (dev_t, ino_t)

  init(root: URL, start: Reading, pairing: Pairing? = nil, board: String? = nil, tags: [GameTag: String] = [:]) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    folder = root.appendingPathComponent(start.localTime.replacingOccurrences(of: ":", with: ""), isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    if pairing != nil || !tags.isEmpty { try RecordedGame.save(in: folder, pairing: pairing, tags: tags) }
    if let board { try board.write(to: folder.appendingPathComponent(Self.device), atomically: true, encoding: .utf8) }
    let url = folder.appendingPathComponent(Self.events)
    let header = "\(Reading.times),square,piece,message_hex\n"
    try Data(header.utf8).write(to: url, options: .withoutOverwriting)
    file = try FileHandle(forWritingTo: url)
    var created = stat()
    guard fstat(file.fileDescriptor, &created) == 0 else {
      try file.close()
      throw BoardError(message: "Could not identify the new events file.")
    }
    identity = (created.st_dev, created.st_ino)
    try file.seekToEnd()
  }

  func checkFile() throws {
    var saved = stat()
    guard stat(folder.appendingPathComponent(Self.events).path, &saved) == 0,
          (saved.st_dev, saved.st_ino) == identity else {
      throw BoardError(message: "Recording stopped. The events file was moved, replaced or deleted.")
    }
  }

  func append(_ reading: Reading) throws {
    try checkFile()
    let packet = reading.packet
    let raw = packet.bytes.map { String(format: "%02x", $0) }.joined()
    let row = "\(reading.timestamp),\(packet.square),\(packet.piece),\(raw)\n"
    try file.write(contentsOf: Data(row.utf8))
  }

  func save(_ moves: [Move], firstLift: Reading? = nil) throws {
    try checkFile()
    if moves.isEmpty || (moves.count == 1 && firstLift != nil) {
      let start = Reading.times + "\n" + (firstLift.map { $0.timestamp + "\n" } ?? "")
      try start.write(to: folder.appendingPathComponent(Self.start), atomically: true, encoding: .utf8)
    }
    var csv = Self.moveHeader + "\n"
    for (i, move) in moves.enumerated() {
      csv += "\(i+1),\(move.san),\(move.uci),\(move.time.timestamp)\n"
    }
    try csv.write(to: folder.appendingPathComponent(Self.moves), atomically: true, encoding: .utf8)
    let list = moves.map(\.san).joined(separator: " ") + "\n"
    try list.write(to: folder.appendingPathComponent(Self.list), atomically: true, encoding: .utf8)
  }

  func close() throws {
    let result = Result { try checkFile() }
    try file.close()
    try result.get()
  }

  static let moves = "moves.csv"
  static let start = "start.csv"
  static let moveHeader = "ply,move,uci,\(Reading.times)"
  static let events = "events.csv"
  static let list = "moves.txt"
  static let device = "board.txt"
}
