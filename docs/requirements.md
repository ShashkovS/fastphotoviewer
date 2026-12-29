# Design goals and test scenarios

FastPhotoViewer is a personal macOS viewer inspired by the speed and controls of FastPictureViewer Professional for Windows. The main workload is reviewing bursts of 30 MB Nikon NEFs over a network share. The reference machine is a MacBook Pro with 32 GB of memory. Ratings and histograms are outside the scope of the viewer.

## Opening and browsing

- Start decoding a file from Finder immediately, both on launch and when the app is running. Preserve the selected shot when its other versions are discovered.
- Start showing photos before counting all entries in a folder of 3,000 shots. Accept arrow keys while listing files. Keep directory reads, EXIF checks and decoding off the main thread.
- Sort naturally by filename. Do not add unrelated frames from other folders or follow symbolic links. Skip hidden files.
- Prefetch more images in the direction of travel. The current window includes up to 12 ahead and three behind, with a 3 GiB budget for decoded frames. Temporary buffers, GPU resources and RAW development use additional memory.
- Convert pixels to the display profile while decoding. Refresh the cache when moving between displays with different profiles. Discard work that is no longer relevant after a jump.
- Load filmstrip thumbnails on demand, with two nearby items on each side and at most two concurrent reads. The thumbnail cache targets 64 MiB and 320 items. Prefer the small RGB strip in supported NEFs.

## Reviewing sharpness

- Start full screen. Fit the image without enlarging small photos. Hold the left mouse button to zoom at the pointer. Save zoom per folder. Hold the right button or press Enter to inspect at 100%.
- Preserve the relative anchor when moving through a burst. Pan using the delta from the previous pointer event. Magnify without smoothing.
- Rotate in 90° increments. Store rotation locally by file path and apply it to the preview, thumbnail and developed RAW. Never rewrite EXIF.
- Prefer a separate JPEG, then a large embedded Nikon preview for an unpaired NEF. Honor the embedded ICC profile. When the JPEG has no ICC profile, use the Nikon MakerNote setting for Adobe RGB.
- Let R develop the full RAW using Core Image without draft mode. Keep the preview visible during development and cache the last two results. Return to the preview on navigation.
- Make the complete keyboard guide accessible from F1 and the Help menu. File actions must not run while browsing Help.

## File sets and picks

- Group case-insensitive base names, including sidecars. Search the same folder first. Look for an ancestor JPEG when opening a NEF. For a JPEG, look for a NEF one level down only when there are at most ten visible subfolders.
- Delay picks until related files have been identified. For cross-folder pairs compare EXIF DateTimeOriginal before changing files. Block mismatches, ask when dates are absent and fail closed when a required folder was unreadable.
- Pick all versions into one destination. Use hard links on one volume and ordinary copies between volumes. Offer copies if linking fails. Do not overwrite unrelated files.
- Show a picked badge only for a complete set. Removing a pick must leave originals intact. Recognize local copies by recorded source path and destination identity, size and timestamps. Concurrent external edits can invalidate these checks.
- Trash all originals for a shot, including versions in other folders. Restore each file to its own directory on undo. Never overwrite occupied paths. If macOS Trash is unavailable on a NAS, use a hidden .FastPhotoViewer-Trash directory next to each original.
- Copy a JPEG for direct pasting even without a separate JPEG file. Offer file references for the complete set through a separate shortcut.

## Verification

Run the test targets listed in the [README](../README.md). Use disposable fixtures for file changes. For manual network testing, mount a read-only archive and use a separate temporary local picks folder.

| Fixture | Expected behavior |
| --- | --- |
| JPEG in a shoot folder and matching NEF and XMP in RAW | Opening either folder yields the same set of three files |
| A mixed folder of JPEG-only, NEF-only and complete sets | Each base name appears once. R works on supported NEFs |
| An unrelated NEF with a reused camera number and a different date | Pick and Delete are blocked |
| A RAW folder that disappears during the scan | The affected shot cannot be marked as fully picked |
| A 3,000-entry folder opened at frame 1,500 | Immediate navigation to 1,499 or 1,501 works before pairing finishes |
| An occupied restore path | Undo preserves the new file and reports the conflict |

The folder benchmark measures readiness of decoded pixels. The display test separately measures assignment through Core Animation flush on the main thread. Neither measurement includes physical display scanout.
