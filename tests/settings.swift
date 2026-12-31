import Foundation

@MainActor
func settingsTests(_ packet: Packet) throws {
  let suite = "ScoresheetTests.\(UUID().uuidString)"
  let defaults = UserDefaults(suiteName: suite)!
  defer { defaults.removePersistentDomain(forName: suite) }
  let empty = RecordingSettings.load(from: defaults)
  precondition(empty.root == Recording.root)
  let root = Bundle.main.bundleURL.appendingPathComponent("trial-\(UUID().uuidString)", isDirectory: true)
  let unrelated = root.appendingPathComponent("Other files", isDirectory: true)
  try FileManager.default.createDirectory(at: unrelated, withIntermediateDirectories: true)
  var settings = empty
  settings.folder = root
  settings[.event] = "Blitz, \"A\""
  settings[.venue] = "Zürich, CH"
  settings[.round] = "01.2"
  settings[.timeControl] = "600+5"
  let monitor = Monitor()
  try monitor.apply(settings, defaults: defaults)
  precondition(monitor.games.isEmpty && RecordingSettings.load(from: defaults) == settings)
  let pair = Pairing(white: 1, black: 2, game: 3)!
  let time = Reading(date: Date(), monotonic: monotonicNow(), packet: packet, position: nil)
  let log = try Recording(root: settings.root, start: time, pairing: pair, tags: settings.tags)
  try log.append(time)
  try log.close()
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
  precondition(monitor.games.first?.event == settings[.event] && monitor.games.first?.venue == settings[.venue])
  var changed = settings
  changed.folder = unrelated
  try monitor.apply(changed, defaults: defaults)
  precondition(monitor.games.isEmpty && monitor.file == nil && monitor.settings.root == unrelated)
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
  guard monitor.form.pairing == pair.following else {
    throw BoardError(message: "The restored folder did not suggest the next pairing")
  }
  try FileManager.default.moveItem(at: unrelated, to: displaced)
  monitor.refresh()
  monitor.form.pairing = Pairing(white: 1, black: 2, game: 1)
  try FileManager.default.moveItem(at: displaced, to: unrelated)
  monitor.refresh()
  guard monitor.form.number == "4", monitor.folderError == nil else {
    throw BoardError(message: "Reopening Games after reconnecting a drive reused a game number")
  }
  monitor.form.pairing = pair.following
  let blank = root.appendingPathComponent("New session", isDirectory: true)
  try FileManager.default.createDirectory(at: blank, withIntermediateDirectories: false)
  changed.folder = blank
  try monitor.apply(changed, defaults: defaults)
  precondition(monitor.form.test)
  empty.store(in: defaults)
  precondition(RecordingSettings.load(from: defaults) == empty)
  print("Settings, folder changes, protected recordings and quoted CSV fields passed")
}
