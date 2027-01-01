import re
import struct
import subprocess
import sys
from base64 import b64encode
from pathlib import Path

target = Path(sys.argv[1])
palette = Path("resources/palette.css").read_text(encoding="utf-8")
colours, day = (dict(re.findall(r"--([\w-]+):\s*#([\da-f]{6});", block))
                for block in palette.split('[data-sky="day"]'))


def swatch(value):
    """Write an sRGB colour for AppKit."""
    channels = ", ".join(f"{key}: {level}/255" for key, level in zip(("srgbRed", "green", "blue"), bytes.fromhex(value)))
    return f"NSColor({channels}, alpha: 1)"


def blend(first, second, weight):
    """Mix two night colours in sRGB for the board and its icon."""
    a, b = (bytes.fromhex(colours[name]) for name in (first, second))
    return bytes(round(x * weight + y * (1 - weight)) for x, y in zip(a, b)).hex()


colours["board-light"] = blend("leaf", "comment", 0.55)
colours["board-dark"] = blend("moss", "vine", 0.55)
colours["muted"] = blend("muted", "mist", 0.6)
pieces = {piece.stem: piece for piece in Path("tatiana").glob("*.svg")}
expected = {side + kind for side in "wb" for kind in "KQRBNP"}
if set(pieces) != expected:
    raise ValueError(f"Check the Tatiana pieces: {sorted(expected ^ set(pieces))}")


def render(source, destination, width):
    """Render a vector asset at the exact pixel size required by macOS."""
    subprocess.run(["rsvg-convert", "-w", str(width), "-o", destination, source], check=True)


for name, piece in sorted(pieces.items()):
    render(piece, target / (name + ".png"), 320)

logo = Path(".build/Board.svg")
kings = [b64encode(pieces[side + "K"].read_bytes()).decode("ascii") for side in "wb"]
logo.write_text(f"""<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 1024 1024">
<clipPath id="board"><rect x="100" y="100" width="824" height="824" rx="182"/></clipPath>
<g clip-path="url(#board)">
<rect width="1024" height="1024" fill="#{colours['board-dark']}"/>
<path d="M100 100h412v412H100zM512 512h412v412H512z" fill="#{colours['board-light']}"/>
<image x="124" y="124" width="364" height="364" xlink:href="data:image/svg+xml;base64,{kings[0]}"/>
<image x="536" y="536" width="364" height="364" xlink:href="data:image/svg+xml;base64,{kings[1]}"/>
</g></svg>""", encoding="utf-8")
icons = bytearray()
for size, codes in [(16, ["icp4"]), (32, ["ic11", "icp5"]), (64, ["ic12"]), (128, ["ic07"]),
                    (256, ["ic13", "ic08"]), (512, ["ic14", "ic09"]), (1024, ["ic10"])]:
    png = logo.with_suffix(".png")
    render(logo, png, size)
    data = png.read_bytes()
    for code in codes:
        icons.extend(struct.pack(">4sI", code.encode(), len(data) + 8) + data)
(target / "Board.icns").write_bytes(struct.pack(">4sI", b"icns", len(icons) + 8) + icons)

with Path(".build/Palette.swift").open("w", encoding="utf-8") as file:
    print("""import SwiftUI

enum Palette {
  private static func adaptive(_ dark: NSColor, _ light: NSColor) -> Color {
    Color(nsColor: NSColor(name: nil) { appearance in
      appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
    })
  }""", file=file)
    for name in "floor understory raised vine strong muted mist pandan hornbill error board-light board-dark board-last".split():
        dark = swatch(colours[name])
        value = f"Color(nsColor: {dark})" if name.startswith("board-") else f"adaptive({dark}, {swatch(day[name])})"
        print(f'  static let {name.replace("-", "_")} = {value}', file=file)
    alpha = re.search(r"--board-last-alpha:\s*([\d.]+);", palette)[1]
    print(f"  static let alpha = {alpha}\n}}", file=file)
