import SwiftUI

func resolved(_ colour: Color, _ scheme: ColorScheme) -> [Double] {
  var mode = EnvironmentValues()
  mode.colorScheme = scheme
  let rgb = colour.resolve(in: mode)
  return [rgb.red, rgb.green, rgb.blue].map(Double.init)
}

@MainActor
func snapshot(_ view: some View) throws -> NSBitmapImageRep {
  guard let image = ImageRenderer(content: view).cgImage else {
    throw BoardError(message: "Could not render the view")
  }
  return NSBitmapImageRep(cgImage: image)
}

@MainActor
func launchTests() throws {
  let start = try snapshot(Splash(progress: 0))
  let halfway = try snapshot(Splash(progress: 0.5))
  let end = try snapshot(Splash(progress: 1))
  let width = start.pixelsWide
  let height = start.pixelsHigh
  precondition(Splash.duration >= 2 && width == 560 && height == 230)
  let size = CGSize(width: width, height: height)
  for screen in [CGRect(x: 0, y: 0, width: 1728, height: 1117), CGRect(x: -1920, y: 200, width: 1920, height: 1080)] {
    let frame = CGRect(origin: Splash.origin(for: size, on: screen), size: size)
    try expect(frame.midX, screen.midX, "Launch card horizontal centre")
    try expect(frame.midY, screen.midY, "Launch card vertical centre")
  }
  var lighter = 0
  var darker = 0
  for y in stride(from: 0, to: height, by: 2) {
    for x in stride(from: 0, to: width, by: 2) {
      let original = start.colorAt(x: x, y: y)!
      precondition(end.colorAt(x: x, y: y) == original)
      let change = halfway.colorAt(x: x, y: y)!.brightnessComponent - original.brightnessComponent
      if x > width / 2 { precondition(change == 0) }
      if change > 0.3 { lighter += 1 }
      if change < -0.3 { darker += 1 }
    }
  }
  guard min(lighter, darker) > 20 else {
    throw BoardError(message: "The two kings did not exchange places beside the title")
  }
  var centres = [CGPoint]()
  for step in 0..<32 {
    let frame = try snapshot(Splash(progress: Double(step) / 32))
    var ink = 0.0
    var centre = CGPoint.zero
    for y in (height / 2 - 52)..<(height / 2 + 52) {
      for x in 0..<(width / 2) {
        let pixel = frame.colorAt(x: x, y: y)!
        if pixel.alphaComponent > 0.9 && pixel.redComponent > 0.86 && pixel.blueComponent > 0.86 {
          ink += 1
          centre.x += Double(x)
          centre.y += Double(y)
        }
      }
    }
    guard ink > 100 else { throw BoardError(message: "Missing white king at step \(step)") }
    centres.append(CGPoint(x: centre.x / ink, y: centre.y / ink))
  }
  let steps = zip(centres, centres.dropFirst() + [centres[0]]).map { hypot($0.x - $1.x, $0.y - $1.y) }
  guard steps.min()! > 4, steps.max()! - steps.min()! < 2 else {
    throw BoardError(message: "Uneven launch motion. Steps range from \(steps.min()!) to \(steps.max()!) points")
  }
  print("Launch window size, duration, rotating kings and stationary title passed")
}

@MainActor
func boardDescriptionTests() throws {
  let start = Diagram(position: Board.initial, latest: "", rotated: false)
  try expect(start.spokenRank(3), "Rank 5, empty", "An empty rank")
  let top = start.spokenRank(0)
  guard top.hasPrefix("Rank 8, Black rook a8, Black knight b8"), top.contains("Black king e8") else {
    throw BoardError(message: "The starting position reads \(top)")
  }
  var cells = Board.initial
  cells.swapAt(52, 36)
  let rotated = Diagram(position: cells, latest: "e2e4", rotated: true, compact: true)
  try expect(rotated.spokenRank(3), "Rank 4, White pawn e4", "A pawn on the rotated board")
  guard rotated.spokenRank(0).hasPrefix("Rank 1, White rook h1"), !rotated.spokenRank(1).contains("e2") else {
    throw BoardError(message: "The spoken ranks do not follow the board")
  }
  print("Spoken ranks, rotation and empty squares passed")
}

@MainActor
func statusBarTests(_ packet: Packet) async throws {
  let monitor = Monitor()
  let time = Reading(date: .now, monotonic: 1, packet: packet, position: Board.initial)
  for (width, recording) in [(1080, false), (450, false), (450, true)] {
    if recording {
      monitor.last = time
      monitor.boardName = String(repeating: "Board ", count: 100)
      monitor.recording = try closedRecording(in: trialFolder(), start: time)
    }
    let view = Panel(monitor: monitor).statusBar.frame(width: CGFloat(width)).environment(\.colorScheme, .dark)
    let image = try snapshot(view)
    let height = image.pixelsHigh
    for (name, x) in [("Rotate", 50), ("Keyboard shortcuts", width - 50)] {
      let rows = (max(0, height - 52)..<height).filter { image.colorAt(x: x, y: $0)!.redComponent > 0.3 }
      guard let first = rows.first, let last = rows.last, last - first >= 34 else {
        throw BoardError(message: "\(name) has no visible 36 point button at width \(width)")
      }
      func red(_ inset: Int, _ row: Int) -> CGFloat {
        let column = x < width / 2 ? inset : width - 1 - inset
        return image.colorAt(x: column, y: row)!.redComponent
      }
      let side = (0..<50).first { red($0, (first + last) / 2) > 0.3 }
      try expect(side, 16, "\(name) side margin at width \(width)")
      try expect(height - last - 1, 16, "\(name) bottom margin at width \(width)")
      if !recording { try expect(first, 16, "\(name) top margin") }
      for inset in 18..<24 {
        if (first...last).contains(where: { red(inset, $0) > 0.9 }) {
          throw BoardError(message: "\(name) label touches the border at width \(width)")
        }
      }
    }
    let stage = Stage(view, CGSize(width: width, height: height))
    defer { stage.close() }
    for offset in [-16, 16] {
      try await stage.drag((50, Double(height - 34 + offset)))
      try expect(monitor.rotated, offset < 0, "Clicking Rotate \(offset) points from its centre at width \(width)")
    }
  }
  print("Visible status buttons and repeated clicks near the edges passed")
}

@MainActor
func contrastTests() throws {
  let measured: [(ColorScheme, over: String, window: [Double], selected: [Double])] = [
    (.dark, "white", [49, 59, 60], [53, 59, 48]), (.light, "black", [235, 240, 241], [227, 229, 227])
  ]
  let floors = [ColorScheme.dark, .light].map { scheme in resolved(Palette.floor, scheme).map { ($0 * 255).rounded() } }
  func blurs(_ view: NSView) -> [NSVisualEffectView] { [view as? NSVisualEffectView].compactMap { $0 } + view.subviews.flatMap(blurs) }
  for (reduce, contrast) in [(false, ColorSchemeContrast.standard), (true, .standard), (false, .increased), (true, .increased)] {
    let surface = Backdrop.surface(reduceTransparency: reduce, contrast: contrast).frame(width: 40, height: 40)
    let backdrop = NSHostingView(rootView: surface)
    backdrop.layoutSubtreeIfNeeded()
    let solid = reduce || contrast == .increased
    try expect(blurs(backdrop).map(\.material), solid ? [] : [.popover], "Window blur with reduced transparency \(reduce) and \(contrast) contrast")
    if solid {
      try expect(try snapshot(surface).colorAt(x: 20, y: 20)!.alphaComponent, 1, "Opaque accessibility background")
    }
  }
  guard Backdrop.opacity == 0.7, floors == [[5, 20, 21], [232, 242, 244]] else {
    throw BoardError(message: "The background changed. Measure it over an all white and an all black window and update this test")
  }
  func light(_ colour: [Double]) -> Double {
    zip(colour, [0.2126, 0.7152, 0.0722]).reduce(0) { sum, part in
      sum + part.1 * (part.0 <= 0.04045 ? part.0 / 12.92 : pow((part.0 + 0.055) / 1.055, 2.4))
    }
  }
  for (scheme, over, window, selected) in measured {
    func check(_ text: Color, _ name: String, on back: [Double], minimum: Double = 4.5) throws {
      let lights = [light(resolved(text, scheme)), light(back.map { $0 / 255 })]
      let ratio = (lights.max()! + 0.05) / (lights.min()! + 0.05)
      guard ratio >= minimum else { throw BoardError(message: "\(scheme) contrast of \(name) against \(back) over \(over) is \(ratio)") }
    }
    let solid = [Palette.floor, Palette.raised, Palette.understory].map { resolved($0, scheme).map { $0 * 255 } }
    for back in [window, selected] + solid {
      for (name, text) in [("strong", Palette.strong), ("mist", Palette.mist), ("muted", Palette.muted), ("pandan", Palette.pandan), ("hornbill", Palette.hornbill)] {
        try check(text, name, on: back)
      }
    }
    let pressed = resolved(Palette.vine, scheme).map { $0 * 255 }
    try check(Palette.pandan, "pressed button", on: pressed)
    try check(Palette.muted, "pressed icon", on: pressed, minimum: 3)
    try check(Palette.mist, "pressed setup icon", on: pressed, minimum: 3)
  }
  print("Text contrast on solid panels and over an all white and an all black window passed")
}

func paletteTests() throws {
  let css = try String(contentsOfFile: "resources/palette.css", encoding: .utf8)
  for (name, colour) in [("floor", Palette.floor), ("strong", Palette.strong), ("pandan", Palette.pandan),
                         ("board-light", Palette.board_light), ("board-dark", Palette.board_dark), ("board-last", Palette.board_last)] {
    let values = css.components(separatedBy: "--\(name): #").dropFirst().map { String($0.prefix(6)) }
    let actual = [ColorScheme.dark, .light].map { scheme in
      resolved(colour, scheme).map { String(format: "%02x", Int(($0 * 255).rounded())) }.joined()
    }
    let fixed = name.hasPrefix("board-")
    let expected = fixed ? values + values : values
    guard expected == actual, (actual[0] == actual[1]) == fixed else {
      throw BoardError(message: "Palette mismatch for \(name), found \(values), rendered \(actual)")
    }
  }
  print("Light and dark theme colours and fixed board colours passed")
}

@MainActor
func clockTests(_ monitor: Monitor, play: (String) throws -> Void) throws {
  let camera = monitor.form.cameraID
  let folder = monitor.file
  monitor.cameraStatus = .recording
  monitor.screen = .clock
  let preview = Preview(viewfinder: monitor.viewfinder, layout: GameLayout(size: CGSize(width: 1728, height: 1080)),
                        savedWidth: .constant(0))
  let left = preview.width(CGSize(width: -50, height: -49))
  let up = preview.width(CGSize(width: -50, height: -51))
  guard abs(left - up) < 3 else { throw BoardError(message: "A two point drag resized the preview by \(up - left)") }
  try play("e2. e4P")
  let sample = Color(.sRGB, red: 0, green: 1, blue: 0)
  monitor.viewfinder.frame = try snapshot(sample.frame(width: 160, height: 90)).cgImage
  func checkCorners(_ width: Int, _ height: Int, playing: Bool) throws {
    let panel = Panel(monitor: monitor).frame(width: CGFloat(width), height: CGFloat(height))
    let image = try snapshot(panel)
    var squares = 0
    var video = 0
    var changed = 0
    let light = Palette.board_light.resolve(in: EnvironmentValues())
    for y in stride(from: height * 2 / 3, to: height, by: 4) {
      for x in stride(from: 0, to: width, by: 4) {
        let pixel = image.colorAt(x: x, y: y)!
        if x < width / 3 && abs(pixel.redComponent - CGFloat(light.red)) < 0.02 &&
          abs(pixel.blueComponent - CGFloat(light.blue)) < 0.02 { squares += 1 }
        if x > width * 2 / 3 && pixel.greenComponent > 0.95 && pixel.redComponent < 0.05 { video += 1 }
        if x < width / 3 && pixel.redComponent - pixel.blueComponent > 0.35 { changed += 1 }
      }
    }
    guard squares > 20, (video > 20) == playing, (changed > 0) == playing, monitor.showPreview == playing else {
      throw BoardError(message: "Clock view at \(width) × \(height). Board samples \(squares), last move \(changed), video \(video)")
    }
  }
  try checkCorners(450, 370, playing: true)
  try checkCorners(1080, 720, playing: true)
  monitor.goBack()
  precondition(!monitor.showPreview && monitor.previewID == camera)
  monitor.screen = .clock
  precondition(monitor.showPreview && monitor.moves.last?.uci == "e2e4")
  try play("e4. e2P")
  precondition(monitor.showPreview && monitor.moves.isEmpty && monitor.position == Board.initial)
  monitor.cameraError = "Camera disconnected"
  precondition(!monitor.showPreview)
  try checkCorners(450, 370, playing: false)
  monitor.cameraError = nil
  monitor.cameraStatus = nil
  monitor.viewfinder.frame = nil
  monitor.goBack()
  precondition(monitor.task?.isCancelled == false && monitor.file == folder)
  print("Clock board, live video, view changes and takeback passed")
}
