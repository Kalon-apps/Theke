# The Command Line Tools have Swift Testing, and its macros, outside of the usual search paths.
FW := $(shell xcode-select -p)/Library/Developer/Frameworks
TESTFLAGS := -Xswiftc -F -Xswiftc $(FW) -Xlinker -F -Xlinker $(FW) -Xlinker -rpath -Xlinker $(FW) \
	-Xlinker -rpath -Xlinker $(FW)/../usr/lib \
	-Xswiftc -plugin-path -Xswiftc $(shell xcode-select -p)/usr/lib/swift/host/plugins/testing

# Tests end at once if they leave this folder. See Fence.swift.
export BROWSER_TEST_ROOT ?= $(CURDIR)/.build/test-folders

.PHONY: test test-disks app docs measure
test:       # all tests; they work only in folders they make themselves, below $BROWSER_TEST_ROOT
	mkdir -p "$$BROWSER_TEST_ROOT"
	swift test $(TESTFLAGS) $(ARGS)
test-disks: # the same with small made-up disks (made with hdiutil, shown nowhere, taken away again)
	mkdir -p "$$BROWSER_TEST_ROOT"
	BROWSER_TEST_DISKS=1 swift test $(TESTFLAGS) $(ARGS)
app:        # the program in .build, signed for this Mac only
	scripts/bundle.sh
docs:       # docs/keys.md and docs/settings.md from the lists in the program
	scripts/make-docs.sh
measure:    # start, scrolling and memory with 10,000 and 100,000 files
	scripts/measure.sh
