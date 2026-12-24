#!/usr/bin/perl
# A tree of N items (files and folders) for measuring the search: about 20 in a folder, up to eight deep, every tenth file a text.
#   make-search-tree.pl NEW_FOLDER N
# "needle" is in one name and "haystack-word" in one text; "invoice" in every tenth name and "meeting" in every third text.
use strict; use warnings;
my ($top, $n) = @ARGV; mkdir $top or die "$top: $!";
srand 7;
my @words = qw(report invoice holiday notes picture draft Überblick screen final data);
my @ends = qw(jpg pdf txt md swift png zip mp4 docx json);
my $text = join " ", map { $words[int rand 10] . (int rand 1000) } 1 .. 250;
my @places = (["", 0]); my ($made, $texts) = (0, 0); my $half = int($n / 2);
while ($made < $n) {
  my ($place, $depth) = @{ $places[int(rand(@places) ** 0.97)] };
  for (1 .. 20) {
    last if $made >= $n; $made++;
    my $w = $words[int rand 10];
    if ($depth < 8 && rand() < 0.05) { my $d = "$place/$w folder $made"; mkdir "$top$d" or die "$d: $!"; push @places, [$d, $depth + 1]; next }
    my $name = "$w $made" . ($made == $half ? " needle" : "") . "." . $ends[int rand 10];
    open my $f, ">", "$top$place/$name" or die "$name: $!";
    if ($made % 10 == 0) { $texts++; print $f $text, ($texts % 3 ? "" : " meeting"), ($made == int($half / 10) * 10 ? " haystack-word" : ""), "\n" }
  }
}
print "$made items, ", scalar(@places), " folders, $texts texts\n";
