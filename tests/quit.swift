import AppKit

private final class Owner: NSObject, NSWindowDelegate {}

@MainActor
func quitTests(_ packet: Packet) throws {
  let app = NSApplication.shared
  let root = trialFolder()
  var asked = 0
  var games = 0
  var problems = [String]()
  func check(_ rule: String, _ passed: Bool) { if !passed { problems.append(rule) } }
  func monitor(recording: Bool, answer: Bool) throws -> Monitor {
    let monitor = Monitor()
    asked = 0
    monitor.confirmStop = { asked += 1; return answer }
    guard recording else { return monitor }
    games += 1
    let start = Reading(date: .now.addingTimeInterval(Double(games)), monotonic: monotonicNow(), packet: packet, position: nil)
    let log = try closedRecording(in: root, start: start)
    monitor.task = Task {}
    monitor.recording = log
    return monitor
  }

  let idle = try monitor(recording: false, answer: false)
  check("Quitting without a recording asks nothing", idle.applicationShouldTerminate(app) == .terminateNow && asked == 0)
  idle.task = Task {}
  check("Quitting before the first board message asks nothing",
        idle.applicationShouldTerminate(app) == .terminateLater && asked == 0)

  let window = NSWindow()
  let owner = Owner()
  window.delegate = owner
  idle.guardClosing(of: window)
  let guarded = window.delegate
  idle.guardClosing(of: window)
  check("Preparing the window again keeps its close question and its first delegate",
        window.delegate === guarded && (guarded as? CloseGuard)?.forwardingTarget(for: nil) as? Owner === owner)

  let kept = try monitor(recording: true, answer: false)
  check("Quitting during a recording asks once and can be cancelled",
        kept.applicationShouldTerminate(app) == .terminateCancel && asked == 1)
  check("Keep recording leaves the recording running", kept.task?.isCancelled == false)
  app.delegate = kept
  check("Closing the window asks the same question and keeps the window",
        !kept.windowShouldClose(NSWindow()) && asked == 2 && kept.task?.isCancelled == false)
  app.delegate = nil
  kept.stop(.white)
  check("A game that is already stopping asks nothing", kept.applicationShouldTerminate(app) == .terminateLater && asked == 2)
  kept.finish(.success(()))
  check("The result chosen before quitting is saved", kept.games.first?.outcome == .white)

  let stopped = try monitor(recording: true, answer: true)
  check("Stop and quit asks once, stops the recording and waits for it to be saved",
        stopped.applicationShouldTerminate(app) == .terminateLater && asked == 1 && stopped.task?.isCancelled == true)
  stopped.finish(.success(()))
  check("Stop and quit saves the game without a result", stopped.games.first?.outcome == nil && stopped.failure == nil)

  let ended = try monitor(recording: true, answer: true)
  ended.confirmStop = {
    asked += 1
    ended.stop(.black)
    ended.finish(.success(()))
    return true
  }
  check("A game that ends while the question is open keeps its result, then the app quits",
        ended.applicationShouldTerminate(app) == .terminateNow && asked == 1 && ended.games.first?.outcome == .black)

  guard problems.isEmpty else { throw BoardError(message: "Quit and close\n- " + problems.joined(separator: "\n- ")) }
  print("Quit and close during a recording passed")
}
