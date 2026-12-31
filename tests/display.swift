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
  print("Launch window size, duration, rotating kings and stationary title passed")
}

@MainActor
func contrastTests() throws {
  let measured: [(ColorScheme, over: String, window: [Double], selected: [Double])] = [
    (.dark, "white", [42, 55, 57], [48, 56, 44]), (.light, "black", [224, 229, 231], [224, 228, 226])
  ]
  let floors = [ColorScheme.dark, .light].map { scheme in resolved(Palette.floor, scheme).map { ($0 * 255).rounded() } }
  let backdrop = NSHostingView(rootView: Backdrop().frame(width: 40, height: 40))
  backdrop.layoutSubtreeIfNeeded()
  func blurs(_ view: NSView) -> [NSVisualEffectView] { [view as? NSVisualEffectView].compactMap { $0 } + view.subviews.flatMap(blurs) }
  guard Backdrop.opacity == 0.8, floors == [[5, 20, 21], [232, 242, 244]], blurs(backdrop).map(\.material) == [.popover] else {
    throw BoardError(message: "The background changed. Measure it over an all white and an all black window and update this test")
  }
  func light(_ colour: [Double]) -> Double {
    zip(colour, [0.2126, 0.7152, 0.0722]).reduce(0) { sum, part in
      sum + part.1 * (part.0 <= 0.04045 ? part.0 / 12.92 : pow((part.0 + 0.055) / 1.055, 2.4))
    }
  }
  for (scheme, over, window, selected) in measured {
    for back in [window, selected, resolved(Palette.floor, scheme).map { $0 * 255 }] {
      for (name, text) in [("strong", Palette.strong), ("mist", Palette.mist), ("muted", Palette.muted), ("pandan", Palette.pandan), ("hornbill", Palette.hornbill)] {
        let lights = [light(resolved(text, scheme)), light(back.map { $0 / 255 })]
        let ratio = (lights.max()! + 0.05) / (lights.min()! + 0.05)
        guard ratio >= 4.5 else { throw BoardError(message: "The contrast of \(name) over \(over) is \(ratio)") }
      }
    }
  }
  print("Text contrast over an all white and an all black window passed")
}

func paletteTests() throws {
  for colour in [Palette.board_light, Palette.board_dark, Palette.board_last] {
    precondition(resolved(colour, .dark) == resolved(colour, .light))
  }
  let css = try String(contentsOfFile: "resources/palette.css", encoding: .utf8)
  for (name, colour) in [("floor", Palette.floor), ("strong", Palette.strong), ("pandan", Palette.pandan)] {
    let values = css.components(separatedBy: "--\(name): #").dropFirst().map { $0.prefix(6) }
    let actual = [ColorScheme.dark, .light].map { scheme in
      resolved(colour, scheme).map { String(format: "%02x", Int(($0 * 255).rounded())) }.joined()
    }
    guard values.count == 2, actual[0] != actual[1], values.map(String.init) == actual else {
      throw BoardError(message: "Expected both theme values for \(name), found \(values), rendered \(actual)")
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
