import Foundation

func releaseTests() throws {
  precondition(Outcome.white.shortcut == "w" && Outcome.black.shortcut == "b" && Outcome.draw.shortcut == "d")
  let manifest = try Data(contentsOf: URL(fileURLWithPath: "Info.plist"))
  let info = try PropertyListDecoder().decode([String: String].self, from: manifest)
  guard info["CFBundleShortVersionString"] == "0.1.0", let build = info["CFBundleVersion"],
        let number = Int(build), number > 0 else {
    throw BoardError(message: "Missing application version or build number")
  }
  let installed = URL(fileURLWithPath: "/Applications/Scoresheet.app")
  let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
  precondition(Recording.directory(for: installed).path == support.appendingPathComponent("Scoresheet/recordings").path)
  let portable = URL(fileURLWithPath: "/Volumes/Study/Scoresheet.app")
  precondition(Recording.directory(for: portable).path == "/Volumes/Study/recordings")
  for size in [CGSize(width: 450, height: 370), CGSize(width: 760, height: 500),
               CGSize(width: 1080, height: 720), CGSize(width: 1728, height: 1080)] {
    let layout = GameLayout(size: size)
    precondition(layout.previewWidth > 0 && layout.previewWidth <= 200)
    precondition(layout.previewWidth < layout.inspectorWidth && layout.inspectorWidth <= size.width)
    precondition(layout.stacked == (size.width == 450))
  }
  print("Version, recording folders and preview sizes passed")
}
