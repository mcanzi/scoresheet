name = Scoresheet
app = $(name).app
bundle = $(app)/Contents
compiler = swiftc -swift-version 6 -warnings-as-errors -module-cache-path .build/modules -target arm64-apple-macosx14.0
reader = Board.swift Reader.swift Log.swift History.swift Game.swift RecordingSettings.swift
logic = $(reader) Video.swift Camera.swift Monitor.swift GameForm.swift

.PHONY: build test bundle

build: .build/chess.js
	mkdir -p "$(bundle)/MacOS" "$(bundle)/Resources"
	python3 assets.py "$(bundle)/Resources"
	cp Info.plist "$(bundle)"
	cp .build/chess.js tatiana/*.txt resources/*.ttf resources/*.woff2 resources/*.txt "$(bundle)/Resources"
	$(compiler) -O -framework AVKit $(logic) App.swift Controls.swift Panel.swift Preferences.swift Review.swift Setup.swift Scoresheet.swift .build/Palette.swift -o "$(bundle)/MacOS/$(name)"
	otool -L "$(bundle)/MacOS/$(name)" | grep -q '/AVKit.framework/'
	codesign --force --sign - "$(app)"

bundle: build
	ditto -c -k --keepParent "$(app)" "$(name).zip"

.build/chess.js: resources/chess.js
	mkdir -p .build
	cp "$<" "$@"

test: .build/chess.js
	python3 inventory.py --check
	$(compiler) $(logic) tests/*.swift -o .build/check
	.build/check
