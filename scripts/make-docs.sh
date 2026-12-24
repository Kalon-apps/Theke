#!/bin/sh
# Writes docs/keys.md and docs/settings.md from the same lists that the program uses.
set -eu
cd "$(dirname "$0")/.."
swift build >/dev/null
P=$(swift build --show-bin-path)/Browser
mkdir -p docs
"$P" --keys > docs/keys.md
"$P" --settings > docs/settings.md
