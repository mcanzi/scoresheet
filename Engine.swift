import Foundation
import os

struct EngineSettings: Equatable {
  static let depths = 1...40
  var program: URL?
  var depth = 20

  private static let location = "engineProgram"
  private static let level = "engineDepth"

  static func load(from defaults: UserDefaults = .standard) -> Self {
    var settings = Self(program: defaults.url(forKey: location))
    let depth = defaults.integer(forKey: level)
    if depths.contains(depth) { settings.depth = depth }
    return settings
  }

  func store(in defaults: UserDefaults = .standard) {
    if let program { defaults.set(program, forKey: Self.location) }
    else { defaults.removeObject(forKey: Self.location) }
    defaults.set(depth, forKey: Self.level)
  }
}

struct Score: Equatable {
  let cp: Int?
  let mate: Int?
  let depth: Int
  var best = ""
}

enum Engine {
  private static let places = ["/opt/homebrew/bin/stockfish", "/usr/local/bin/stockfish", "/opt/local/bin/stockfish"]

  static func program(_ chosen: URL?) -> URL? {
    (chosen.map { [$0.path] } ?? places).first(where: FileManager.default.isExecutableFile).map { URL(fileURLWithPath: $0) }
  }

  static func analyse(_ fens: [String], depth: Int, with program: URL, patience: Double = 10,
                      onPosition: @escaping @Sendable (Int) -> Void = { _ in }) async throws -> (name: String, scores: [Score]) {
    let process = Process()
    process.executableURL = program
    process.qualityOfService = .utility
    let cancelled = OSAllocatedUnfairLock(initialState: false)
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global(qos: .utility).async {
          let result = Result {
            let engine = try Conversation(process)
            defer { engine.end() }
            if cancelled.withLock({ $0 }) { throw CancellationError() }
            let name = try engine.greet(patience: patience)
            let scores = try fens.enumerated().map { index, fen in
              onPosition(index)
              return try engine.search(fen, depth: depth)
            }
            return (name: name, scores: scores)
          }
          continuation.resume(with: cancelled.withLock { $0 } ? .failure(CancellationError()) : result)
        }
      }
    } onCancel: {
      cancelled.withLock { $0 = true }
      process.halt()
    }
  }
}

private extension Process {
  func halt() {
    guard isRunning else { return }
    terminate()
    DispatchQueue.global().asyncAfter(deadline: .now() + 2) { [self] in
      if isRunning { kill(processIdentifier, SIGKILL) }
    }
  }
}

private final class Conversation {
  private let process: Process
  private let input = Pipe()
  private let output = Pipe()
  private var unread = Data()
  private var program: String { process.executableURL!.lastPathComponent }

  init(_ process: Process) throws {
    self.process = process
    process.standardInput = input
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    try process.run()
  }

  func end() {
    process.halt()
    process.waitUntilExit()
    try? input.fileHandleForWriting.close()
    try? output.fileHandleForReading.close()
  }

  private func say(_ commands: String...) throws {
    do {
      try input.fileHandleForWriting.write(contentsOf: Data((commands.joined(separator: "\n") + "\n").utf8))
    } catch {
      throw BoardError(message: "\(program) stopped during the analysis.")
    }
  }

  private func hear(until word: String, _ visit: (Substring) -> Void = { _ in }) throws {
    while true {
      while let end = unread.firstIndex(of: 10) {
        let line = String(decoding: unread[..<end], as: UTF8.self)
        unread.removeSubrange(...end)
        let text = line.last == "\r" ? line.dropLast() : line[...]
        visit(text)
        if text.prefix(while: { $0 != " " }) == word { return }
      }
      let more = output.fileHandleForReading.availableData
      guard !more.isEmpty else { throw BoardError(message: "\(program) stopped during the analysis.") }
      unread.append(more)
    }
  }

  func greet(patience: Double) throws -> String {
    let limit = DispatchWorkItem { [process] in process.halt() }
    DispatchQueue.global().asyncAfter(deadline: .now() + patience, execute: limit)
    defer { limit.cancel() }
    var name = program
    do {
      try say("uci")
      try hear(until: "uciok") { line in
        if line.hasPrefix("id name ") { name = String(line.dropFirst(8)) }
      }
    } catch {
      throw BoardError(message: "\(program) did not answer as a chess engine.")
    }
    try say("setoption name Threads value 1")
    name = name.split { $0 == "," || $0.isWhitespace }.joined(separator: " ")
    return name.isEmpty ? program : name
  }

  func search(_ fen: String, depth: Int) throws -> Score {
    try say("ucinewgame", "position fen \(fen)", "isready")
    try hear(until: "readyok")
    try say("go depth \(depth)")
    let sign = fen.split(separator: " ")[1] == "b" ? -1 : 1
    var last: Score?
    var best = ""
    try hear(until: "bestmove") { line in
      let words = line.split(separator: " ")
      func value(_ name: String) -> Int? {
        guard let index = words.firstIndex(of: name[...]), index + 1 < words.count else { return nil }
        return Int(words[index + 1])
      }
      if words.first == "bestmove", words.count > 1, words[1] != "(none)" { best = String(words[1]) }
      guard words.first == "info", let kind = words.drop(while: { $0 != "score" }).dropFirst().first, let depth = value("depth"),
            !words.contains("lowerbound"), !words.contains("upperbound") else { return }
      if kind == "cp", let cp = value("cp") { last = Score(cp: sign * cp, mate: nil, depth: depth) }
      if kind == "mate", let mate = value("mate") { last = Score(cp: nil, mate: sign * mate, depth: depth) }
    }
    guard var score = last else { throw BoardError(message: "\(program) gave no evaluation.") }
    score.best = best
    return score
  }
}
