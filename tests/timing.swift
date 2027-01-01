import SwiftUI

@MainActor
func clockTests(_ packet: Packet) throws {
  let zone = TimeZone(secondsFromGMT: 3600)!
  let start = 17_987_346_000
  for count in start...(start + 7200) {
    let shown = MacTime.parts(of: Date(timeIntervalSince1970: Double(count) * 0.1), in: zone)
    let seconds = (count / 10 + 3600) % 86400
    let expected = String(format: "%02d:%02d:%02d.%d", seconds / 3600, seconds / 60 % 60, seconds % 60, count % 10)
    try expect(shown.time + shown.tenth, expected, "The clock at \(count) tenths")
  }
  try expect(MacTime.parts(of: Date(timeIntervalSince1970: 1.99), in: zone).tenth, ".9", "A tenth that has not passed yet")
  func seconds(_ picture: NSBitmapImageRep) -> Int {
    let gold = resolved(Palette.pandan, .light)
    return (0..<picture.pixelsHigh).count { y in
      (0..<picture.pixelsWide).contains { x in
        let pixel = picture.colorAt(x: x, y: y)!
        return zip([pixel.redComponent, pixel.greenComponent, pixel.blueComponent], gold).allSatisfy { abs($0 - $1) < 0.03 }
      }
    }
  }
  let log = try closedRecording(in: trialFolder(), start: Reading(date: .now, monotonic: 5, packet: packet, position: nil))
  for _ in 0..<3 {
    let monitor = Monitor()
    monitor.screen = .clock
    func clock() throws -> NSBitmapImageRep {
      try snapshot(Panel(monitor: monitor).clockView.frame(width: 800, height: 500))
    }
    let time = MacTime.parts(of: .now).time
    let before = try clock()
    monitor.recording = log
    let after = try clock()
    monitor.task = Task {}
    let during = try clock()
    guard time == MacTime.parts(of: .now).time else { continue }
    let idle = seconds(before), stopped = seconds(after), recording = seconds(during)
    guard idle > 50, abs(idle - stopped) <= 2, Double(recording) < 0.93 * Double(idle) else {
      throw BoardError(message: "The seconds are \(idle) points high when idle, \(stopped) after and \(recording) during a recording")
    }
    print("Clock with tenths of a second passed")
    return
  }
  throw BoardError(message: "Could not capture all three clocks within the same second")
}

@MainActor
func retryTest() async throws {
  let monitor = Monitor()
  let unavailable = BoardPort(path: "absent", product: "test", serial: nil, vendor: 0, model: 0)
  monitor.connect(nil, board: unavailable)
  monitor.stop(nil)
  while monitor.task != nil { await Task.yield() }
  monitor.connect(nil, board: unavailable)
  guard monitor.task?.isCancelled == false, monitor.failure == nil else {
    throw BoardError(message: "Cancelling before the first packet prevented a retry")
  }
  while monitor.task != nil { await Task.yield() }
  precondition(monitor.failure != nil && monitor.settingUp)
}
