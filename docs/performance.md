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

The menus the program draws itself, a debug build without a screen, the middle of 21, twice: the largest menu of a file is there and
drawn 6.4 and 6.7 ms after the click. 5.2 ms of that go into what stands in it, as with the menus of macOS before; those needed up to
0.4 ms more only to be measured, without their drawing. Nothing of a menu stays in memory once it is closed.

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

The whole of it again in the night of 25 December 2026, nobody else at the Mac, load 2 to 5. The window stands by itself instead of being tiled:

| | Third version | Second version |
| --- | --- | --- |
| Start until the first picture, usually / the first time after a build | 88 to 109 ms / 535 to 603 ms | 99 / 460 ms |
| Into a folder with 100 files | 5 to 9 ms | 5 to 8 ms |
| Into 10,000 files, the first time / again | 84 to 125 / 41 to 70 ms | 118 to 140 / 30 to 67 ms |
| Into 100,000 files, the first time / while macOS still knows it | 1.0 to 1.1 s / 0.2 to 0.3 s | 1.1 / 0.3 s |
| New tab, other tab, close it | 65, 7, 5 ms | |
| New window, close it | 42, 12 ms | |
| To columns, to the grid, to the list | 23 to 29, 15 to 17, 12 to 15 ms | 34, –, 12 ms |

| Late frames, longest frame at 120 Hz | Third version | Second version |
| --- | --- | --- |
| List: 10,000 names, slow and fast; 400 new programs | 0 %, 8.3 ms | 0 %, 8.3 ms |
| List: 300 kinds of files, first time | 0.3 %, 17.1 ms (one frame) | 0 %, 8.3 ms |
| Columns, 10,000 names | 0 %, 8.3 ms | 0 %, 8.3 ms |
| Grid: 300 photos of 12 million points never seen before; 10,000 names | 0 %, 8.3 ms | |
| Arrow held, 10,000 names; with previews | 0 %, 8.3 ms; 0.3 %, 17.4 ms | |
| Changing tabs six times a second | 0 %, 8.3 ms | |
| Changing the size of the window | 0.4 %, 17.0 ms (one frame) | 0.4 %, 16.7 ms |
| Typing a name among 10,000, three runs | 0.6 to 3.3 %, 16.7 to 19.9 ms | |

Memory, both versions by turns in the same minute and the same way:

| | Third version | Second version |
| --- | --- | --- |
| At the first picture, and after six quiet seconds | 30, 30 MB; 30, 31 MB | 31, 31 MB; 31, 31 MB |
| After visiting folders with 100,000 and 10,000 files, quiet | 53 to 55 MB | 59 to 65 MB |
| One tab after nine folders, quiet | 42 MB | |
| Nine tabs more, quiet | 43 MB | |

Later that night the window got pictures with 8 instead of 16 bits for each colour, which macOS takes by itself on a screen like this one. The same
build with and without it, by turns, two runs each: 23 instead of 31 MB at the first picture, 49 instead of 56 MB after visiting folders, 44 instead of
62 MB ten seconds after the list of commands was open. Frames as before, none late in the list, the columns and the grid (one of about 2,400 was).

Nothing of the colours is lost by it: made-up pictures with Display P3 colours and slow gradients, in the grid and in the preview, light, dark and
see-through, differ in no point by more than 1.5 of 255 steps, in 8 x 8 points together by half a step; the strongest P3 colours are exactly the same.

The list of commands blocked the program for 81 to 88 ms the first time, because macOS loads its Writing Tools with the first text field. Fields for
names and words don't use them now, and 34 to 41 ms are left, which macOS needs for its input of text. Later openings take one or two frames.
Two hours later the same build took 77 ms: macOS looked for a code to fill in, with a window of its own, and drew more slowly. The fields now say that
they are for names, and it is 67 to 70 ms at that hour, with half as many late frames.

At the end of the night the final state was measured again beside the second version, by turns, load 1 to 5:

| | Final state | Second version |
| --- | --- | --- |
| Start without a window, 100 and 10,000 files, 25 starts each, middle | 70, 71 ms | 69, 78 ms |
| Start with a window until the first picture; the first time after a build | 84 to 86 ms; 691 ms | 81 to 91 ms; 558 ms |
| Into 10,000 files; into 100,000 | 76 to 93; 283 to 320 ms | 76 to 173; 301 to 312 ms, twice 1.3 s |
| List, columns, grid, 10,000 names; 400 new programs; 300 pictures | no late frame, longest 8.3 ms | no late frame (no grid) |
| Work for one frame in the list, middle | 1.6 ms | 2.2 ms |
| Typing a name among 10,000 | 2.2 % late, longest 19.8 ms | 2.2 %, 19.3 ms |
| Memory at rest; after visiting folders | 23; 51 to 52 MB | 31; 64 MB |
| A rare name among 10,000, 100,000 and 1,000,000 items | 7, 71, 1,010 to 1,120 ms | 26, 264, 15,600 to 16,100 ms |
| A word in texts, 100,000 items | 248 ms | |
| 10,000 texts, same disk, selected one by one: copy, move, undo, Trash, out of it | 9.5, 5.9, 8.8, 5.5, 8.5 s | 11.5, 7.7, 12.7, 7.6, 12.7 s |
| The folder with all of them, same disk, other disk | 1.2, 3.2 s | 1.1, 9.4 s |
| 500 texts selected one by one to another disk, middle of ten | 0.42 s | 0.49 s |

While something moves, macOS keeps pictures of the window for the screen, about 90 MB, and takes them back after a few seconds; so 130 to 160 MB
right after scrolling are not what the program keeps. A tab that is not seen costs about 0.2 MB. In ten seconds at rest the program uses the
processor for 1 to 5 thousandths of a second. The first visit of 100,000 files waits for the disk, in every version alike.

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

10,000 texts, 116 MB, on the same disk, 25 December 2026, `--measure-copy` in a build for measuring, two rounds each, load 2 to 9; seconds. "Before"
waited for the disk after every line of the notes, now only after those that something else follows, and once more before the hidden folder goes:

| | Now | Before | `cp -R` | `cp -cR` |
| --- | --- | --- | --- | --- |
| Copy a folder with all of them | 0.94 to 1.03 | 0.96 | 2.9 | 1.1 |
| Copy all of them, selected one by one | 7.9 to 8.4 | 8.9 | | |
| Move them | 5.3 | 6.7 | | |
| Undo the move | 8.4 to 12.4 | 11.5 | | |
| To the Trash (a stand-in) | 6.0 | 10.4 | | |
| Out of it again | 8.4 | 16.5 | | |
| Delete for good | 7.6 | 12.3 | | |

To another disk, here an APFS disk image on the same SSD, three rounds each:

| | Theke | `cp -R` |
| --- | --- | --- |
| One file of 5 GB | 4.5 to 6.6 | 3.4 to 8.1 |
| The folder with 10,000 texts | 2.2 to 3.6 | 1.8 to 4.3 |

Items selected one by one are each done whole or not at all, with a note on the disk before; that is what takes the time.
Copies to another disk are noted in groups of 1, 2, 4 and up to 128, each with one wait until its note has really arrived, so that a power cut leaves
no broken copy unnoticed. 500 small files selected one by one take 0.40 to 0.48 s there, in two of ten rounds 1.2 s; the 11 waits are 0.04 s of it.
One wait for each took 2.6 s.

A new number replaces an old one only when it is not worse, or the reason is written here.
