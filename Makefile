# fmgr build, test, and packaging. `make help` lists targets.

APP_NAME   := fmgr
BUNDLE_ID  := com.hgwk.fmgr
BUILD_DIR  := build
DIST_DIR   := dist
APP        := $(BUILD_DIR)/$(APP_NAME).app
APP_TMP    := $(APP).tmp
INSTALL    := /Applications/$(APP_NAME).app
VERSION    := $(shell /usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
RELEASE_ZIP := $(DIST_DIR)/$(APP_NAME)-$(VERSION)-arm64.zip
MAX_LINES  := 300
CODESIGN_ID ?= -
NOTARY_PROFILE ?= hgwk
SIGN_FLAGS := $(if $(filter -,$(CODESIGN_ID)),,--options runtime --timestamp)
CLI_LINK   ?= $(HOME)/.local/bin/$(APP_NAME)

# Command Line Tools without Xcode ship swift-testing outside the default search path.
CLT_DIR    := /Library/Developer/CommandLineTools
CLT_FW     := $(CLT_DIR)/Library/Developer/Frameworks
TEST_FLAGS := $(if $(filter $(CLT_DIR),$(shell xcode-select -p 2>/dev/null)),\
	-Xswiftc -F -Xswiftc $(CLT_FW) -Xlinker -F -Xlinker $(CLT_FW) \
	-Xlinker -rpath -Xlinker $(CLT_FW) \
	-Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays)

.DEFAULT_GOAL := help
.PHONY: help build test line-check icon app release-zip notarized-zip install install-cli clean

help: ## List targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-11s %s\n", $$1, $$2}'

build: ## Release build (swift build -c release)
	swift build -c release

test: ## Run unit tests (adds swift-testing paths on Command Line Tools)
	swift test $(TEST_FLAGS)

line-check: ## Fail if any .swift file in Sources/, Tests/, scripts/ exceeds 300 lines
	@status=0; \
	for f in $$(find Sources Tests scripts -name '*.swift' 2>/dev/null); do \
		n=$$(wc -l < "$$f" | tr -d ' '); \
		if [ "$$n" -gt $(MAX_LINES) ]; then echo "$$f: $$n lines (max $(MAX_LINES))"; status=1; fi; \
	done; \
	if [ $$status -eq 0 ]; then echo "line-check: ok"; fi; \
	exit $$status

icon: ## Regenerate Resources/AppIcon.icns from scripts/render-icon.swift
	swift scripts/render-icon.swift Resources/AppIcon.icns

app: build ## Assemble and sign build/fmgr.app (CODESIGN_ID, default ad hoc)
	rm -rf $(APP_TMP)
	mkdir -p $(APP_TMP)/Contents/MacOS $(APP_TMP)/Contents/Resources
	cp .build/release/$(APP_NAME) $(APP_TMP)/Contents/MacOS/$(APP_NAME)
	cp Resources/Info.plist $(APP_TMP)/Contents/Info.plist
	cp Resources/AppIcon.icns $(APP_TMP)/Contents/Resources/AppIcon.icns
	rm -rf $(APP)
	mv $(APP_TMP) $(APP)
	codesign --force $(SIGN_FLAGS) --sign "$(CODESIGN_ID)" --identifier $(BUNDLE_ID) $(APP)
	codesign --verify --strict --deep $(APP)

release-zip: app ## Package build/fmgr.app into dist/fmgr-<version>-arm64.zip with SHA-256
	mkdir -p $(DIST_DIR)
	rm -f $(RELEASE_ZIP) $(RELEASE_ZIP).sha256
	ditto -c -k --sequesterRsrc --keepParent $(APP) $(RELEASE_ZIP)
	cd $(DIST_DIR) && shasum -a 256 $$(basename $(RELEASE_ZIP)) > $$(basename $(RELEASE_ZIP)).sha256
	@ls -lh $(RELEASE_ZIP) $(RELEASE_ZIP).sha256
	@cat $(RELEASE_ZIP).sha256

notarized-zip: ## Sign with Developer ID hardened runtime, notarize, staple, and re-zip
	@if [ "$(CODESIGN_ID)" = "-" ]; then echo 'Set CODESIGN_ID="Developer ID Application".'; exit 1; fi
	$(MAKE) release-zip
	xcrun notarytool submit $(RELEASE_ZIP) --keychain-profile "$(NOTARY_PROFILE)" --wait --timeout 30m
	xcrun stapler staple $(APP)
	spctl --assess --type execute --verbose $(APP)
	rm -f $(RELEASE_ZIP) $(RELEASE_ZIP).sha256
	ditto -c -k --sequesterRsrc --keepParent $(APP) $(RELEASE_ZIP)
	cd $(DIST_DIR) && shasum -a 256 $$(basename $(RELEASE_ZIP)) > $$(basename $(RELEASE_ZIP)).sha256
	@ls -lh $(RELEASE_ZIP) $(RELEASE_ZIP).sha256
	@cat $(RELEASE_ZIP).sha256

install: app ## Quit a running fmgr gracefully, then replace /Applications/fmgr.app
	rm -rf $(INSTALL).tmp
	cp -R $(APP) $(INSTALL).tmp
	@if pkill -TERM -x $(APP_NAME); then \
		for i in 1 2 3 4 5 6 7 8 9 10; do pgrep -x $(APP_NAME) >/dev/null || break; sleep 0.2; done; \
		if pgrep -x $(APP_NAME) >/dev/null; then echo "warning: $(APP_NAME) still running after 2s"; fi; \
	fi
	rm -rf $(INSTALL)
	mv $(INSTALL).tmp $(INSTALL)
	-/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f $(INSTALL) >/dev/null 2>&1 || true

install-cli: app ## Symlink ~/.local/bin/fmgr to the built app binary (CLI mode)
	mkdir -p $(dir $(CLI_LINK))
	@if [ -x "$(INSTALL)/Contents/MacOS/$(APP_NAME)" ]; then \
		ln -sf "$(INSTALL)/Contents/MacOS/$(APP_NAME)" "$(CLI_LINK)"; \
		echo "linked $(CLI_LINK) -> $(INSTALL)/Contents/MacOS/$(APP_NAME)"; \
	else \
		ln -sf "$(CURDIR)/$(APP)/Contents/MacOS/$(APP_NAME)" "$(CLI_LINK)"; \
		echo "linked $(CLI_LINK) -> $(CURDIR)/$(APP)/Contents/MacOS/$(APP_NAME)"; \
	fi
	@echo "Try: fmgr --help | fmgr . | cd \"\$$(fmgr j project)\""

clean: ## Remove build output
	rm -rf .build $(BUILD_DIR)
