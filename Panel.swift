import SwiftUI

private struct Blur: NSViewRepresentable {
  func makeNSView(context: Context) -> NSVisualEffectView {
    let view = NSVisualEffectView()
    view.material = .popover
    view.blendingMode = .behindWindow
    view.state = .active
    return view
  }

  func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct Backdrop: View {
  static let opacity = 0.7
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    Self.surface(reduceTransparency: reduceTransparency, contrast: contrast)
  }

  static func surface(reduceTransparency: Bool, contrast: ColorSchemeContrast) -> some View {
    let solid = reduceTransparency || contrast == .increased
    return Palette.floor.opacity(solid ? 1 : opacity)
      .background { if !solid { Blur() } }
      .ignoresSafeArea()
  }
}

extension View {
  func scoresheetStyle(_ light: Bool) -> some View {
    font(.nextRegular)
      .foregroundStyle(Palette.strong)
      .tint(Palette.pandan)
      .background(Backdrop())
      .preferredColorScheme(light ? .light : .dark)
      .toolbarBackground(.hidden, for: .windowToolbar)
  }
}

extension Font {
  static let nextRegular = Font.custom("AtkinsonHyperlegibleNext-Regular", fixedSize: 16)
  static func heading(_ size: CGFloat) -> Font { .custom("ThemeSerif-Bold", fixedSize: size) }
  static func nextBold(_ size: CGFloat) -> Font { .custom("AtkinsonHyperlegibleNext-Bold", fixedSize: size) }
  static func digits(_ size: CGFloat) -> Font { .custom("AtkinsonHyperlegibleMono-Regular", fixedSize: size) }
}

struct MacTime: View {
  private static let advance = 0.64
  private static let line = 1.3
  var tenths = false

  private static func bold(_ size: CGFloat) -> Font { .custom("AtkinsonHyperlegibleMono-Bold", fixedSize: size) }

  static func parts(of date: Date, in zone: TimeZone = .current) -> (time: String, tenth: String) {
    let count = Int((date.timeIntervalSince1970 * 10 + 0.001).rounded(.down))
    let style = Date.ISO8601FormatStyle(timeZone: zone).time(includingFractionalSeconds: false)
    return (Date(timeIntervalSince1970: Double(count / 10)).formatted(style), ".\(count % 10)")
  }

  var body: some View {
    GeometryReader { area in
      TimelineView(.periodic(from: Date(timeIntervalSince1970: 0), by: tenths ? 0.1 : 1)) { tick in
        let (time, tenth) = Self.parts(of: max(tick.date, .now))
        let size = min(area.size.width / (Self.advance * (tenths ? 9 : 8)), area.size.height / Self.line)
        HStack(alignment: .firstTextBaseline, spacing: 0) {
          Text("\(time.dropLast(2))\(Text(time.suffix(2)).foregroundColor(Palette.pandan))").font(Self.bold(size))
          if tenths { Text(tenth).font(Self.bold(size / 2)).foregroundStyle(Palette.pandan) }
        }
        .lineLimit(1)
        .fixedSize()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement()
        .accessibilityLabel("Mac time \(time)")
      }
    }
  }
}

struct Preview: View {
  @ObservedObject var viewfinder: Viewfinder
  let layout: GameLayout
  @Binding var savedWidth: Double
  @GestureState private var drag = CGSize.zero

  func width(_ delta: CGSize) -> CGFloat {
    let ratio = GameLayout.previewRatio
    let change = (delta.width + delta.height * ratio) / (1 + ratio * ratio)
    return layout.previewWidth(for: max(1, layout.previewWidth(for: savedWidth) - change))
  }

  private func resetSize() { savedWidth = 0 }

  var body: some View {
    let size = width(drag)
    HStack(alignment: .top, spacing: 2) {
      Image(systemName: "arrow.up.left.and.arrow.down.right")
        .font(.system(size: 16, weight: .medium))
        .foregroundStyle(Palette.muted)
        .frame(width: ControlButtonStyle.iconSize, height: ControlButtonStyle.iconSize)
        .contentShape(Rectangle())
        .gesture(DragGesture(coordinateSpace: .global)
          .updating($drag) { value, state, _ in state = value.translation }
          .onEnded { savedWidth = width($0.translation) })
        .onTapGesture(count: 2, perform: resetSize)
        .help("Drag to resize the preview. Double click to reset.")
        .accessibilityLabel("Camera preview size")
        .accessibilityValue("\(Int(size)) points")
        .accessibilityAction(named: "Reset preview size", resetSize)
        .accessibilityAdjustableAction { direction in
          savedWidth = layout.previewWidth(for: size + (direction == .increment ? 20 : -20))
        }
      Group {
        if let frame = viewfinder.frame {
          Image(decorative: frame, scale: 1)
            .resizable()
            .scaledToFit()
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .accessibilityLabel("Live camera preview")
        } else {
          ProgressView().accessibilityLabel("Opening camera")
        }
      }
      .frame(width: size, height: size * GameLayout.previewRatio, alignment: .bottomTrailing)
    }
  }
}

struct Panel: View {
  @ObservedObject var monitor: Monitor
  @AppStorage("previewWidth") private var previewWidth = 0.0
  @StateObject private var space = Space()
  private let setupHeight: CGFloat = 412

  @MainActor private final class Space: ObservableObject {
    nonisolated static let enough: CGFloat = 700
    @Published private(set) var width = enough
    private var measured = enough

    func fit(_ new: CGFloat) {
      measured = new
      if new < width { width = new }
      Task { width = measured }
    }
  }

  var statusWidth: CGFloat {
    let buttons: CGFloat = monitor.screen != .games ? 130 : monitor.review == nil ? 250 : 185
    return min(270, max(60, space.width - buttons - 140))
  }

  var status: String {
    if monitor.finishing { return "Saving video…" }
    if let game = monitor.review { return "\(game.day)  \(game.time)  \(game.result)" }
    if monitor.screen == .games {
      let total = monitor.games.count == 1 ? "1 game" : "\(monitor.games.count) games"
      return monitor.selection.isEmpty ? total : "\(monitor.selection.count) of \(monitor.games.count) selected"
    }
    if monitor.task == nil {
      if let score = monitor.games.first(where: { $0.folder == monitor.file })?.outcome {
        return score.label
      }
      return monitor.file == nil ? "Disconnected" : "Recording stopped"
    }
    if monitor.position == nil { return "Connecting…" }
    switch monitor.gameState {
    case .ready: return monitor.readyStatus
    case .waiting: return "Set up the starting position"
    case .pending:
      if monitor.moves.isEmpty, let first = monitor.firstLift { return "First lift \(first.clock)" }
      return "Waiting for a legal position"
    case .result(let score): return "\(score.label). Hold both kings in place."
    }
  }

  var navigation: some View {
    HStack(spacing: 10) {
      BackButton(monitor: monitor, escape: true).labelStyle(.iconOnly)
      if monitor.screen != .games {
        Circle().fill(monitor.failure != nil ? Palette.error : monitor.task != nil ? Palette.pandan : Palette.muted)
          .frame(width: 8, height: 8)
      }
      Text(status).font(.nextBold(15)).lineLimit(2).minimumScaleFactor(0.75).frame(width: statusWidth, height: 38, alignment: .leading)
        .foregroundStyle(Palette.strong).help(status)
    }
  }

  @ViewBuilder var notice: some View {
    if !monitor.notices.isEmpty {
      VStack(alignment: .leading, spacing: 6) {
        ForEach(monitor.notices, id: \.self) { message in
          Label(message, systemImage: "exclamationmark.triangle").lineLimit(3).help(message)
        }
      }
      .foregroundStyle(Palette.hornbill)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 18)
      .padding(.vertical, 8)
    }
  }

  func position(compact: Bool) -> some View {
    Diagram(position: monitor.position ?? Board.initial, latest: monitor.moves.last?.uci ?? "",
            rotated: monitor.rotated, compact: compact)
  }

  var board: some View {
    position(compact: false).frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  var statusDetails: some View {
    HStack(spacing: 10) {
      if monitor.screen == .board, let last = monitor.last {
        Text(last.packet.label)
        Text(last.clock).font(.digits(14)).fixedSize()
      }
      if monitor.screen == .games { GamesReport(analysis: monitor.analysis, report: monitor.report) }
      Spacer(minLength: 0)
      if monitor.screen == .board && !monitor.boardName.isEmpty {
        Text(monitor.boardName).help(monitor.boardName)
      }
    }
    .foregroundStyle(Palette.muted)
  }

  func statusRows(stacked: Bool) -> some View {
    VStack(spacing: 5) {
      if stacked { statusDetails }
      HStack(spacing: 10) {
        if monitor.screen == .board { RotateButton(monitor: monitor) }
        if stacked { Spacer() } else { statusDetails }
        if monitor.screen == .board, let url = monitor.file {
          FinderButton(folder: url, monitor: monitor).labelStyle(.iconOnly)
        }
        HotkeysButton(hint: true).fixedSize()
      }
    }
  }

  var statusBar: some View {
    ViewThatFits(in: .horizontal) {
      statusRows(stacked: false)
      statusRows(stacked: true)
    }
    .buttonStyle(ControlButtonStyle(bordered: true))
    .foregroundStyle(Palette.pandan)
    .lineLimit(1)
    .padding(16)
    .background(Palette.understory)
  }

  @ViewBuilder func camera(_ layout: GameLayout) -> some View {
    let width = layout.previewWidth(for: previewWidth)
    let height = width * GameLayout.previewRatio
    if monitor.showPreview {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 5) {
          Text(monitor.cameraCaption).font(.nextBold(15))
          if monitor.settingUp {
            Text("Connect to save silent video.").font(.callout).foregroundStyle(Palette.muted)
          }
        }
        .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        Preview(viewfinder: monitor.viewfinder, layout: layout, savedWidth: $previewWidth)
      }
    } else if monitor.beforeFirstMove && !monitor.finishing && (monitor.settingUp || monitor.task != nil) {
      VStack(spacing: 7) {
        Image(systemName: "video.slash").font(.system(size: 22, weight: .regular)).accessibilityHidden(true)
        Text(monitor.cameraCaption).font(.callout).multilineTextAlignment(.center)
      }
      .foregroundStyle(Palette.muted)
      .frame(width: width, height: height)
      .background(Palette.raised, in: RoundedRectangle(cornerRadius: 6))
      .frame(maxWidth: .infinity, alignment: .trailing)
    } else if let status = monitor.cameraStatus, !monitor.finishing {
      Label(status.rawValue, systemImage: "video")
        .font(.nextBold(14)).foregroundStyle(Palette.pandan)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
  }

  var clockView: some View {
    GeometryReader { area in
      let side = min(192, area.size.width * 0.23, area.size.height * 0.27)
      VStack(spacing: 8) {
        MacTime(tenths: monitor.file != nil && monitor.task != nil)
        HStack(alignment: .bottom, spacing: 8) {
          position(compact: true).frame(width: side, height: side)
          Spacer(minLength: 0)
          VStack(alignment: .trailing, spacing: 6) {
            if let status = monitor.cameraStatus, !monitor.finishing {
              Text(status.rawValue).font(.nextBold(14)).foregroundStyle(Palette.pandan)
            }
            if monitor.showPreview {
              Preview(viewfinder: monitor.viewfinder, layout: GameLayout(size: area.size), savedWidth: $previewWidth)
            }
          }
        }
      }
    }
    .padding(.horizontal, 22)
    .padding(.bottom, 18)
  }

  var inspector: some View {
    Group {
      if monitor.settingUp {
        Setup(monitor: monitor, form: $monitor.form).frame(maxHeight: setupHeight)
      } else {
        Scoresheet(moves: monitor.moves.map {
          Turn(san: $0.san, uci: $0.uci, clock: $0.time.clock, monotonic: $0.time.monotonic)
        }, pairing: monitor.pairing)
      }
    }
    .background(Palette.raised)
    .clipShape(RoundedRectangle(cornerRadius: 9))
  }

  var workspace: some View {
    GeometryReader { area in
      let layout = GameLayout(size: area.size)
      let clock = MacTime().frame(height: layout.clockHeight)
      if layout.stacked {
        VStack(spacing: 10) {
          clock
          ScrollViewReader { reader in
            ScrollView {
              VStack(spacing: 14) {
                board.frame(height: min(390, max(190, area.size.height * 0.53))).id("position")
                inspector.frame(height: setupHeight)
                camera(layout)
              }
            }
            .onChange(of: monitor.settingUp) {
              if !monitor.settingUp { reader.scrollTo("position", anchor: .top) }
            }
          }
        }
      } else {
        HStack(spacing: 24) {
          board
          VStack(spacing: 16) {
            clock
            inspector.frame(maxHeight: .infinity, alignment: .top)
            camera(layout)
          }
          .frame(width: layout.inspectorWidth)
        }
      }
    }
    .padding(.horizontal, 20)
    .padding(.bottom, 18)
    .padding(.top, 8)
  }

  var body: some View {
    VStack(spacing: 0) {
      notice
      switch monitor.screen {
      case .clock:
        clockView
      case .games:
        if let game = monitor.review {
          Review(game: game, analysis: monitor.analysis).id(game.issue)
        } else {
          Games(monitor: monitor)
        }
      case .board:
        workspace
      }
      if monitor.screen != .clock { statusBar }
    }
    .toolbar {
      if #available(macOS 26, *) {
        ToolbarItem(placement: .navigation) { navigation }.sharedBackgroundVisibility(.hidden)
        ToolbarSpacer(.flexible, placement: .primaryAction)
      } else {
        ToolbarItem(placement: .navigation) { navigation }
        ToolbarItem { Spacer() }
      }
      ToolbarItemGroup(placement: .primaryAction) { GameActions(monitor: monitor) }
    }
    .buttonBorderShape(.roundedRectangle(radius: 5))
    .sheet(item: $monitor.correcting) { CorrectionForm(monitor: monitor, game: $0) }
    .frame(minWidth: 450, maxWidth: .infinity, minHeight: 370, maxHeight: .infinity)
    .onGeometryChange(for: CGFloat.self) { min($0.size.width, Space.enough) } action: { space.fit($0) }
    .task(id: monitor.previewID) { await monitor.preview(monitor.previewID) }
    .task(id: monitor.showPreview) { await monitor.updatePreview() }
  }
}
