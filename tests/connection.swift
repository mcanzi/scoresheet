import Foundation

func connection(_ input: [UInt8], expect: [UInt8], problem: String? = nil, unplug: Bool = false, tail: [UInt8] = []) async throws {
  var master: Int32 = -1
  var slave: Int32 = -1
  var name = [CChar](repeating: 0, count: 1024)
  precondition(openpty(&master, &slave, &name, nil, nil) == 0)
  defer {
    if master != -1 { close(master) }
    close(slave)
  }
  let port = String(decoding: name.prefix(while: { $0 != 0 }).map(UInt8.init), as: UTF8.self)
  let reader = Task.detached {
    var output = [UInt8]()
    let result = Result {
      try readBoard(port: port) { sample in
        output += sample.packet.bytes
        precondition(sample.date.timeIntervalSinceNow > -1 && sample.monotonic > 0)
      }
    }
    return (output, result)
  }
  func command(_ expected: UInt8) {
    var query = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
    precondition(poll(&query, 1, 2000) == 1, "Command timed out")
    var byte: UInt8 = 0
    precondition(read(master, &byte, 1) == 1 && byte == expected)
  }
  command(0x44)
  command(0x42)
  precondition(write(master, input, input.count) == input.count)
  try await Task.sleep(for: .milliseconds(120))
  if unplug {
    close(master)
    master = -1
  } else if problem != nil {
    try await Task.sleep(for: .milliseconds(1200))
  }
  reader.cancel()
  if !tail.isEmpty {
    try await Task.sleep(for: .milliseconds(110))
    precondition(write(master, tail, tail.count) == tail.count)
  }
  let (actual, result) = await reader.value
  guard actual == expect else { throw BoardError(message: "Lost valid packets before \(problem ?? "stop")") }
  if let problem {
    guard case .failure(let error) = result, error.localizedDescription.contains(problem) else {
      throw BoardError(message: "Missing error for \(problem): \(result)")
    }
  } else {
    try result.get()
  }
  if !unplug { command(0x40) }
}
