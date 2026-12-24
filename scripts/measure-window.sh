#!/bin/sh
# Every frame of a real window while the program scrolls, moves, opens and closes by itself. The window is on the screen for about a minute.
#   scripts/measure-window.sh FOLDER OUT [PARTS: folders list icons rest keys typing columns resize tabs grid idle ten look]     PROGRAM=... measures another build
# FOLDER gets the made-up files (scripts/measure.sh makes the big ones). Nothing else is read, nothing is changed.
set -eu
cd "$(dirname "$0")/.."
B=$1; OUT=$2; shift 2
[ -d "$B/10000" ] && [ -d "$B/100000" ] || { echo "first: scripts/measure.sh $B"; exit 1; }
if [ ! -d "$B/preview" ]; then
  mkdir -p "$B/100" "$B/preview" "$B/trial-home"
  i=0; while [ $i -lt 100 ]; do echo "text $i" > "$B/100/note $i.txt"; i=$((i + 1)); done
  sips -s format png assets/AppIcon.icns --out "$B/one.png" >/dev/null
  i=0; while [ $i -lt 80 ]; do cp "$B/one.png" "$B/preview/picture $i.png"; cp README.md "$B/preview/text $i.md"; i=$((i + 1)); done
fi
if [ ! -d "$B/kinds" ]; then
  mkdir "$B/kinds"
  i=0; for a in pdf zip dmg png jpg mov mp3 docx xlsx html swift py js json txt; do for b in "" a b c d e f g h i j k l m n o p q r s; do echo x > "$B/kinds/file $i with a rather long name.$a$b"; i=$((i + 1)); done; done
fi
if [ ! -d "$B/photos" ]; then
  # 300 pictures of 12 million points, each another one.
  mkdir "$B/photos"
  python3 -I - "$B/photos" <<'P'
import os, struct, subprocess, sys
folder, w, h = sys.argv[1], 400, 300
for i in range(300):
    rows = b"".join(bytes(v for x in range(w) for v in ((x * (i % 7 + 1) // 3 + i * 40) % 256, (y * (i % 5 + 1) // 2 + i * 17) % 256, (x + y + i * 29) % 256)) for y in range(h))
    path = f"{folder}/{i}.bmp"
    open(path, "wb").write(b"BM" + struct.pack("<IHHI", 54 + len(rows), 0, 0, 54) + struct.pack("<IiiHHIIiiII", 40, w, h, 1, 24, 0, len(rows), 2835, 2835, 0, 0) + rows)
    subprocess.run(["sips", "-s", "format", "jpeg", "-z", "3000", "4000", path, "--out", f"{folder}/photo {i}.jpg"], stdout=subprocess.DEVNULL, check=True)
    os.remove(path)
P
fi
if [ -z "${PROGRAM:-}" ]; then
  swift build -c release --product browser --scratch-path .build/measuring -Xswiftc -DMEASURING >/dev/null
  PROGRAM=.build/measuring/release/Browser
fi
# Never two at once.
mkdir "$B/running" 2>/dev/null || { echo "a trial is already running"; exit 1; }
trap 'rmdir "$B/running"; rm -rf "$B/programs"' EXIT
# New programs for every run: macOS keeps the icons of those it has seen, and a second run would say nothing about the first visit.
[ ! -d "$B/programs" ] || rm -rf "$B/programs"
i=0; while [ $i -lt 400 ]; do
  d="$B/programs/Program $$ $i.app/Contents"; mkdir -p "$d/Resources"; cp assets/AppIcon.icns "$d/Resources/icon.icns"
  printf '<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIconFile</key><string>icon</string><key>CFBundleIdentifier</key><string>test.made.up.n%s.n%s</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>' $$ $i > "$d/Info.plist"
  i=$((i + 1)); done
HOME="$B/trial-home" perl -e 'alarm 110; exec @ARGV' "$PROGRAM" --trial "$B" "$@" | tee "$OUT"
