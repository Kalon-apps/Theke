#!/usr/bin/perl
# while-away.pl COMMAND...: runs the command only while nobody uses this Mac.
#
# Each made-up disk of the tests tells every program that the disks have changed. The windows of macOS for choosing
# a file read everything again each time, and nothing can be chosen in them any more. So the last key or click must be
# 5 minutes ago, and the run ends as soon as somebody comes back. ANYWAY=1 or CI=1 runs it at any time.
# One run at a time on this Mac. At the end no disk of the tests is left, however it ended.
# Ends with 75 if somebody uses the Mac, or if another run is going.
use strict; use warnings;
use Cwd 'realpath'; use Fcntl ':flock'; use POSIX ':sys_wait_h';

my $quiet = 300;
my $anyway = $ENV{ANYWAY} || $ENV{CI};
my $root = realpath($ENV{BROWSER_TEST_ROOT} // '') or die "BROWSER_TEST_ROOT must be a folder\n";

sub idle {
    my ($time) = `ioreg -r -d 1 -c IOHIDSystem -k HIDIdleTime` =~ /"HIDIdleTime" = (\d+)/;
    return $time ? $time / 1e9 : 0;    # Not known: as if somebody were there.
}
sub take_disks_away {
    my ($ours, %seen) = (0);
    for (`hdiutil info`) {
        if (/^image-path\s*: (.*)/) { $ours = index($1, "$root/") == 0 }
        elsif ($ours && m{^(/dev/disk\d+)} && !$seen{$1}++) { system("hdiutil detach $1 -force >/dev/null 2>&1") }
    }
}

open my $lock, '>', "/tmp/theke-disk-tests-$<.lock" or die "no lock: $!\n";
flock $lock, LOCK_EX | LOCK_NB or do { print "Another run with test disks is going.\n"; exit 75 };
if (!$anyway && (my $idle = idle()) < $quiet) {
    printf "Tests with disks disturb whoever uses this Mac: the last key or click was %d seconds ago, not 5 minutes. ANYWAY=1 runs them all the same.\n", $idle;
    exit 75;
}
take_disks_away();

my $child = fork // die "no process: $!\n";
if (!$child) { setpgrp; exec @ARGV or exit 127 }
my ($why, $end) = ('');
$SIG{INT} = $SIG{TERM} = $SIG{HUP} = sub { $why = 'Stopped.' };
until ($why) {
    for (1 .. 3) { last if $why; if (waitpid($child, WNOHANG)) { $end = $?; last } sleep 1 }
    last if defined $end;
    $why ||= 'Stopped: somebody uses this Mac again.' if !$anyway && idle() < $quiet;
}
if ($why) { kill 'KILL', -$child; waitpid $child, 0; print "$why\n"; take_disks_away(); sleep 2 }    # One may just have been on its way in.
take_disks_away();
exit($why ? 75 : $end >> 8 || ($end ? 1 : 0));
