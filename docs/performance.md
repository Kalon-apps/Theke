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
measurement itself makes. A window on the screen has pictures of its own, about 10 MB at this size; that is to be
measured with a shown window.

The start with 100,000 files was measured again after the review on the same day, while other builds ran on this Mac:
218 ms, and 218 ms for the version before it as well. The numbers in the table are from a quieter moment.

Since it can change files, measured on the same evening while the Mac was warm and other builds ran: 100,000 files in
271 to 313 ms, and the version before in 282 to 315 ms, by turns, so nothing got slower. 10,000 files start in 73 ms and
take 24 MB, 100,000 take 36 MB; scrolling and jumping are as in the table.

A new number replaces an old one only when it is not worse, or the reason is written here.
