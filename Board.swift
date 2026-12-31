import Foundation

struct BoardError: LocalizedError {
  let message: String
  var errorDescription: String? { message }
}

struct Packet {
  let bytes: [UInt8]
  let square: String
  let piece: String

  var label: String {
    switch bytes[0] {
    case 0x86: "Position"
    case 0x8e: piece == "." ? "\(square) empty" : "\(square)  \(piece)"
    case 0x93: String(format: "Firmware %d.%02d", bytes[3], bytes[4])
    default: String(format: "Message %02X", bytes[0])
    }
  }
}

struct Board {
  static let initial: [UInt8] = [8, 9, 10, 12, 11, 10, 9, 8] + Array(repeating: 7, count: 8)
    + Array(repeating: 0, count: 32) + Array(repeating: 1, count: 8) + [2, 3, 4, 6, 5, 4, 3, 2]
  static let pieces = Array(".PRNBKQprnbkq=+-").map(String.init)
  static let whiteKing: UInt8 = 5
  static let blackKing: UInt8 = 11
  static func isKing(_ piece: UInt8) -> Bool { piece == whiteKing || piece == blackKing }
  static func isLight(_ index: Int) -> Bool { (index / 8 + index % 8).isMultiple(of: 2) }
  static func displaySide(in size: CGSize) -> CGFloat { min(size.width, size.height) * 0.85 }
  private var pending = [UInt8]()
  private var size = 0
  private(set) var position: [UInt8]?

  static func name(_ index: Int) -> String {
    String(UnicodeScalar(97 + index % 8)!) + String(8 - index / 8)
  }

  var incomplete: Bool { !pending.isEmpty }

  mutating func receive(_ byte: UInt8) throws -> Packet? {
    guard (byte >= 128) == pending.isEmpty else {
      throw BoardError(message: "Invalid DGT message boundary.")
    }
    pending.append(byte)
    if pending.count == 3 {
      size = Int(pending[1]) * 128 + Int(pending[2])
      let expected = [0x86: 67, 0x8e: 5, 0x93: 5][Int(pending[0])]
      guard size >= 3, expected == nil || size == expected else {
        throw BoardError(message: "Invalid DGT message length \(size).")
      }
    }
    guard pending.count == size else { return nil }
    defer {
      pending = []
      size = 0
    }
    var square = ""
    var piece = ""
    switch pending[0] {
    case 0x86:
      let cells = pending.dropFirst(3)
      guard cells.allSatisfy({ $0 < Self.pieces.count }) else {
        throw BoardError(message: "Unknown piece in the DGT position.")
      }
      position = Array(cells)
    case 0x8e:
      let index = Int(pending[3])
      let code = pending[4]
      guard index < 64, code < Self.pieces.count else {
        throw BoardError(message: "Invalid square or piece in a DGT update.")
      }
      position?[index] = code
      square = Self.name(index)
      piece = Self.pieces[Int(code)]
    default: break
    }
    return Packet(bytes: pending, square: square, piece: piece)
  }
}
