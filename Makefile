# MorrowKit is plain Foundation, so its tests run on Linux in a container.
SWIFT_IMAGE ?= docker.io/library/swift:6.2
RUNNER ?= $(shell command -v podman || command -v docker)

.PHONY: test project tipa
test:
	$(RUNNER) run --rm -v "$(PWD)/Kit":/kit:Z -w /kit $(SWIFT_IMAGE) swift test

# On a Mac (CI does the same):
project:
	xcodegen generate

tipa: project
	xcodebuild -project Morrow.xcodeproj -scheme Morrow -configuration Release -sdk iphoneos \
	  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
	./scripts/package.sh build/Build/Products/Release-iphoneos/Morrow.app
