APP = build/FastPhotoViewer.app
SWIFT = swiftc -O -module-cache-path build/modules
all: $(APP)/Contents/MacOS/FastPhotoViewer

$(APP)/Contents/MacOS/FastPhotoViewer: Sources/*.swift Info.plist Makefile build/AppIcon.icns
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp build/AppIcon.icns $(APP)/Contents/Resources/
	cp Info.plist $(APP)/Contents/
	$(SWIFT) -target $(shell uname -m)-apple-macosx14.0 Sources/*.swift -o $@
	codesign --force --sign - $(APP)

test:
	mkdir -p build
	$(SWIFT) Sources/Library.swift Sources/Decoder.swift Sources/Cache.swift Sources/Trash.swift Tests/main.swift -o build/check
	build/check

benchmark:
	@test -n "$(DIR)" || { echo "Set DIR to a photo folder"; exit 1; }
	mkdir -p build
	$(SWIFT) Sources/Library.swift Sources/Decoder.swift Sources/Cache.swift Tests/Benchmark/main.swift -o build/benchmark
	build/benchmark "$(DIR)"

test-navigation:
	mkdir -p build
	$(SWIFT) $(filter-out Sources/main.swift,$(wildcard Sources/*.swift)) Tests/Navigation/main.swift -o build/check-navigation
	build/check-navigation

build/AppIcon.icns: Assets/AppIcon.png
	mkdir -p build/AppIcon.iconset
	@set -e; for s in 16 32 128 256 512; do \
		sips -z $$s $$s $< --out build/AppIcon.iconset/icon_$${s}x$${s}.png >/dev/null; \
		d=$$((s*2)); sips -z $$d $$d $< --out build/AppIcon.iconset/icon_$${s}x$${s}@2x.png >/dev/null; \
	done
	iconutil -c icns build/AppIcon.iconset -o $@

test-display:
	mkdir -p build
	$(SWIFT) Sources/Viewer.swift Sources/Help.swift Sources/Library.swift Sources/Decoder.swift Sources/Filmstrip.swift Tests/Display/main.swift -o build/check-display
	build/check-display

# Separate build to avoid packaging local test data, paths and documentation.
RELEASE = build/universal
BUNDLE = $(RELEASE)/FastPhotoViewer.app
ARCHIVE = dist/FastPhotoViewer-1.2-universal.zip

.PHONY: release
release: $(ARCHIVE)

build/release-%: Sources/*.swift Makefile
	mkdir -p build
	$(SWIFT) -target $*-apple-macosx14.0 Sources/*.swift -o $@

$(ARCHIVE): build/release-arm64 build/release-x86_64 build/AppIcon.icns Info.plist Distribution/Readme.txt Makefile
	mkdir -p $(BUNDLE)/Contents/MacOS $(BUNDLE)/Contents/Resources dist
	cp Info.plist $(BUNDLE)/Contents/
	cp build/AppIcon.icns $(BUNDLE)/Contents/Resources/
	cp Distribution/Readme.txt $(RELEASE)/
	lipo -create build/release-arm64 build/release-x86_64 -output $(BUNDLE)/Contents/MacOS/FastPhotoViewer
	codesign --force --sign - $(BUNDLE)
	codesign --verify --deep --strict --all-architectures $(BUNDLE)
	ditto -c -k --norsrc --noextattr --noacl $(RELEASE) $@
	unzip -tq $@
