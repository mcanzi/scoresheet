import SwiftUI

struct Diagram: View {
  private static let images = Board.pieces[1...12].map { piece in
    let name = (piece == piece.uppercased() ? "w" : "b") + piece.uppercased()
    let url = Bundle.main.url(forResource: name, withExtension: "png")!
    return Image(nsImage: NSImage(contentsOf: url)!)
  }

  static func piece(_ value: UInt8) -> Image { images[Int(value) - 1] }

  static func orientation(_ rotated: Bool) -> String {
    rotated ? "Black at the bottom" : "White at the bottom"
  }

  let position: [UInt8]
  let latest: String
  let rotated: Bool
  var compact = false

  private func squareIndex(_ cell: Int) -> Int { rotated ? 63 - cell : cell }

  func spokenRank(_ row: Int) -> String {
    let names = ["pawn", "rook", "knight", "bishop", "king", "queen"]
    let rank = Board.name(squareIndex(row * 8)).suffix(1)
    let pieces = (0..<8).compactMap { column -> String? in
      let index = squareIndex(row * 8 + column)
      let value = Int(position[index])
      guard value != 0 else { return nil }
      let square = Board.name(index)
      if value > Self.images.count { return "\(Board.pieces[value]) \(square)" }
      let colour = value <= names.count ? "White" : "Black"
      return "\(colour) \(names[(value - 1) % names.count]) \(square)"
    }
    return "Rank \(rank), " + (pieces.isEmpty ? "empty" : pieces.joined(separator: ", "))
  }

  var body: some View {
    GeometryReader { area in
      let width = compact ? min(area.size.width, area.size.height) : Board.displaySide(in: area.size)
      let side = width / 8
      let images = Self.images
      Canvas { context, _ in
        for cell in 0..<64 {
          let index = squareIndex(cell)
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
            let mark = Board.name(squareIndex(i * 9))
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
    .accessibilityRepresentation {
      VStack(spacing: 0) {
        ForEach(0..<8, id: \.self) { row in
          Text(spokenRank(row))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .contain)
        }
      }
      .accessibilityElement(children: .contain)
      .accessibilityLabel("Board position, \(Self.orientation(rotated))")
    }
  }
}

struct Splash: View {
  static let duration = 2.4
  let progress: Double

  static func origin(for size: CGSize, on screen: CGRect) -> CGPoint {
    CGPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2)
  }

  private var offset: CGPoint {
    let radius = 16.0
    let straight = 26 - radius / sqrt(2)
    let side = progress * 4
    let travel = (side - floor(side) - 0.5) * (2 * straight + .pi * radius / 2)
    let line = min(straight, max(-straight, travel))
    let angle = (travel - line) / radius
    let point = CGPoint(x: -line - radius * sin(angle), y: straight + radius * cos(angle))
    return point.applying(CGAffineTransform(rotationAngle: floor(side) * .pi / 2))
  }

  var body: some View {
    let point = offset
    HStack(spacing: 24) {
      ZStack {
        Palette.board_dark
        ForEach([Board.whiteKing, Board.blackKing], id: \.self) { king in
          let sign = king == Board.whiteKing ? -1.0 : 1.0
          Palette.board_light.frame(width: 52, height: 52).offset(x: sign * 26, y: sign * 26)
          Diagram.piece(king).resizable().frame(width: 46, height: 46)
            .offset(x: sign * point.x, y: sign * point.y)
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
