.PHONY: all build debug test icon run install reinstall reset-permission clean diagnose

all: build

build:
	./scripts/build.sh release

debug:
	./scripts/build.sh debug

test:
	@mkdir -p .build/tmp .build/modulecache
	@TMPDIR="$(CURDIR)/.build/tmp" CLANG_MODULE_CACHE_PATH="$(CURDIR)/.build/modulecache" SWIFT_MODULE_CACHE_PATH="$(CURDIR)/.build/modulecache" \
		swift test --disable-sandbox --scratch-path .build --cache-path .build/spm-cache

icon:
	python3 scripts/make-icon.py

run: build
	open build/AirMov.app

diagnose: build
	./build/AirMov.app/Contents/MacOS/AirMov --diagnose

install: build
	mkdir -p /Applications
	rm -rf "/Applications/AirMov.app"
	ditto build/AirMov.app "/Applications/AirMov.app"
	@echo "Installed to /Applications/AirMov.app"
	@echo "Tip: grant Screen Recording permission again after install."

# Full reinstall: clears the stale TCC entry created by the previous build.
reinstall: install
	tccutil reset ScreenCapture com.airmov.AirMov || true
	@echo "Screen Recording permission for AirMov has been reset."
	@echo "Open /Applications/AirMov.app and grant access once more."

reset-permission:
	tccutil reset ScreenCapture com.airmov.AirMov || true

clean:
	rm -rf .build build
