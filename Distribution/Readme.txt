FastPhotoViewer 1.2
macOS 14 or later • Apple Silicon and Intel

Drag FastPhotoViewer.app to Applications. Open a photo from Finder with
FastPhotoViewer or press Command-O to choose a folder.

This community build is ad hoc signed. It has no Developer ID signature
or Apple notarization. If macOS cannot verify the developer, proceed only
if you trust the source. After trying to open the app, go to System Settings
→ Privacy & Security and look for Open Anyway for FastPhotoViewer.
Apple’s instructions: https://support.apple.com/en-us/102445

Quick start

F1 or Fn + F1                 Help with all features and shortcuts
← / →, wheel or trackpad      Browse neighboring shots
Pointer at the top edge       Reveal the thumbnail filmstrip
Hold left mouse button        Zoom at the pointer. Adjust with ⌘+ and ⌘−
Enter / hold right button     Lock 100% / temporarily inspect at 100%
R                             Develop a Nikon NEF at full resolution
[ and ]                       Rotate for viewing
⌘C / ⇧⌘C                      Copy a JPEG / copy all original files
⌘O / F / ⌘Q                   Open a folder / toggle full screen / quit

Picking and deleting

K picks a shot and its related files. Choose a separate folder the first time.
On one volume, picks are hard links. Editing a hard link changes the original.
Between volumes, the app makes copies. ⇧K removes a pick. ⌘D changes the
destination folder.

Delete moves the ORIGINAL files to the Trash, including matching files from
other folders. Check the paths before confirming a pair with missing capture
times. ⌘Z restores trashed files until you quit. On network volumes without
macOS Trash, look for .FastPhotoViewer-Trash beside each original.

Project: https://github.com/ShashkovS/fastphotoviewer
