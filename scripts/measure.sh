#!/bin/sh
# Start, drawing and memory with 1,000, 10,000 and 100,000 files. No window is shown.
#   scripts/measure.sh [FOLDER FOR THE TEST FILES]
set -eu
cd "$(dirname "$0")/.."
B=${1:-${TMPDIR:-/tmp}/browser-measure}
for n in 1000 10000 100000; do
  [ -d "$B/$n" ] || { mkdir -p "$B" && perl -e '
    my ($dir, $n) = @ARGV; mkdir $dir or die;
    my @words = ("Report", "invoice", "Holiday", "notes", "IMG_", "draft", "Überblick", "screen", "final copy", "data");
    my @ends = qw(jpg pdf txt md swift png zip mp4 docx json);
    for my $i (0 .. $n - 1) {
      my $s = $i * 7919 % $n; my $w = $words[$s % 10];
      if ($i % 50 == 0) { mkdir "$dir/folder $w $s" or die; next }
      open my $f, ">", "$dir/$w$s " . $i % 97 . "." . $ends[$s / 10 % 10] or die; print $f "a" x (20 + $s % 400);
    }' "$B/$n" "$n"; }
done
swift build -c release --product browser >/dev/null
P=$(swift build -c release --show-bin-path)/Browser
mkdir -p "$B/home"
for n in 1000 10000 100000; do
  # The first run only fills the caches of macOS.
  HOME="$B/home" "$P" --measure "$B/$n" >/dev/null
  for i in 1 2 3; do HOME="$B/home" "$P" --measure "$B/$n"; echo; done
done
