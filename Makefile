APPNAME    = cheers
VERSION   ?= $(shell sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml)
# Extra flags for `swift build` (Homebrew passes --disable-sandbox here)
SWIFT_BUILD_FLAGS ?=
BUILD_DIR  = build
BUNDLE_ID  = com.xorvo.cheers
DISPLAY_NAME = Cheers
HELPER     = $(CONTENTS)/Helpers/Cheers Inbox.app/Contents
APP        = $(BUILD_DIR)/$(APPNAME).app
CONTENTS   = $(APP)/Contents

.PHONY: all build install clean test preview version

all: build

version:
	@echo "$(VERSION)"

preview:
	$(MAKE) build BUILD_DIR=build/preview BUNDLE_ID=com.xorvo.cheers.preview DISPLAY_NAME="Cheers Preview"
	@printf '#!/bin/sh\nexec "$$(dirname "$$0")/cheers.app/Contents/MacOS/cheers" "$$@"\n' > build/preview/cheers
	@chmod +x build/preview/cheers

build:
	@echo "Building cheers v$(VERSION)..."
	swift build -c release $(SWIFT_BUILD_FLAGS)
	@echo "Assembling app bundle..."
	@rm -rf $(APP)
	@mkdir -p $(CONTENTS)/MacOS $(CONTENTS)/Resources
	@cp .build/release/$(APPNAME) $(CONTENTS)/MacOS/
	@sed 's/__VERSION__/$(VERSION)/g' Support/Info.plist.in > $(CONTENTS)/Info.plist
	@plutil -replace CFBundleIdentifier -string "$(BUNDLE_ID)" "$(CONTENTS)/Info.plist"
	@plutil -replace CFBundleDisplayName -string "$(DISPLAY_NAME)" "$(CONTENTS)/Info.plist"
	@if [ -f Cheers.icns ]; then cp Cheers.icns $(CONTENTS)/Resources/; fi
	@mkdir -p $(CONTENTS)/Resources/Icons
	@cp -R design/icons/approved/soft $(CONTENTS)/Resources/Icons/
	@cp design/icons/approved/status-*.svg $(CONTENTS)/Resources/Icons/
	@cp Sounds/*.aiff $(CONTENTS)/Resources/
	@mkdir -p "$(HELPER)/MacOS" "$(HELPER)/Resources"
	@cp $(CONTENTS)/MacOS/cheers "$(HELPER)/MacOS/cheers"
	@cp -R $(CONTENTS)/Resources/ "$(HELPER)/Resources/"
	@cp $(CONTENTS)/Info.plist "$(HELPER)/Info.plist"
	@plutil -replace CFBundleDisplayName -string "$(DISPLAY_NAME) Inbox" "$(HELPER)/Info.plist"
	@plutil -replace CFBundleIdentifier -string "$(BUNDLE_ID).inbox" "$(HELPER)/Info.plist"
	@codesign -s - --force "$(HELPER)/.."
	@codesign -s - --force $(APP)
	@echo "✅ Build complete: $(APP)"

# The bin entry is an exec wrapper, not a symlink: Bundle.main doesn't resolve
# through symlinks, which breaks bundle identity and therefore notifications.
install: build
	@echo "Installing app bundle..."
	@mkdir -p /usr/local/opt /usr/local/bin
	@rm -rf /usr/local/opt/$(APPNAME).app
	@cp -R $(APP) /usr/local/opt/
	@printf '#!/bin/bash\nexec "/usr/local/opt/$(APPNAME).app/Contents/MacOS/$(APPNAME)" "$$@"\n' > /usr/local/bin/$(APPNAME)
	@chmod +x /usr/local/bin/$(APPNAME)
	@echo "✅ Installed to /usr/local/bin/$(APPNAME)"

clean:
	rm -rf "$(APP)" "$(BUILD_DIR)/preview" .build

test: build
	swift test
	./test.sh

.PHONY: test-shared
test-shared: preview
	cargo build --workspace --locked
	cargo test --workspace --locked
	cargo test --locked -p cheers-shared-tests -- --ignored
