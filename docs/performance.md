# Performance

Measured with `make measure`: a release build, a window of 1000 x 640 points at double resolution that is drawn but never
shown, the preview and the sidebar on, the folder's names in the caches of macOS. "Start" is from the start of the
process to the first complete picture of the window with the files in it.

| 24 December 2026, M5 Pro | Target | 1,000 files | 10,000 files | 100,000 files |
| --- | --- | --- | --- | --- |
| Start | 150 ms, 100,000 in 300 ms | 77 ms | 76 ms | 166 ms |
| Scroll by three rows | | 0.3 ms | 0.3 ms | 0.3 ms |
| Jump far away | 4 ms | 0.4 ms | 0.5 ms | 0.5 ms |
| Cursor down, everything drawn again | | 1.6 ms | 1.4 ms | 1.5 ms |
| Memory | 35 MB, 100,000 in 50 MB | 24 MB | 23 MB | 36 MB |

Times are the middle of 80 steps, and the middle of three starts. The memory is without the 13 MB of the picture that the
measurement itself makes. A window on the screen has pictures of its own; see below.

The start with 100,000 files was measured again after the review on the same day, while other builds ran on this Mac:
218 ms, and 218 ms for the version before it as well. The numbers in the table are from a quieter moment.

Since it can change files, measured on the same evening while the Mac was warm and other builds ran: 100,000 files in
271 to 313 ms, and the version before in 282 to 315 ms, by turns, so nothing got slower. 10,000 files start in 73 ms and
take 24 MB, 100,000 take 36 MB; scrolling and jumping are as in the table.

With the settings window, the palettes and the colours of Kalon, measured on 24 December 2026 with other builds running (load 10
to 12), 14 starts of each by turns, the best and the middle one. Reading a settings file of Kalon with 3,000 lines makes no difference:

| | 32912a8, before | Now, without Kalon | Now, with Kalon |
| --- | --- | --- | --- |
| Start, 10,000 files | 78, 90 ms | 78, 100 ms | 76, 99 ms |
| Start, 100,000 files | 298, 354 ms | 296, 375 ms | 300, 360 ms |
| Memory, 10,000 and 100,000 files | 26, 39 MB | 23, 36 MB | 24, 34 MB |

With everything of the third version (grid, two sides, archives, tags and so on), on the same evening by turns with the first
version (902bf14), the best of three; other builds were running:

| | First version | Third version |
| --- | --- | --- |
| Start, 10,000 and 100,000 files | 78, 301 ms | 77, 289 ms |
| Small scroll, far jump, 100,000 files | 0.22, 0.50 ms | 0.23, 0.48 ms |
| Cursor down, whole window drawn | 1.55 ms | 1.52 ms |
| Memory with the picture, 10,000 and 100,000 files | 37, 50 MB | 34, 53 MB |

The third version groups the files three times before its memory is read, which the first one could not do.

Once more on 25 December 2026, with folders that open inside the list and the search through texts (5a65e5e), 13 starts of each
by turns, the best and the middle one; memory and drawing are the middle of five:

| | First version | Third version |
| --- | --- | --- |
| Start, 10,000 files | 69, 72 ms | 70, 71 ms |
| Start, 100,000 files | 266, 268 ms | 266, 271 ms |
| Small scroll, far jump, 100,000 files | 0.28, 0.46 ms | 0.30, 0.50 ms |
| Memory with the picture, 10,000 and 100,000 files | 37, 49 MB | 34, 46 MB |

The first scroll after the start draws names for the first time; from the second one on it is 0.26 ms.

## In a real window

`scripts/measure-window.sh` shows a window for about a minute, lets it scroll, and looks at every frame. On 24 December 2026,
737 x 936 points on the 120 Hz screen of the M5 Pro, scrolling for 2.5 seconds with small steps of the wheel:

| Late frames, longest frame | First version (902bf14) | Now (245102c) |
| --- | --- | --- |
| 400 programs that macOS has not seen before | **66 %, 77 ms** | 0 %, 8.3 ms |
| 10,000 files, two runs | 0 to 0.3 %, 16.7 ms | 0 %, 8.3 ms |
| 10,000 files, very fast, two runs | 0 to 0.3 %, 16.7 ms | 0 to 1.3 %, 20.8 ms |
| 300 kinds of files | 0 %, 8.3 ms | 0 %, 8.3 ms |

The cause of the slow scrolling: each program's icon was asked for while the row was drawn, and macOS took up to 67 ms for the
new ones of one frame. They are now read in the background, and a row shows a simple icon until its own is there.

The memory of a window on the screen is about 120 MB in its first second, and 43 MB after six quiet seconds, in both versions.
The few late frames in the other folders came in one run and not in the next, so they say nothing about either version.
Strokes on a real trackpad can't be made by the script; they are to be tried by hand.

## Searching

Made-up trees, a release build, no window; milliseconds until the last find on 25 December 2026, the middle of three rounds (`--measure-search`,
trees from `scripts/make-search-tree.pl`). "Before" is one folder after the other, with size and dates of every file:

| | 10,000 items | 100,000 | 1,000,000 |
| --- | --- | --- | --- |
| A rare name | 7 | 74 | 964 |
| Before | 15 | 166 | 10,096 (one round) |
| `find -iname` | 30 | 270 | 9,250 (two rounds) |
| A word in texts | 16 | 204 | 3,845 |
| Before | 33 | 327 | |

In a tree where every file is a text (20,000 of about 5 KB) a word takes 218 to 282 ms and `rg` 198 to 337 ms.
A common name is there after 2 ms, a search ends within 1.3 ms when it is stopped, and a rare name among a million needs 10 MB more memory.
For it the processor works about twice as much in the smaller trees, because six folders are read at once.

## Many small files

10,000 texts, 116 MB, on the same disk, 25 December 2026, `--measure-copy` in a build for measuring, one round each; seconds. "Before" waited for the
disk after every line of the notes, now only after those that something else follows:

| | Now | Before | `cp -R` | `cp -cR` |
| --- | --- | --- | --- | --- |
| Copy a folder with all of them | 0.95 | 0.96 | 2.9 | 1.1 |
| Copy all of them, selected one by one | 7.4 | 8.9 | | |
| Move them | 5.5 | 6.7 | | |
| Undo the move | 9.1 | 11.5 | | |
| To the Trash (a stand-in) | 6.4 | 10.4 | | |
| Out of it again | 8.9 | 16.5 | | |
| Delete for good | 8.8 | 12.3 | | |

Items selected one by one are each done whole or not at all, with a note on the disk before; that is what takes the time.

A new number replaces an old one only when it is not worse, or the reason is written here.
