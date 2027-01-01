"""Check the Swift sources, the generated palette and the build inputs."""
import argparse
import re
import tokenize
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--check", action="store_true")
args = parser.parse_args()
make = Path("Makefile").read_text(encoding="utf-8")
files = sorted([*Path().glob("*.swift"), *Path("tests").glob("*.swift")])
swift = {file: file.read_text(encoding="utf-8") for file in files}
code = "\n".join(swift.values())
problems = []
blocks = {}
for path, source in swift.items():
    if path.parent == Path(".") and path.name not in make:
        problems.append(f"Missing build input {path}")
    if re.search(r"(?<!:)//|/\*|#[A-Fa-f0-9]{6}\b|Color\(red:", source):
        problems.append(f"Check comments or inline colours in {path}")
    if path.name != "Hotkeys.swift" and "keyboardShortcut(" in source:
        problems.append(f"Move the shortcut in {path} to Hotkey")
    lines = [(i, s.strip()) for i, s in enumerate(source.splitlines(), 1) if len(s.strip()) > 10]
    for i, (n, _) in enumerate(lines[:-2]):
        key = tuple(line for _, line in lines[i:i + 3])
        blocks.setdefault(key, []).append(f"{path}:{n}")
for block, locations in blocks.items():
    if len(locations) > 1:
        problems.append(f"Repeated at {', '.join(locations)}\n" + "\n".join(block))

for path in sorted(Path().glob("*.py")):
    with path.open("rb") as file:
        for token in tokenize.tokenize(file.readline):
            if token.type == tokenize.COMMENT:
                problems.append(f"Comment in {path}:{token.start[0]}")
system = ("applicationShouldTerminate", "viewDidMoveToWindow", "makeNSView", "updateNSView", "makeBody",
          "forwardingTarget")
for name in re.findall(r"\bfunc (\w+)\(", code):
    if not name.startswith(system) and len(re.findall(rf"\b{name}\b", code)) == 1:
        problems.append(f"Unused function {name}")
assets = Path("assets.py").read_text(encoding="utf-8")
palette = set(re.search(r'for name in "([^"]+)"\.split\(\)', assets)[1].replace("-", "_").split())
used = set(re.findall(r"Palette\.(\w+)", code))
for colour in sorted((palette | {"alpha"}) ^ used):
    problems.append(f"Unused or missing palette entry {colour}")
for path in sorted(Path("tatiana").glob("*.svg")) + [Path("Info.plist")]:
    if "<!--" in path.read_text(encoding="utf-8"):
        problems.append(f"XML comment in {path}")
print(f"Checked {len(files)} Swift sources and {len(palette)} palette entries")
for problem in problems:
    print(problem)
if args.check and problems:
    raise SystemExit(1)
