import Foundation

@MainActor
func withDefaults(_ test: (UserDefaults) async throws -> Void) async throws {
  let suite = "ScoresheetTests.\(UUID().uuidString)"
  let defaults = UserDefaults(suiteName: suite)!
  defer { defaults.removePersistentDomain(forName: suite) }
  try await test(defaults)
}

@MainActor
func openMonitor(_ root: URL, _ defaults: UserDefaults) throws -> Monitor {
  let monitor = Monitor()
  var settings = monitor.settings
  settings.folder = root
  try monitor.apply(settings, defaults: defaults)
  return monitor
}

@MainActor
func settingsTests(_ packet: Packet, _ defaults: UserDefaults) throws {
  let empty = RecordingSettings.load(from: defaults)
  precondition(empty.root == Recording.root)
  let root = trialFolder()
  let unrelated = root.appendingPathComponent("Other files", isDirectory: true)
  try FileManager.default.createDirectory(at: unrelated, withIntermediateDirectories: true)
  var settings = empty
  settings.folder = root
  settings.tags[text: .event] = "Blitz, \"A\""
  settings.tags[text: .venue] = "Zürich, CH"
  settings.tags[text: .round] = "01.2"
  settings.tags[text: .timeControl] = "600+5"
  let monitor = Monitor()
  try monitor.apply(settings, defaults: defaults)
  precondition(monitor.games.isEmpty && RecordingSettings.load(from: defaults) == settings)
  monitor.save("Final", as: .round, defaults: defaults)
  settings.tags[text: .round] = "Final"
  precondition(monitor.settings == settings && RecordingSettings.load(from: defaults) == settings)
  guard settings.summary == "Blitz, \"A\", Zürich, CH, Round Final, 600+5", empty.summary.isEmpty else {
    throw BoardError(message: "New game would show the wrong details. Found \(settings.summary)")
  }
  let pair = Pairing(white: 1, black: 2, game: 3)!
  let time = Reading(date: Date(), monotonic: monotonicNow(), packet: packet, position: nil)
  let log = try closedRecording(in: settings.root, start: time, pairing: pair, tags: settings.tags)
  monitor.task = Task {}
  monitor.recording = log
  monitor.pairing = pair
  do {
    try monitor.apply(empty, defaults: defaults)
    preconditionFailure("Changed the recording folder during play")
  } catch is BoardError {}
  monitor.stop(.black)
  monitor.finish(.success(()))
  let csv = try String(contentsOf: log.folder.appendingPathComponent("game.csv"), encoding: .utf8)
  precondition(csv.contains("winner,event,venue,round,time_control\n"))
  precondition(csv.contains("3,P1,P2,0-1,P2,\"Blitz, \"\"A\"\"\""))
  precondition(monitor.games.count == 1 && monitor.games.first?.outcome == .black)
  precondition(monitor.games.first?.tags == settings.tags)
  var changed = settings
  changed.folder = unrelated
  try monitor.apply(changed, defaults: defaults)
  precondition(monitor.games.isEmpty && monitor.file == nil && monitor.settings.root == unrelated)
  precondition(monitor.settings.tags == settings.tags)
  changed.folder = root.appendingPathComponent("missing", isDirectory: true)
  do {
    try monitor.apply(changed, defaults: defaults)
    preconditionFailure("Accepted an unavailable recording folder")
  } catch is BoardError {}
  precondition(monitor.settings.root == unrelated)
  let saved = try RecordedGame.list(in: root)
  precondition(saved.first?.pairing == pair && saved.first?.issue == nil)
  let displaced = root.appendingPathComponent("Drive offline", isDirectory: true)
  try FileManager.default.moveItem(at: unrelated, to: displaced)
  monitor.refresh()
  precondition(monitor.folderError != nil && monitor.games.isEmpty)
  try FileManager.default.moveItem(at: displaced, to: unrelated)
  try FileManager.default.copyItem(at: log.folder, to: unrelated.appendingPathComponent("Restored game"))
  try monitor.apply(monitor.settings, defaults: defaults)
  precondition(monitor.folderError == nil && monitor.games.first?.outcome == .black)
  guard monitor.form.players.pairing == pair.following else {
    throw BoardError(message: "The restored folder did not suggest the next pairing")
  }
  try FileManager.default.moveItem(at: unrelated, to: displaced)
  monitor.refresh()
  monitor.form.players.pairing = Pairing(white: 1, black: 2, game: 1)
  try FileManager.default.moveItem(at: displaced, to: unrelated)
  monitor.refresh()
  guard monitor.form.players.number == "4", monitor.folderError == nil else {
    throw BoardError(message: "Reopening Games after reconnecting a drive reused a game number")
  }
  monitor.form.players.pairing = pair.following
  let blank = root.appendingPathComponent("New session", isDirectory: true)
  try FileManager.default.createDirectory(at: blank, withIntermediateDirectories: false)
  changed.folder = blank
  try monitor.apply(changed, defaults: defaults)
  precondition(monitor.form.players.test)
  empty.store(in: defaults)
  precondition(RecordingSettings.load(from: defaults) == empty)
  print("Settings, folder changes, protected recordings and quoted CSV fields passed")
}
