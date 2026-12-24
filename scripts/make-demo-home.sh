#!/bin/sh
# Makes a small made-up Home folder to try the program on, without touching your own files.
#   scripts/make-demo-home.sh FOLDER          then: HOME=FOLDER .build/<name>.app/Contents/MacOS/<name>
# It refuses a folder that is already there.
set -eu
H=${1:?"usage: make-demo-home.sh FOLDER"}
[ ! -e "$H" ] || { echo "$H is already there" >&2; exit 1; }
mkdir -p "$H"/Desktop "$H"/Music "$H"/Movies "$H/.Trash" "$H/Documents/Letters" "$H/Documents/Taxes/2025" "$H/Projects/kalon/src" "$H/Projects/website" "$H/Reports/2026" "$H/Empty" "$H/Locked"
D="$H/Downloads"; N="$H/Documents/Notes"
mkdir -p "$D/Holiday 2026" "$D/Invoices" "$N" "$H/Pictures/Harbour"
file() { head -c "$2" /dev/zero | tr '\0' 'x' > "$1"; touch -t "$3" "$1"; }
today=$(date +%Y%m%d); y=$(date -v-1d +%Y%m%d); w=$(date -v-6d +%Y%m%d); m=$(date -v-26d +%Y%m%d); old=$(date -v-500d +%Y%m%d)

i=0
for name in evening-by-the-sea harbour old-town the-long-way-round-the-lake-on-the-second-day-of-the-holiday; do
  i=$((i + 1))
  picture=$(find "/System/Library/Desktop Pictures" -maxdepth 1 -name '*.heic' -size -40M | sort | sed -n "${i}p")
  [ -n "$picture" ] && sips -s format jpeg -Z 1800 "$picture" --out "$D/$name.jpg" >/dev/null 2>&1 || true
done
[ -e "$D/harbour.jpg" ] && cp "$D/harbour.jpg" "$H/Pictures/Harbour/"
file "$D/lease-agreement.pages" 620000 "${w}1210"
file "$D/budget-2027.xlsx" 81000 "${m}0915"
file "$D/fonts.zip" 9100000 "${m}1801"
file "$D/song.mp3" 5200000 "${old}2210"
file "$D/old disk.dmg" 48400000 "${old}0800"
file "$D/.hidden-note" 12 "${y}1934"
printf '# Reading list\n\nBooks for the winter, roughly in order.\n\n## Stories\n- The Left Hand of Darkness\n- Piranesi\n- The Odyssey\n\n## Next\n- Metamorphoses\n' > "$N/reading-list.md"
touch -t "${y}1934" "$N/reading-list.md"
printf 'milk\nbread\napples\n' > "$N/groceries.md"
printf 'Tuesday, ten o clock\n' > "$N/meeting.txt"
printf 'boots\nmap\nrain coat\n' > "$N/packing.txt"
cp "$N/reading-list.md" "$D/meeting-notes.md"; touch -t "${today}0005" "$D/meeting-notes.md"
printf 'month,rent,food\nJan,900,310\nFeb,900,295\n' > "$H/Documents/budget.csv"
printf 'one\ntwo\n' > "$H/Documents/plan.txt"
printf 'import Foundation\n\nstruct Lamp {\n    var isOn = false\n    mutating func toggle() { isOn.toggle() }\n}\n' > "$H/Projects/kalon/src/Lamp.swift"
printf '<!doctype html>\n<title>Hello</title>\n' > "$H/Projects/website/index.html"
printf '#!/bin/sh\necho hello\n' > "$H/Projects/website/build"; chmod 755 "$H/Projects/website/build"
ln -s ../Documents/Notes "$H/Projects/notes"; ln -s nowhere "$H/Projects/gone"
mkdir -p "$H/.config"; chmod 000 "$H/Locked"
echo "$H"
