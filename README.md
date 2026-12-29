<p align="center">
  <img src="Assets/AppIcon.png" width="116" alt="FastPhotoViewer icon">
</p>

<h1 align="center">FastPhotoViewer</h1>
<p align="center">A native macOS photo viewer for comparing bursts and picking shots straight from a NAS.</p>
<p align="center">
  <a href="https://github.com/ShashkovS/fastphotoviewer/releases/latest"><strong>Download for Mac</strong></a>
  · <a href="#keyboard-and-mouse">Shortcuts</a>
  · <a href="#build-and-test">Build from source</a>
</p>
<p align="center">macOS 14+ · Apple Silicon and Intel · Swift and AppKit</p>

![FastPhotoViewer showing the filmstrip above an alpine landscape](docs/viewer.png)

Open a photo in Finder. Press **Enter** over a detail, then use **←** and **→** to compare that same spot across a burst. Press **K** to keep the winning shot with its RAW file and sidecars. No import or catalog setup is needed.

FastPhotoViewer reads embedded Nikon previews, decodes neighboring frames in advance, and converts them to the display profile off the main thread. You can start browsing before it finishes finding related files.

## Install

1. Download the **Universal ZIP** from [Releases](https://github.com/ShashkovS/fastphotoviewer/releases/latest), unzip it, and drag FastPhotoViewer.app into Applications.
2. Launch the app and choose a folder, or use **Open With → FastPhotoViewer** in Finder.
3. Press **F1** for the built-in guide. Use **Fn + F1** if F1 adjusts brightness.

The downloadable build has an ad hoc signature and has not been notarized by Apple. If macOS cannot verify the developer, proceed only if you trust the download. See [Apple’s instructions for opening an app from an unidentified developer](https://support.apple.com/en-us/102445). You can also build locally.

## Keyboard and mouse

| Control | Action |
| --- | --- |
| ⌘O | Open a folder or reopen it to refresh the list |
| ← / →, Space, trackpad or wheel | Browse in natural filename order. Space moves forward |
| Home or Fn + ← | Jump to the first shot |
| Pointer at the top edge | Reveal the filmstrip. Scroll, drag its slider, or click a thumbnail |
| Hold left button | Zoom at the pointer, initially to 250%. Drag to pan |
| ⌘+ / ⌘− | Adjust the loupe in 25-point steps from 25% to 800%, saved per folder |
| Hold right button | View at one image pixel per physical display pixel |
| Enter / Return | Lock or unlock 100% zoom. Use the arrows to compare frames |
| R | Toggle full-resolution NEF development |
| [ / ] or ⇧⌘R / ⌘R | Rotate left or right for viewing. Original files stay unchanged |
| K / ⇧K | Pick or unpick a shot with its related files |
| ⌘D | Choose a picks folder or reconnect to an existing one |
| ⌘C / ⇧⌘C | Copy an sRGB JPEG for pasting into chat, or copy the original files |
| Delete or ⌘Delete | Move the **originals** for the entire shot to the Trash |
| ⌘Z | Restore the last trashed set. Repeat to undo earlier deletions before quitting |
| F / Esc | Toggle full screen / dismiss Help, the filmstrip, locked zoom or full screen |
| F1 / ⌘Q | Show Help / quit |

<details>
<summary>Preview the built-in F1 guide</summary>

![FastPhotoViewer Help showing browsing shortcuts](docs/help.png)

</details>

## One shot, multiple files

The viewer groups files by base name, ignoring case. Opening either folder below shows one shot for `DSC_0123`. Picking it includes all three files.

```text
Shoot/
├── DSC_0123.jpg
└── RAW/
    ├── DSC_0123.NEF
    └── DSC_0123.xmp
```

- **Formats** in display priority order are JPG, JPEG, HEIC, HEIF, PNG, TIF, TIFF and Nikon NEF. An unpaired NEF uses its embedded preview when available. Press R for full-resolution Apple Core Image development. Lightroom edits in XMP files are not applied.
- **Matching** starts in the current folder. For a NEF, the viewer searches upward for a JPEG. For a JPEG, it checks immediate subfolders if there are ten or fewer, starting with RAW. Unrelated photos in other folders stay out of the list.
- **Sidecars** include XML, XMP, DOP, PP3, NKSC, AAE, ON1, JSON and WAV. Double extensions such as `DSC_0123.NEF.xmp` work too. Opening XMP in Finder shows the matching shot or, if none exists, the metadata text.
- **Clipboard** copies the standard preview with rotation applied, even in RAW view. Wait for the JPEG confirmation before pasting. When copying files, keep the source volume mounted until you paste.

## Keep your originals safe

**K** uses hard links on the same volume. Editing a hard link edits the original. If linking fails, you can choose ordinary copies. Transfers between volumes always use copies. **⇧K** removes recognized links or copies directly from the picks folder. The source files stay in place.

**Delete** moves the original set to the Trash. This can include files in other folders. Before picking, unpicking or deleting across folders, the viewer checks EXIF capture times. A mismatch blocks the action. If a date is missing, verify both paths before confirming. Photos taken in the same second can still share a timestamp. If a related folder was unreadable, restore access and reopen the folder with ⌘O.

**⌘Z** works until you quit. If macOS Trash is unavailable on a network volume, look in the hidden `.FastPhotoViewer-Trash` folder next to each original. These folders are never emptied automatically. Use ⇧⌘. in Finder to reveal them. A name conflict or changed file identity after reconnecting a NAS can prevent automatic recovery.

## Build and test

Install Apple's Command Line Tools for Xcode. The app uses system frameworks only.

```sh
make
open build/FastPhotoViewer.app
```

| Command | What it does |
| --- | --- |
| `make test` | Tests grouping, file operations, decoding, cache hits and a 3,000-entry folder using temporary fixtures |
| `make test-navigation` | Opens a short foreground AppKit test with synthetic photos and a separate pasteboard |
| `make test-display` | Compares main-thread presentation times in an AppKit window |
| `make benchmark DIR="/path/to/photos"` | Reads an existing folder to time scanning, prefetching and RAW development |
| `make release` | Builds and signs a Universal app locally and packages it with a short guide in `dist/` |

See [design goals and test scenarios](docs/requirements.md) for implementation details. The screenshot uses generated sample landscapes.
