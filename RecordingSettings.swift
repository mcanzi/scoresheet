import Foundation

enum GameTag: String, CaseIterable {
  case event, venue, round, timeControl = "time_control"

  var label: String {
    self == .timeControl ? "Time control" : rawValue.capitalized
  }
}

extension [GameTag: String] {
  subscript(text tag: GameTag) -> String {
    get { self[tag] ?? "" }
    set { self[tag] = newValue.isEmpty ? nil : newValue }
  }
}

struct RecordingSettings: Equatable {
  var folder: URL?
  var tags = [GameTag: String]()
  var root: URL { folder ?? Recording.root }

  var summary: String {
    GameTag.allCases.compactMap { tag in
      tags[tag].map { tag == .round ? "\(tag.label) \($0)" : $0 }
    }.joined(separator: ", ")
  }

  func validateFolder() throws {
    guard let folder else { return }
    let files = FileManager.default
    var directory: ObjCBool = false
    guard folder.isFileURL, files.fileExists(atPath: folder.path, isDirectory: &directory), directory.boolValue,
          files.isReadableFile(atPath: folder.path), files.isWritableFile(atPath: folder.path) else {
      throw BoardError(message: "Cannot use \(folder.path). Reconnect the drive or choose a writable folder in Settings.")
    }
  }

  private static let location = "recordingsFolder"
  private static let fields = "gameDetails"

  static func load(from defaults: UserDefaults = .standard) -> Self {
    var settings = Self()
    settings.folder = defaults.url(forKey: location)
    if let values = defaults.dictionary(forKey: fields) as? [String: String] {
      for tag in GameTag.allCases { settings.tags[tag] = values[tag.rawValue] }
    }
    return settings
  }

  func store(in defaults: UserDefaults) {
    if let folder { defaults.set(folder, forKey: Self.location) }
    else { defaults.removeObject(forKey: Self.location) }
    defaults.set(Dictionary(uniqueKeysWithValues: tags.map { ($0.key.rawValue, $0.value) }), forKey: Self.fields)
  }
}
