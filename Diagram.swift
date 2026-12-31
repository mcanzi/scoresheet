import SwiftUI

struct Diagram: View {
  private static let images = Board.pieces[1...12].map { piece in
    let name = (piece == piece.uppercased() ? "w" : "b") + piece.uppercased()
    let url = Bundle.main.url(forResource: name, withExtension: "png")!
    return Image(nsImage: NSImage(contentsOf: url)!)
  }

  static func piece(_ value: UInt8) -> Image { images[Int(value) - 1] }

  let position: [UInt8]
  let latest: String
  let rotated: Bool
  var compact = false

  var body: some View {
    GeometryReader { area in
      let width = compact ? min(area.size.width, area.size.height) : Board.displaySide(in: area.size)
      let side = width / 8
      let images = Self.images
      Canvas { context, _ in
        for cell in 0..<64 {
          let index = rotated ? 63 - cell : cell
          let row = cell / 8
          let col = cell % 8
          let rect = CGRect(x: CGFloat(col) * side, y: CGFloat(row) * side, width: side, height: side)
          let light = Board.isLight(index)
          let square = Board.name(index)
          let path = Path(rect)
          context.fill(path, with: .color(light ? Palette.board_light : Palette.board_dark))
          if latest.contains(square) {
            context.fill(path, with: .color(Palette.board_last.opacity(Palette.alpha)))
          }
          let value = position[index]
          if value != 0 {
            if value <= images.count {
              context.draw(images[Int(value) - 1], in: rect)
            } else {
              context.draw(Text(Board.pieces[Int(value)]).font(.nextBold(side / 2)), at: CGPoint(x: rect.midX, y: rect.midY))
            }
          }
        }
      }
      .frame(width: width, height: width)
      .clipShape(RoundedRectangle(cornerRadius: 5))
      .position(x: area.size.width / 2, y: area.size.height / 2)
      if !compact {
        Canvas { context, size in
          let edge = CGPoint(x: (size.width - width) / 2, y: (size.height - width) / 2)
          let font = Font.digits(min(17, max(10, side * 0.20)))
          let gap = min(18, width * 0.045)
          for i in 0..<8 {
            let mark = Board.name((rotated ? 7 - i : i) * 9)
            let mid = side * (CGFloat(i) + 0.5)
            context.draw(Text(mark.suffix(1)).font(font).foregroundColor(Palette.muted),
              at: CGPoint(x: edge.x - gap, y: edge.y + mid))
            context.draw(Text(mark.prefix(1)).font(font).foregroundColor(Palette.muted),
              at: CGPoint(x: edge.x + mid, y: edge.y + width + gap))
          }
        }
      }
    }
    .aspectRatio(1, contentMode: .fit)
    .accessibilityLabel("Board position")
  }
}

struct Splash: View {
  static let duration = 2.4
  let progress: Double

  var body: some View {
    let angle = 2 * Double.pi * (progress == 1 ? 0 : progress * progress * (3 - 2 * progress))
    let radius = 26 * (1 + (sqrt(2) - 1) * pow(cos(2 * angle), 2))
    HStack(spacing: 24) {
      ZStack {
        Palette.board_dark
        ForEach([Board.whiteKing, Board.blackKing], id: \.self) { king in
          let sign = king == Board.whiteKing ? -1.0 : 1.0
          let distance = sign * radius
          Palette.board_light.frame(width: 52, height: 52).offset(x: sign * 26, y: sign * 26)
          Diagram.piece(king).resizable().frame(width: 46, height: 46)
            .offset(x: distance * cos(angle + .pi / 4), y: distance * sin(angle + .pi / 4))
            .zIndex(1)
        }
      }
      .frame(width: 104, height: 104)
      .clipShape(RoundedRectangle(cornerRadius: 23, style: .circular))
      .accessibilityHidden(true)
      Text("Scoresheet").font(.heading(46)).foregroundStyle(Palette.pandan)
    }
    .frame(width: 560, height: 230)
  }
}
