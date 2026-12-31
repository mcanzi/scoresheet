import Foundation
import IOKit

struct BoardPort: Hashable {
  let path: String
  let product: String
  let serial: String?
  let vendor: Int
  let model: Int
  var entry: UInt64 = 0
  private(set) var sharedSerial = false

  var key: String { "board-\(vendor)-\(model)-\(serial ?? path)" + (sharedSerial ? "-\(path)" : "") }
  var isDGT: Bool {
    (vendor == 0x045b && model == 0x8111) || product.uppercased().split(separator: " ").first == "DGT"
  }

  var name: String {
    get { UserDefaults.standard.string(forKey: key) ?? product }
    nonmutating set {
      let text = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
      UserDefaults.standard.set(text.isEmpty || text == product ? nil : text, forKey: key)
    }
  }

  static func distinguish(_ ports: [Self]) -> [Self] {
    let groups = Dictionary(grouping: ports, by: \.key)
    return ports.map { port in
      var board = port
      board.sharedSerial = groups[port.key]!.count > 1
      return board
    }.sorted { $0.path < $1.path }
  }

  static func suggested(in ports: [Self], previous: Self? = nil) -> Self? {
    if let previous { return ports.contains(previous) ? previous : nil }
    let known = ports.filter(\.isDGT)
    return known.count == 1 ? known[0] : nil
  }

  func confirmed(in ports: [Self]) throws -> String {
    guard ports.contains(self) else {
      throw BoardError(message: "The selected board changed. Refresh the list and choose a board.")
    }
    return path
  }
}

func boardPorts() throws -> [BoardPort] {
  var ports: io_iterator_t = 0
  guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOSerialBSDClient"), &ports) == KERN_SUCCESS else {
    throw BoardError(message: "macOS could not list the serial ports.")
  }
  defer { IOObjectRelease(ports) }
  var matches = [BoardPort]()
  while true {
    let port = IOIteratorNext(ports)
    if port == 0 { break }
    defer { IOObjectRelease(port) }
    func property(_ name: String) -> CFTypeRef? {
      IORegistryEntrySearchCFProperty(port, kIOServicePlane, name as CFString, nil,
        UInt32(kIORegistryIterateRecursively | kIORegistryIterateParents))
    }
    guard let path = property("IOCalloutDevice") as? String,
          let vendor = property("idVendor") as? Int, let model = property("idProduct") as? Int else { continue }
    let product = (property("USB Product Name") as? String) ?? URL(fileURLWithPath: path).lastPathComponent
    let serial = (property("USB Serial Number") as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    var entry: UInt64 = 0
    guard IORegistryEntryGetRegistryEntryID(port, &entry) == KERN_SUCCESS else {
      throw BoardError(message: "The USB devices changed. Refresh the board list.")
    }
    matches.append(BoardPort(path: path, product: product, serial: serial == "" ? nil : serial,
                             vendor: vendor, model: model, entry: entry))
  }
  return BoardPort.distinguish(matches)
}

func monotonicNow() -> UInt64 { clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) }

func readBoard(port: String, onRead: (Reading) throws -> Void) throws {
  let fd = open(port, O_RDWR | O_NOCTTY | O_NONBLOCK)
  func check(_ result: Int32) throws {
    if result < 0 {
      throw BoardError(message: "\(port)  \(String(cString: strerror(errno)))")
    }
  }
  try check(fd)
  defer { close(fd) }
  try check(flock(fd, LOCK_EX | LOCK_NB))
  var options = termios()
  try check(tcgetattr(fd, &options))
  let flags = tcflag_t(CSIZE | PARENB | CSTOPB | CRTSCTS)
  if options.c_iflag != 0 || options.c_lflag != 0 || options.c_oflag != 0 ||
      options.c_cflag & flags != CS8 || cfgetispeed(&options) != B9600 || cfgetospeed(&options) != B9600 {
    cfmakeraw(&options)
    options.c_cflag = tcflag_t(CLOCAL | CREAD | CS8)
    try check(cfsetspeed(&options, speed_t(B9600)))
    try check(tcsetattr(fd, TCSANOW, &options))
  }
  try check(tcflush(fd, TCIFLUSH))

  func send(_ command: UInt8) throws {
    var byte = command
    let written = write(fd, &byte, 1)
    try check(Int32(written))
    if written == 0 { throw BoardError(message: "The board did not accept the command.") }
  }
  var board = Board()
  var source = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
  var buffer = [UInt8](repeating: 0, count: 4096)
  try send(0x44)
  let stream = Result {
    try send(0x42)
    let deadline = ContinuousClock.now + .seconds(3)
    var lastRead = ContinuousClock.now
    while !Task.isCancelled || board.incomplete {
      let finishing = Task.isCancelled
      if board.incomplete && ContinuousClock.now - lastRead >= .seconds(1) { break }
      if board.position == nil && ContinuousClock.now >= deadline {
        throw BoardError(message: "No position received within three seconds. Close other chess apps and reconnect.")
      }
      let ready = poll(&source, 1, 100)
      try check(ready)
      if ready == 0 { continue }
      let count = read(fd, &buffer, buffer.count)
      let monotonic = monotonicNow()
      let date = Date()
      try check(Int32(count))
      guard count > 0 else { throw BoardError(message: "Board disconnected.") }
      lastRead = .now
      for byte in buffer.prefix(count) {
        if let packet = try board.receive(byte) {
          try onRead(Reading(date: date, monotonic: monotonic, packet: packet, position: board.position))
          if finishing { return }
        }
      }
    }
    if board.incomplete { throw BoardError(message: "Incomplete DGT message.") }
  }
  let idle = Result { try send(0x40) }
  try stream.get()
  try idle.get()
}
