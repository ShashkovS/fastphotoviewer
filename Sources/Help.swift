import AppKit

final class ViewerHelp: NSView {
    private static let topics: [(String, [(String,String)])] = [
        ("Browsing", [
            ("⌘O", "Open a folder. To refresh the list after files change on disk, open the folder again."),
            ("Finder", "Open a photo with FastPhotoViewer to start there and browse its neighbors in filename order. You can press the arrow keys while the folder is still loading."),
            ("←   →   Space", "Go back or forward. Space advances one frame. You can also use the mouse wheel or scroll with two fingers on the trackpad."),
            ("Home  /  Fn + ←", "Jump to the first photo by name."),
            ("Top edge", "Move the pointer to the top of the window to reveal the filmstrip. Scroll through the thumbnails and click one to jump to that frame."),
            ("Filmstrip slider", "Click or drag the bar below the thumbnails to move through a long series. Move the pointer down to hide the filmstrip."),
            ("F", "Toggle full screen. Photos fit the screen when you open them. Small photos stay at their native size."),
            ("Esc", "Close Help, hide the filmstrip, unlock 100% zoom or leave full screen, one step at a time."),
            ("F1  /  Fn + F1", "Toggle Help. Hold Fn if F1 adjusts brightness. Use ← and → to switch topics. Scroll with ↑, ↓, Page Up, Page Down or Space. ⌘ means Command and ⇧ means Shift."),
            ("⌘Q", "Quit the app. If a file operation is in progress, wait for it to finish to avoid leaving an incomplete set.")
        ]),
        ("Zoom & RAW", [
            ("Hold left button", "Zoom in at the pointer. The loupe starts at 250%. Magnified pixels stay sharp so you can judge focus."),
            ("⌘+   ⌘−", "Adjust the loupe from 25% to 800% in steps of 25 percentage points. Each folder remembers its own setting."),
            ("Hold right button", "Inspect at 100%. Each image pixel maps to one physical screen pixel."),
            ("Enter  /  Return", "Lock 100% zoom at the pointer without holding a button. Press again to fit the photo to the window."),
            ("Drag", "Pan the magnified image with your mouse or trackpad."),
            ("Zoom + ←  →", "Compare the same area across a burst while holding either button or using locked zoom."),
            ("R", "Develop the NEF at full resolution with Apple Core Image. Press R again or change frames to return to the fast preview. Lightroom edits stored in XMP files are not applied."),
            ("NEF previews", "When there is no separate JPEG, the viewer uses the embedded Nikon preview or the system decoder. Press R to inspect the full sensor image."),
            ("[  /  ⇧⌘R", "Rotate 90° counterclockwise."),
            ("]  /  ⌘R", "Rotate 90° clockwise. Rotation is saved on this Mac for the photo, thumbnail and RAW view. The originals stay unchanged.")
        ]),
        ("Picks", [
            ("K", "Pick the entire shot. Choose a separate destination folder the first time. If the viewer is still finding related files, it waits for the full set."),
            ("⇧K", "Remove a pick. This removes recognized copies or hard links from the picks folder without using the Trash. The originals stay in place."),
            ("⌘D", "Choose or change the picks folder. When you reopen a shoot, choose the same destination to see your previous picks."),
            ("✓ PICKED", "All files for this shot are in the picks folder. If the set is incomplete, press K to add missing files."),
            ("Hard links", "On the same volume, each pick is a hard link. Editing a file through a hard link changes the original. If linking fails, you can choose to make copies instead."),
            ("Other volumes", "Transfers between your Mac and a NAS use regular copies in either direction. All files go into a single folder."),
            ("Name conflict", "FastPhotoViewer will not overwrite a different file with the same name. Use ⌘D to choose another folder."),
            ("Capture times", "Before K, ⇧K or Delete, the viewer compares capture times for JPEG and NEF files in different folders. A mismatch blocks the action. If a date is missing, check both paths before confirming."),
            ("Access errors", "If a related folder cannot be read, picking and deleting affected shots are disabled. Restore access and reopen the folder with ⌘O.")
        ]),
        ("Copy & Trash", [
            ("⌘C", "Copy the entire photo as an sRGB JPEG with rotation applied, without overlays or cropping. Even in RAW view, this uses the regular photo or the NEF preview. Wait for the copy confirmation, then paste with ⌘V in another app."),
            ("⇧⌘C", "Copy the original files for the shot, including NEF and XMP. Keep the source folder available until you paste."),
            ("Delete  /  ⌘Delete", "Move the ORIGINAL files for the shot to the Trash, including related files in other folders. To remove a pick only, use ⇧K."),
            ("⌘Z", "Restore the last trashed set to its original folders. Repeat to restore earlier sets. Undo history lasts until you quit."),
            ("NAS Trash", "If macOS Trash is unavailable on a network volume, files move into a hidden .FastPhotoViewer-Trash folder beside each original. These folders are never emptied automatically."),
            ("Recovery", "A name conflict or changed file identity after reconnecting a NAS can prevent automatic recovery. Check the Trash manually. In Finder, press ⇧⌘. to reveal hidden folders.")
        ]),
        ("Files", [
            ("Formats", "JPG, JPEG, HEIC, HEIF, PNG, TIF, TIFF and Nikon NEF. Files with the same base name form one shot, ignoring case. JPEG takes priority."),
            ("Sidecars", "Each shot includes its versions and any matching XML, XMP, DOP, PP3, NKSC, AAE, ON1, JSON and WAV files. Double extensions such as DSC_0123.NEF.xmp work too."),
            ("Finding a JPEG", "For a NEF, the viewer checks the current folder first, then searches parent folders up to the volume root."),
            ("Finding a NEF", "For a JPEG, the viewer checks the current folder first. If it has ten or fewer subfolders, it checks one level down, starting with RAW."),
            ("XMP from Finder", "Opening an XMP file shows its matching photo in the same folder. If there is no match, the viewer displays the metadata as text."),
            ("Large folders", "Only shots from the selected folder appear in the list. Hidden files and symbolic links are skipped. The viewer decodes neighboring frames ahead of time, favoring your direction of travel.")
        ])
    ]
    private final class Page: NSView { override var isFlipped: Bool { true } }
    private let panel = NSView()
    private let title = NSTextField(labelWithString:"FastPhotoViewer Help")
    private let close = NSButton(title:"Close  ·  Esc",target:nil,action:nil)
    private let tabs = NSSegmentedControl(labels:topics.map { $0.0 },trackingMode:.selectOne,target:nil,action:nil)
    private let scroll = NSScrollView()
    private let page = Page()
    private var rows = [(NSTextField,NSTextField)]()
    var dismiss: (() -> Void)?
    var section: Int { tabs.selectedSegment }
    override var acceptsFirstResponder: Bool { true }

    override init(frame:NSRect) {
        super.init(frame:frame)
        appearance = NSAppearance(named:.darkAqua)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.65).cgColor
        panel.wantsLayer = true
        panel.layer?.backgroundColor = NSColor(white:0.115,alpha:1).cgColor
        panel.layer?.cornerRadius = 18
        panel.layer?.borderWidth = 1
        panel.layer?.borderColor = NSColor.white.withAlphaComponent(0.17).cgColor
        addSubview(panel)
        title.font = .systemFont(ofSize:21,weight:.semibold)
        title.textColor = .white
        close.target = self
        close.action = #selector(closeHelp)
        tabs.target = self
        tabs.action = #selector(selectTopic)
        tabs.selectedSegment = 0
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = page
        for v in [title,close,tabs,scroll] as [NSView] { panel.addSubview(v) }
        selectTopic()
    }
    required init?(coder:NSCoder) { fatalError() }

    @objc private func closeHelp() { dismiss?() }
    @objc private func selectTopic() {
        for v in page.subviews { v.removeFromSuperview() }
        rows = Self.topics[section].1.map { key,body in
            let a = NSTextField(wrappingLabelWithString:key)
            let b = NSTextField(wrappingLabelWithString:body)
            a.font = .systemFont(ofSize:14,weight:.semibold)
            a.textColor = key.hasPrefix("Delete") ? .systemOrange : .systemMint
            b.font = .systemFont(ofSize:14)
            b.textColor = .white
            page.addSubview(a)
            page.addSubview(b)
            return (a,b)
        }
        needsLayout = true
        layoutSubtreeIfNeeded()
        page.scroll(.zero)
        window?.makeFirstResponder(self)
    }
    override func layout() {
        super.layout()
        let w = min(840,max(0,bounds.width-32)), h = min(750,max(0,bounds.height-32))
        panel.frame = CGRect(x:(bounds.width-w)/2,y:(bounds.height-h)/2,width:w,height:h)
        title.frame = CGRect(x:24,y:h-49,width:max(0,w-190),height:30)
        close.frame = CGRect(x:w-158,y:h-50,width:138,height:32)
        tabs.frame = CGRect(x:21,y:h-94,width:max(0,w-42),height:32)
        scroll.frame = CGRect(x:22,y:16,width:max(0,w-44),height:max(0,h-124))
        let width = scroll.contentSize.width
        let col = min(192,width*0.29)
        var y:CGFloat = 8
        for (a,b) in rows {
            func place(_ label:NSTextField,_ x:CGFloat,_ width:CGFloat) -> CGFloat {
                let size = NSSize(width:max(1,width),height:CGFloat.greatestFiniteMagnitude)
                let height = ceil(label.cell!.cellSize(forBounds:NSRect(origin:.zero,size:size)).height)+2
                label.frame = CGRect(x:x,y:y,width:size.width,height:height)
                return height
            }
            y += max(place(a,0,col-10),place(b,col,width-col-14))+16
        }
        page.frame.size = NSSize(width:width,height:y)
    }
    override func mouseDown(with event:NSEvent) {
        if !panel.frame.contains(convert(event.locationInWindow,from:nil)) { closeHelp() }
    }
    override func scrollWheel(with event:NSEvent) {}
    private func scrollBy(_ delta:CGFloat) {
        let clip = scroll.contentView
        let target = clip.bounds.offsetBy(dx:0,dy:delta)
        clip.scroll(to:clip.constrainBoundsRect(target).origin)
        scroll.reflectScrolledClipView(clip)
    }
    override func keyDown(with event:NSEvent) {
        switch event.keyCode {
        case 53,122: if !event.isARepeat { closeHelp() }
        case 123,124:
            tabs.selectedSegment = (section + (event.keyCode == 123 ? -1 : 1) + Self.topics.count) % Self.topics.count
            selectTopic()
        case 125: scrollBy(48)
        case 126: scrollBy(-48)
        case 121,49: scrollBy(scroll.contentSize.height*0.9)
        case 116: scrollBy(-scroll.contentSize.height*0.9)
        default: break
        }
    }
}
