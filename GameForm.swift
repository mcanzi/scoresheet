import Foundation

struct GameLayout {
  static let previewRatio: CGFloat = 9 / 16
  let stacked: Bool
  let inspectorWidth: CGFloat
  let previewWidth: CGFloat
  private let maximumPreview: CGFloat
  let clockHeight: CGFloat

  init(size: CGSize) {
    stacked = size.width < 660
    inspectorWidth = stacked ? size.width : min(440, max(320, size.width * 0.39))
    previewWidth = min(200, inspectorWidth * 0.51, max(126, size.height * 0.30))
    maximumPreview = min(inspectorWidth - 140, size.height * 0.52, size.width * 0.52)
    clockHeight = min(96, max(60, size.height * 0.15))
  }

  func previewWidth(for requested: CGFloat) -> CGFloat {
    min(maximumPreview, requested == 0 ? previewWidth : max(96, requested))
  }
}

struct Players {
  var white = ""
  var black = ""
  var number = "1"
  var test: Bool { white.isEmpty && black.isEmpty }
  var valid: Bool { test || pairing != nil }

  var pairing: Pairing? {
    get {
      guard let w = Int(white), let b = Int(black), let game = Int(number) else { return nil }
      return Pairing(white: w, black: b, game: game)
    }
    set {
      white = newValue.map { String($0.white) } ?? ""
      black = newValue.map { String($0.black) } ?? ""
      number = String(newValue?.game ?? 1)
    }
  }

  mutating func updateNumber(in games: [RecordedGame]) {
    if let w = Int(white), let b = Int(black) {
      number = String(Pairing.next(white: w, black: b, in: games))
    } else if test {
      number = "1"
    }
  }
}

struct GameForm {
  var players = Players()
  var ports = [BoardPort]()
  var selected: BoardPort?
  private var lastCamera: String?
  var cameraID: String? {
    didSet {
      cameraHint = nil
      if cameraID != oldValue { authorizedID = nil }
      if let cameraID { lastCamera = cameraID }
    }
  }
  var cameras = [Camera]() {
    didSet { cameraHint = nil }
  }
  private(set) var cameraHint: String?
  var authorizedID: String?
  var cameraError: String?
  var name = ""
  var editingDetails = false
  var error: String?
  var canConnect: Bool { selected != nil && players.valid && cameraID == authorizedID }

  mutating func toggleVideo() {
    cameraError = nil
    if cameraID != nil {
      cameraID = nil
    } else if let lastCamera, cameras.contains(where: { $0.id == lastCamera }) {
      cameraID = lastCamera
    } else if cameras.count == 1 && lastCamera == nil {
      cameraID = cameras[0].id
    } else {
      cameraHint = cameras.isEmpty ? "No camera found. Refresh devices." : "Choose a camera from the list."
    }
  }

  mutating func scan() {
    cameras = Camera.list()
    if let cameraID, !cameras.contains(where: { $0.id == cameraID }) {
      self.cameraID = nil
      cameraError = "Camera disconnected. Video is off."
    }
    do {
      ports = try boardPorts()
      error = nil
    } catch {
      ports = []
      self.error = error.localizedDescription
    }
    if let selected, ports.contains(selected) { return }
    selected = BoardPort.suggested(in: ports, previous: selected)
    name = selected?.name ?? ""
  }
}
