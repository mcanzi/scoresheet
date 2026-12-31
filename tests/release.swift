import Foundation

func releaseTests() throws {
  precondition(Outcome.allCases.map(\.hotkey.label) == ["W", "B", "D"].map { "Shift + Command + " + $0 })
  let manifest = try Data(contentsOf: URL(fileURLWithPath: "Info.plist"))
  let info = try PropertyListDecoder().decode([String: String].self, from: manifest)
  let news = try String(contentsOfFile: "NEWS.md", encoding: .utf8)
  let guide = try String(contentsOfFile: "README.md", encoding: .utf8)
  guard let version = info["CFBundleShortVersionString"], news.hasPrefix("# \(version)\n"), guide.contains("`Scoresheet-\(version).zip`"),
        let build = info["CFBundleVersion"], let number = Int(build), number > 0 else {
    throw BoardError(message: "The version in Info.plist, NEWS.md and the README differs, or the build number is missing")
  }
  let installed = URL(fileURLWithPath: "/Applications/Scoresheet.app")
  let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
  precondition(Recording.directory(for: installed).path == support.appendingPathComponent("Scoresheet/recordings").path)
  let downloaded = URL(fileURLWithPath: "/private/var/folders/ab/cd/T/AppTranslocation/8F1C/d/Scoresheet.app")
  try expect(Recording.directory(for: downloaded), Recording.directory(for: installed), "The folder of a downloaded copy that was not moved")
  let portable = URL(fileURLWithPath: "/Volumes/Study/Scoresheet.app")
  precondition(Recording.directory(for: portable).path == "/Volumes/Study/recordings")
  for size in [CGSize(width: 450, height: 370), CGSize(width: 760, height: 500),
               CGSize(width: 1080, height: 720), CGSize(width: 1728, height: 1080)] {
    let layout = GameLayout(size: size)
    precondition(layout.previewWidth > 0 && layout.previewWidth <= 200)
    precondition(layout.previewWidth < layout.inspectorWidth && layout.inspectorWidth <= size.width)
    let small = layout.previewWidth(for: 1)
    let large = layout.previewWidth(for: 10000)
    precondition(0 < small && small < layout.previewWidth && layout.previewWidth < large)
    precondition(large < layout.inspectorWidth && large * 9 / 16 < size.height / 3)
    precondition(layout.previewWidth(for: 0) == layout.previewWidth)
    precondition(layout.previewWidth(for: large) == large)
    precondition(layout.stacked == (size.width == 450))
  }
  print("Version, recording folders and preview sizes passed")
}
