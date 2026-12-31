import SwiftUI

@MainActor
func hotkeyTests() throws {
  let hotkeys = Hotkey.allCases
  let labels = hotkeys.map(\.label)
  guard Hotkey.help.label == "?", Set(labels).count == labels.count else {
    throw BoardError(message: "Two actions share a shortcut, or ? does not open the list. Found \(labels)")
  }
  let letters = hotkeys.filter { $0.shortcut.key.character.isLetter }
  guard letters.count > 10, letters.allSatisfy({ $0.label.hasPrefix("Shift + Command + ") && $0.shortcut.modifiers == [.shift, .command] }) else {
    throw BoardError(message: "Letters are shortcuts only with Shift and Command. Found \(letters.map(\.label))")
  }
  let guide = try String(contentsOfFile: "README.md", encoding: .utf8)
  let missing = hotkeys.filter { !guide.contains("| \($0.label) | \($0.action)") }
  guard missing.isEmpty else {
    throw BoardError(message: "The README and the shortcut window differ on \(missing.map(\.label))")
  }
  let window = NSHostingView(rootView: Hotkeys()).fittingSize
  guard window.width <= 1100, window.height <= 640 else { throw BoardError(message: "The shortcut window is too large, \(window)") }
  print("Shortcut list, window size, conflicts and README table passed")
}
