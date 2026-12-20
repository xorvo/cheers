APPNAME    = cheers
VERSION   ?= 3.0.0-preview.1
# Extra flags for `swift build` (Homebrew passes --disable-sandbox here)
SWIFT_BUILD_FLAGS ?=
BUILD_DIR  = build
HELPER     = $(CONTENTS)/Helpers/Cheers Inbox.app/Contents
APP        = $(BUILD_DIR)/$(APPNAME).app
CONTENTS   = $(APP)/Contents

.PHONY: all build install clean test

all: build

build:
	@echo "Building cheers v$(VERSION)..."
	swift build -c release $(SWIFT_BUILD_FLAGS)
	@echo "Assembling app bundle..."
	@rm -rf $(APP)
	@mkdir -p $(CONTENTS)/MacOS $(CONTENTS)/Resources
	@cp .build/release/$(APPNAME) $(CONTENTS)/MacOS/
	@sed 's/__VERSION__/$(VERSION)/g' Support/Info.plist.in > $(CONTENTS)/Info.plist
	@if [ -f Cheers.icns ]; then cp Cheers.icns $(CONTENTS)/Resources/; fi
	@cp Sounds/*.aiff $(CONTENTS)/Resources/
	@mkdir -p "$(HELPER)/MacOS" "$(HELPER)/Resources"
	@cp $(CONTENTS)/MacOS/cheers "$(HELPER)/MacOS/cheers"
	@cp -R $(CONTENTS)/Resources/ "$(HELPER)/Resources/"
	@cp $(CONTENTS)/Info.plist "$(HELPER)/Info.plist"
	@plutil -replace CFBundleDisplayName -string "Cheers Inbox" "$(HELPER)/Info.plist"
	@plutil -replace CFBundleIdentifier -string com.xorvo.cheers.inbox "$(HELPER)/Info.plist"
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
	rm -rf $(BUILD_DIR) .build

test: build
	swift test
	./test.sh
