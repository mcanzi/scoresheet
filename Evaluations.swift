import SwiftUI

extension GraphicsContext {
  mutating func drawShare(of white: Path, evaluated: CGFloat, in size: CGSize) {
    clip(to: Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 3))
    if evaluated < size.width {
      var hatch = Path()
      for x in stride(from: -size.height, to: size.width, by: 6) {
        hatch.move(to: CGPoint(x: x, y: size.height))
        hatch.addLine(to: CGPoint(x: x + size.height, y: 0))
      }
      stroke(hatch, with: .color(Palette.vine), lineWidth: 1.5)
    }
    fill(Path(CGRect(x: 0, y: 0, width: evaluated, height: size.height)), with: .color(Palette.board_dark))
    fill(white, with: .color(Palette.board_light))
    drawLine(CGRect(x: 0, y: size.height / 2 - 0.5, width: evaluated, height: 1), over: white)
  }

  func drawLine(_ line: CGRect, over white: Path) {
    fill(Path(line), with: .color(Palette.board_light))
    var inside = self
    inside.clip(to: white)
    inside.fill(Path(line), with: .color(Palette.board_dark))
  }
}

struct EvaluationBar: View {
  static let width: CGFloat = 16
  let share: Double?

  var body: some View {
    Canvas { context, size in
      let height = size.height * (share ?? 0)
      context.drawShare(of: Path(CGRect(x: 0, y: size.height - height, width: size.width, height: height)),
                        evaluated: share == nil ? 0 : size.width, in: size)
    }
    .evaluationRim()
    .accessibilityHidden(true)
  }
}

extension View {
  func evaluationRim() -> some View {
    padding(2.5)
      .background(Palette.floor, in: RoundedRectangle(cornerRadius: 5))
      .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Palette.muted, lineWidth: 1) }
  }

  func evaluationBar(_ share: Double?, visible: Bool, compact: Bool) -> some View {
    padding(.trailing, visible && compact ? EvaluationBar.width + 10 : 0)
      .overlay(alignment: .topLeading) {
        if visible {
          GeometryReader { area in
            let board = compact ? area.size.height : Board.displaySide(in: CGSize(width: area.size.height, height: area.size.height))
            EvaluationBar(share: share)
              .frame(width: EvaluationBar.width, height: board)
              .position(x: (area.size.height + board + EvaluationBar.width) / 2 + 10, y: area.size.height / 2)
          }
        }
      }
  }
}

struct EvaluationGraph: View {
  private final class Pointer: ObservableObject {
    @Published var index: Int?
    var dragged: Int?
  }

  let turns: [Turn]
  let selected: Int?
  let label: (Int) -> String
  let seek: (Int) -> Void
  @StateObject private var pointer = Pointer()

  static func index(at x: Double, width: Double, count: Int) -> Int {
    min(count - 1, max(0, Int(x / width * Double(count))))
  }

  var body: some View {
    let shares = turns.enumerated().prefix { $0.element.evaluation != nil }.map { $0.element.evaluation!.share(after: $0.offset) }
    GeometryReader { area in
      let step = area.size.width / CGFloat(max(1, turns.count))
      let height = area.size.height
      Canvas { context, size in
        let width = step * CGFloat(shares.count)
        var path = Path()
        if let first = shares.first, let last = shares.last {
          path.move(to: CGPoint(x: 0, y: height))
          path.addLine(to: CGPoint(x: 0, y: height * (1 - first)))
          for (index, share) in shares.enumerated() {
            path.addLine(to: CGPoint(x: step * (CGFloat(index) + 0.5), y: height * (1 - share)))
          }
          path.addLine(to: CGPoint(x: width, y: height * (1 - last)))
          path.addLine(to: CGPoint(x: width, y: height))
        }
        context.drawShare(of: path, evaluated: width, in: size)
        if let index = pointer.index {
          let line = CGRect(x: step * (CGFloat(index) + 0.5) - 0.5, y: 0, width: 1, height: height)
          if index < shares.count { context.drawLine(line, over: path) }
          else { context.fill(Path(line), with: .color(Palette.strong)) }
        }
        if let selected {
          let x = step * (CGFloat(selected) + 0.5)
          for (width, colour) in [(5.0, Palette.board_dark), (3.0, Palette.board_last)] {
            context.fill(Path(CGRect(x: x - width / 2, y: 0, width: width, height: height)), with: .color(colour))
          }
        }
      }
      .contentShape(Rectangle())
      .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
        let index = Self.index(at: drag.location.x, width: area.size.width, count: turns.count)
        pointer.index = index
        if index != pointer.dragged { seek(index) }
        pointer.dragged = index
      }.onEnded { _ in pointer.dragged = nil })
      .onContinuousHover { phase in
        if case .active(let point) = phase {
          pointer.index = Self.index(at: point.x, width: area.size.width, count: turns.count)
        } else {
          pointer.index = nil
        }
      }
      .overlay {
        if let index = pointer.index {
          Text("\(label(index))  \(turns[index].evaluation?.label ?? "Not analysed")")
            .font(.digits(12)).foregroundStyle(Palette.strong)
            .fixedSize()
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Palette.raised, in: RoundedRectangle(cornerRadius: 4))
            .position(x: min(max(90, step * (CGFloat(index) + 0.5)), max(90, area.size.width - 90)), y: -14)
            .allowsHitTesting(false)
        }
      }
    }
    .evaluationRim()
    .accessibilityElement()
    .accessibilityLabel("Evaluation graph")
    .accessibilityValue(selected.map { "\(label($0)), \(turns[$0].evaluation?.spoken ?? "not analysed")" } ?? "Start")
  }
}
