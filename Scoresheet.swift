import SwiftUI

struct Scoresheet: View {
  let moves: [Turn]
  let pairing: Pairing?
  var selected: Int?
  var seek: ((Int) -> Void)?

  func player(_ colour: String, _ id: Int?, king: UInt8) -> some View {
    HStack(spacing: 5) {
      Diagram.images[Int(king) - 1].resizable().frame(width: 26, height: 26)
        .background(Palette.board_light, in: RoundedRectangle(cornerRadius: 3))
      Text(id.map { "P\($0)" } ?? colour).font(.nextBold(16)).lineLimit(1)
    }
    .frame(maxWidth: .infinity)
    .accessibilityLabel(colour + (id.map { " P\($0)" } ?? ""))
  }

  func entry(_ index: Int) -> some View {
    let active = seek == nil ? index == moves.count - 1 : selected == index
    return Group {
      if index < moves.count {
        let move = moves[index]
        let label = VStack(spacing: 3) {
          Text(move.san).font(.heading(20))
          Text(move.clock).font(.digits(13))
        }.frame(maxWidth: .infinity, minHeight: 58).contentShape(Rectangle())
        if let seek {
          Button { seek(index) } label: { label }
            .buttonStyle(.plain)
            .disabled(move.offset == nil)
            .help(move.offset == nil ? "Outside the recording" : "Show this move in the video")
        } else {
          label
        }
      } else {
        Color.clear.frame(height: 58)
      }
    }
    .frame(maxWidth: .infinity)
    .foregroundStyle(active ? Palette.pandan : Palette.strong)
    .background(active ? Palette.pandan.opacity(0.10) : .clear)
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text(pairing.map { "Game \($0.game)" } ?? "Test game")
          .font(.heading(27)).foregroundStyle(Palette.pandan)
        Spacer()
        Text(moves.count == 1 ? "1 ply" : "\(moves.count) plies").foregroundStyle(Palette.muted)
      }
      .padding(18)
      HStack(spacing: 0) {
        Text("No.").frame(width: 48)
        player("White", pairing?.white, king: Board.whiteKing)
        player("Black", pairing?.black, king: Board.blackKing)
      }
      .padding(.vertical, 8)
      .background(Palette.understory)
      if moves.isEmpty {
        Text("No moves recorded").padding(.top, 24)
        Spacer()
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach((0...((moves.count - 1) / 2)).reversed(), id: \.self) { i in
              HStack(spacing: 0) {
                Text(String(i + 1)).font(.digits(15)).foregroundStyle(Palette.muted).frame(width: 48)
                entry(2 * i)
                entry(2 * i + 1)
              }
              Divider()
            }
          }
        }
      }
    }
  }
}

struct FinderButton: View {
  let folder: URL
  let monitor: Monitor
  var body: some View {
    Button {
      if !NSWorkspace.shared.open(folder) {
        monitor.failure = "Could not open \(folder.lastPathComponent) in Finder."
      }
    } label: {
      Label("Finder", systemImage: "folder")
    }
    .help("Open \(folder.lastPathComponent) in Finder")
  }
}

struct Games: View {
  @ObservedObject var monitor: Monitor

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text(monitor.games.count == 1 ? "1 game" : "\(monitor.games.count) games").font(.heading(26))
        Spacer()
        if !monitor.games.isEmpty { FinderButton(folder: monitor.settings.root, monitor: monitor) }
      }
      .padding(20)
      if monitor.games.isEmpty {
        Text("No games recorded.").padding(20)
        Spacer()
      } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(monitor.games, id: \.folder) { game in
              Divider()
              HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                  HStack(spacing: 14) {
                    if !game.start.isEmpty {
                      Text(game.start.dropFirst(11).prefix(8)).font(.digits(21))
                      Text(game.start.prefix(10)).foregroundStyle(Palette.muted)
                    } else {
                      Text(game.folder.lastPathComponent).textSelection(.enabled)
                    }
                    Text(game.outcome?.label ?? "No result").font(.nextBold(16)).foregroundStyle(Palette.pandan)
                  }
                  if let pairing = game.pairing { Text(pairing.label) }
                  let details = [game.event, game.venue].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                  if !details.isEmpty { Text(details).lineLimit(1).help(details) }
                  if let name = game.board { Text(name).lineLimit(1).foregroundStyle(Palette.muted) }
                  if !game.opening.isEmpty || game.issue == nil {
                    Text(game.opening.isEmpty ? "No moves recorded" : game.opening)
                      .font(.heading(19))
                  }
                  if let issue = game.issue { Text(issue).foregroundStyle(Palette.hornbill) }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 10) {
                  if game.hasVideo {
                    Button("Review", systemImage: "play.rectangle") { monitor.review = game }
                  }
                  FinderButton(folder: game.folder, monitor: monitor)
                }
              }
              .padding(.horizontal, 20)
              .padding(.vertical, 16)
              .background(game.folder == monitor.file ? Palette.pandan.opacity(0.07) : .clear)
            }
          }
        }
      }
    }
  }
}
