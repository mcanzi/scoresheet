import SwiftUI

struct Scoresheet: View {
  let moves: [Turn]
  let pairing: Pairing?
  var untitled = "Test game"
  var selected: Int?
  var seek: ((Int) -> Void)?

  func player(_ colour: String, _ id: Int?, king: UInt8) -> some View {
    HStack(spacing: 5) {
      Diagram.piece(king).resizable().frame(width: 26, height: 26)
        .background(Palette.board_light, in: RoundedRectangle(cornerRadius: 3))
      Text(id.map { "P\($0)" } ?? colour).font(.nextBold(16)).lineLimit(1)
    }
    .frame(maxWidth: .infinity)
    .accessibilityElement()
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
        }
        .frame(maxWidth: .infinity, minHeight: 58).contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel("\(index.isMultiple(of: 2) ? "White" : "Black"), \(move.label(at: index)), \(move.clock)")
        if let seek {
          Button { seek(index) } label: { label }
            .buttonStyle(.plain)
            .help(move.offset == nil ? "Show this position" : "Show this position and pause the video")
        } else {
          label
        }
      } else {
        Color.clear.frame(height: 58)
      }
    }
    .frame(maxWidth: .infinity)
    .foregroundStyle(active ? Palette.pandan : Palette.strong)
    .highlighted(active)
    .accessibilityAddTraits(active ? .isSelected : [])
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text(pairing.map { "Game \($0.game)" } ?? untitled).sectionHeading(27)
        Spacer()
        Text(moves.count == 1 ? "1 ply" : "\(moves.count) plies").foregroundStyle(Palette.muted)
      }
      .padding(.horizontal, 18)
      .padding(.vertical, seek == nil ? 18 : 8)
      HStack(spacing: 0) {
        Text("No.").frame(width: 48)
        player("White", pairing?.white, king: Board.whiteKing)
        player("Black", pairing?.black, king: Board.blackKing)
      }
      .padding(.vertical, 8)
      .background(Palette.understory)
      if moves.isEmpty {
        Text(seek == nil ? "No moves yet" : "No moves recorded").padding(.top, 24)
        Spacer()
      } else {
        ScrollViewReader { reader in
          ScrollView {
            LazyVStack(spacing: 0) {
              let last = (moves.count - 1) / 2
              ForEach(0...last, id: \.self) { row in
                let i = seek == nil ? last - row : row
                HStack(spacing: 0) {
                  Text(String(i + 1)).font(.digits(15)).foregroundStyle(Palette.muted).frame(width: 48)
                  entry(2 * i)
                  entry(2 * i + 1)
                }
                Divider()
              }
            }
          }
          .onChange(of: selected, initial: true) {
            if seek != nil { reader.scrollTo((selected ?? 0) / 2) }
          }
        }
      }
    }
  }
}
