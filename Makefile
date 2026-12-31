name = Scoresheet
app = $(name).app
bundle = $(app)/Contents
binary = $(bundle)/MacOS/$(name)
system = apple-macosx14.0
arch = $(shell uname -m)
version = $(shell plutil -extract CFBundleShortVersionString raw Info.plist)
release = $(name)-$(version).zip
zip = ditto -c -k --norsrc --keepParent "$(app)"
identity = -
profile = scoresheet
compiler = swiftc -swift-version 6 -j $(shell sysctl -n hw.ncpu) -warnings-as-errors -module-cache-path .build/modules -framework AVKit
reader = Board.swift Reader.swift Log.swift History.swift Game.swift RecordingSettings.swift Export.swift Engine.swift Analysis.swift
logic = $(reader) Video.swift Camera.swift Monitor.swift GameForm.swift
views = Controls.swift Correction.swift Diagram.swift Evaluations.swift Games.swift Hotkeys.swift Panel.swift Preferences.swift Review.swift Setup.swift Scoresheet.swift .build/Palette.swift

.PHONY: build test bundle release

build: .build/chess.js
	rm -rf "$(app)"
	mkdir -p "$(bundle)/MacOS" "$(bundle)/Resources"
	python3 assets.py "$(bundle)/Resources"
	cp Info.plist "$(bundle)"
	cp .build/chess.js LICENSE tatiana/*.txt resources/*.ttf resources/*.woff2 resources/*.txt "$(bundle)/Resources"
	for arch in arm64 x86_64; do \
	  $(compiler) -target $$arch-$(system) -O $(logic) $(views) App.swift -o .build/$(name)-$$arch || exit 1; \
	  otool -L .build/$(name)-$$arch | grep -q '/AVKit.framework/' || exit 1; \
	done
	lipo -create .build/$(name)-arm64 .build/$(name)-x86_64 -output "$(binary)"
	codesign --force --options runtime --entitlements $(name).entitlements --timestamp$(if $(filter -,$(identity)),=none) --sign "$(identity)" "$(app)"
	codesign --verify --strict "$(app)"

bundle: build
	$(zip) "$(name).zip"

release:
	@test "$(identity)" != "-" || { echo 'Name the certificate: make release identity="Developer ID Application: Name (Team)"'; exit 1; }
	$(MAKE) build identity="$(identity)"
	$(zip) .build/upload.zip
	xcrun notarytool submit .build/upload.zip --keychain-profile "$(profile)" --wait
	xcrun stapler staple "$(app)"
	spctl --assess --type execute --verbose "$(app)"
	$(zip) "$(release)"

.build/chess.js: resources/chess.js
	mkdir -p .build
	cp "$<" "$@"

test: .build/chess.js
	python3 inventory.py --check
	python3 assets.py .build
	$(compiler) -target $(arch)-$(system) $(logic) $(views) tests/*.swift -o .build/check
	for group in games engine board; do arch -$(arch) .build/check $$group & groups="$$groups $$!"; done; \
	for group in $$groups; do wait $$group || failed=1; done; test -z "$$failed"
