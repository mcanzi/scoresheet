import Foundation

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
