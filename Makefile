PRODUCT      = VisionSight
BUILD_DIR    = .build/release
APP_BUNDLE   = $(PRODUCT).app
DMG_FILE     = $(PRODUCT).dmg
DMG_STAGE    = .build/dmg-stage
SWIFT_FLAGS  = --disable-sandbox -Xswiftc -Xfrontend -Xswiftc -disable-sandbox
ENV_FLAGS    = CLANG_MODULE_CACHE_PATH=/tmp/clang-cache
SIGN_ID     ?= $(shell security find-identity -v -p codesigning 2>/dev/null | sed -En 's/.*"(VisionSight[^"]*|rishis26)".*/\1/p' | head -n 1)

# ── Development ───────────────────────────────────────────────────────────────

.PHONY: build release run cli clean app dmg install

build:
	$(ENV_FLAGS) swift build $(SWIFT_FLAGS)

release:
	$(ENV_FLAGS) swift build -c release $(SWIFT_FLAGS)

run:
	$(ENV_FLAGS) swift run $(SWIFT_FLAGS) VisionSightApp

cli:
	$(ENV_FLAGS) swift run $(SWIFT_FLAGS) vs $(ARGS)

clean:
	swift package clean
	rm -rf $(APP_BUNDLE) $(DMG_FILE) $(DMG_STAGE)

# ── App Bundle (for distribution) ─────────────────────────────────────────────

.PHONY: app

app: release
	@echo "📦 Creating $(APP_BUNDLE)..."
	mkdir -p "$(APP_BUNDLE)/Contents/MacOS"
	mkdir -p "$(APP_BUNDLE)/Contents/Resources"
	cp "$(BUILD_DIR)/VisionSightApp" "$(APP_BUNDLE)/Contents/MacOS/$(PRODUCT)"
	cp Resources/Info.plist "$(APP_BUNDLE)/Contents/"
	@if [ -f Sources/VisionSightApp/Resources/icon.png ]; then \
		cp Sources/VisionSightApp/Resources/icon.png "$(APP_BUNDLE)/Contents/Resources/icon.png"; \
	fi
	@if [ -d "$(BUILD_DIR)/VisionSight_VisionSightApp.bundle" ]; then \
		rm -rf "$(APP_BUNDLE)/Contents/Resources/VisionSight_VisionSightApp.bundle"; \
		cp -R "$(BUILD_DIR)/VisionSight_VisionSightApp.bundle" "$(APP_BUNDLE)/Contents/Resources/"; \
	fi
	@if [ -f assets/icon.icns ]; then \
		cp assets/icon.icns "$(APP_BUNDLE)/Contents/Resources/AppIcon.icns"; \
	fi
	@if [ -n "$(SIGN_ID)" ]; then \
		echo "🔏 Signing with certificate: $(SIGN_ID)"; \
		codesign --force --sign "$(SIGN_ID)" --entitlements Resources/VisionSight.entitlements "$(APP_BUNDLE)"; \
	else \
		codesign --force --sign - --entitlements Resources/VisionSight.entitlements "$(APP_BUNDLE)"; \
	fi
	@echo "✅ $(APP_BUNDLE) created. Drag to /Applications or run directly."

dmg: app
	@echo "💿 Creating $(DMG_FILE)..."
	@chmod +x scripts/create_dmg.sh
	@./scripts/create_dmg.sh "$(PRODUCT)" "$(APP_BUNDLE)" "$(DMG_FILE)" "$(SIGN_ID)"

# ── Install global CLI ────────────────────────────────────────────────────────

.PHONY: install

install: release
	@echo "Installing 'vs' CLI to /usr/local/bin..."
	sudo cp "$(BUILD_DIR)/vs" /usr/local/bin/vs
	@echo "✅ 'vs' command is now available globally."

