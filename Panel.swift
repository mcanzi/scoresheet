import SwiftUI

extension View {
  func scoresheetStyle() -> some View {
    font(.custom("AtkinsonHyperlegibleNext-Regular", fixedSize: 16))
      .foregroundStyle(Palette.strong)
      .background(Palette.floor)
      .preferredColorScheme(.dark)
      .toolbarBackground(Palette.floor, for: .windowToolbar)
      .toolbarBackground(.visible, for: .windowToolbar)
  }
}

extension Font {
  static func heading(_ size: CGFloat) -> Font { .custom("ThemeSerif-Bold", fixedSize: size) }
  static func nextBold(_ size: CGFloat) -> Font { .custom("AtkinsonHyperlegibleNext-Bold", fixedSize: size) }
  static func digits(_ size: CGFloat) -> Font { .custom("AtkinsonHyperlegibleMono-Regular", fixedSize: size) }
}

struct MacTime: View {
  var body: some View {
    GeometryReader { area in
      TimelineView(.periodic(from: Date(timeIntervalSince1970: 0), by: 1)) { _ in
        let now = Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).time(includingFractionalSeconds: false))
        Text("\(now.dropLast(2))\(Text(now.suffix(2)).foregroundColor(Palette.pandan))")
          .font(.custom("AtkinsonHyperlegibleMono-Bold", fixedSize: min(area.size.width / 4.84, area.size.height)))
          .lineLimit(1)
          .minimumScaleFactor(0.6)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .accessibilityLabel("Mac time \(now)")
      }
    }
  }
}

struct Preview: View {
  @ObservedObject var viewfinder: Viewfinder

  var body: some View {
    if let frame = viewfinder.frame {
      Image(decorative: frame, scale: 1)
        .resizable()
        .scaledToFit()
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .accessibilityLabel("Live camera preview")
    } else {
      ProgressView("Opening camera…")
    }
  }
}

struct Panel: View {
  @ObservedObject var monitor: Monitor
  private let setupHeight: CGFloat = 368

  var status: String {
    if monitor.finishing { return "Saving video…" }
    if let game = monitor.review { return game.pairing?.label ?? game.start }
    if monitor.screen == .games { return "Recorded games" }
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
      Text(status).font(.nextBold(15)).lineLimit(2).frame(maxWidth: 250, alignment: .leading)
        .foregroundStyle(Palette.strong).help(status)
    }
  }

  @ViewBuilder var notice: some View {
    if let message = monitor.folderError ?? monitor.failure ?? (monitor.task != nil ? monitor.cameraError : nil) {
      Label(message, systemImage: "exclamationmark.triangle")
        .foregroundStyle(Palette.hornbill)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
    }
  }

  var board: some View {
    VStack(spacing: 0) {
      Diagram(position: monitor.position ?? Board.initial, latest: monitor.moves.last?.uci ?? "", rotated: monitor.rotated)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      HStack(spacing: 10) {
        RotateButton(monitor: monitor).frame(minHeight: 28)
        if let last = monitor.last {
          Text(last.packet.label).lineLimit(1)
          Text(last.clock).font(.digits(14))
        }
        Spacer(minLength: 4)
        if !monitor.boardName.isEmpty { Text(monitor.boardName).lineLimit(1).help(monitor.boardName) }
        if let url = monitor.file { FinderButton(folder: url, monitor: monitor).labelStyle(.iconOnly) }
      }
      .buttonStyle(.borderless)
      .font(.callout)
      .foregroundStyle(Palette.muted)
      .padding(.horizontal, 8)
      .frame(height: 32)
    }
  }

  @ViewBuilder func camera(_ layout: GameLayout) -> some View {
    let width = layout.previewWidth
    let height = width * 9 / 16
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
        Preview(viewfinder: monitor.viewfinder).frame(width: width, height: height)
      }
    } else if monitor.beforeFirstMove && !monitor.finishing && (monitor.settingUp || monitor.task != nil) {
      VStack(spacing: 7) {
        Image(systemName: "video.slash").font(.system(size: 22, weight: .regular))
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

  var inspector: some View {
    Group {
      if monitor.settingUp {
        Setup(monitor: monitor, form: $monitor.form).frame(maxHeight: setupHeight)
      } else {
        Scoresheet(moves: monitor.moves.map { Turn(san: $0.san, clock: $0.time.clock) }, pairing: monitor.pairing)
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
        MacTime().padding(.horizontal, 22)
        if let status = monitor.cameraStatus {
          Text(status.rawValue).foregroundStyle(Palette.pandan).padding(.bottom, 10)
        }
      case .games:
        if let game = monitor.review {
          Review(game: game)
        } else {
          Games(monitor: monitor)
        }
      case .board:
        workspace
      }
    }
    .toolbar {
      if #available(macOS 26, *) {
        ToolbarItem(placement: .navigation) { navigation }.sharedBackgroundVisibility(.hidden)
        ToolbarSpacer(.flexible, placement: .primaryAction)
      } else {
        ToolbarItem(placement: .navigation) { navigation }
        ToolbarItem { Spacer() }
      }
      ToolbarItem(placement: .primaryAction) {
        HStack(spacing: 16) { GameActions(monitor: monitor) }
          .labelStyle(.iconOnly)
      }
    }
    .buttonBorderShape(.roundedRectangle(radius: 5))
    .tint(Palette.pandan)
    .frame(minWidth: 450, maxWidth: .infinity, minHeight: 370, maxHeight: .infinity)
    .scoresheetStyle()
    .task(id: monitor.previewID) { await monitor.preview(monitor.previewID) }
  }
}
