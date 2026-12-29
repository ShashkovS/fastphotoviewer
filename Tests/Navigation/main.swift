import AppKit

let app = NSApplication.shared
let delegate = App()
app.setActivationPolicy(.regular)
app.delegate = delegate
let board = NSPasteboard.withUniqueName()
delegate.pasteboard = board
let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("build/"+UUID().uuidString)
let album = root.appendingPathComponent("album")
let dest = root.appendingPathComponent("picked")
let fm = FileManager.default
try fm.createDirectory(at:album.appendingPathComponent("RAW"),withIntermediateDirectories:true)
try fm.createDirectory(at:dest,withIntermediateDirectories:true)
let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:128,pixelsHigh:80,bitsPerSample:8,samplesPerPixel:3,hasAlpha:false,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
let jpeg = NSMutableData()
let encoded = CGImageDestinationCreateWithData(jpeg,"public.jpeg" as CFString,1,nil)!
CGImageDestinationAddImage(encoded,rep.cgImage!,[kCGImagePropertyExifDictionary:[kCGImagePropertyExifDateTimeOriginal:"2022:03:04 12:00:00"]] as CFDictionary)
precondition(CGImageDestinationFinalize(encoded))
let frame = { (n:Int) in album.appendingPathComponent("Test\(n).jpg") }
try (jpeg as Data).write(to:frame(1))
for n in 2...3000 { try fm.linkItem(at:frame(1),to:frame(n)) }
try (jpeg as Data).write(to:album.appendingPathComponent("RAW/test1500.nef"))
delegate.application(app,open:[frame(1500)])
var stage = 0
let start = ProcessInfo.processInfo.systemUptime
Timer.scheduledTimer(withTimeInterval:0.003,repeats:true) { timer in
    let elapsed = ProcessInfo.processInfo.systemUptime - start
    if elapsed > 10 {
        print("Timeout",stage,delegate.index,delegate.shots.count,delegate.viewer.caption.stringValue)
        try? fm.removeItem(at:root)
        exit(1)
    }
    guard delegate.window != nil else { return }
    switch stage {
    case 0:
        guard delegate.viewer.image != nil else { return }
        print("first pixels",elapsed,delegate.shots.count,delegate.shots[delegate.index].name)
        precondition(delegate.shots[delegate.index].name == "Test1500.jpg")
        let viewer = delegate.viewer
        viewer.layoutSubtreeIfNeeded()
        precondition(viewer.center.isHidden && viewer.stamp.isHidden && !viewer.caption.isHidden)
        delegate.message("Loading…")
        viewer.layoutSubtreeIfNeeded()
        precondition(!viewer.center.isHidden)
        delegate.message("")
        viewer.layoutSubtreeIfNeeded()
        precondition(viewer.center.isHidden)
        print("Empty overlays hidden and loading text restored OK")
        delegate.destination = dest
        delegate.command("keep")
        delegate.move(1)
        stage = 1
    case 1:
        guard delegate.shots.count == 3000 && delegate.viewer.image != nil && delegate.busy == 0 else { return }
        precondition(delegate.index == 1500)
        let picked = try! fm.contentsOfDirectory(atPath:dest.path)
        precondition(picked.count == 2)
        print("next",delegate.shots[delegate.index].name,"picked",picked)
        delegate.move(-1)
        delegate.move(-1)
        stage = 2
    case 2:
        guard delegate.viewer.image != nil else { return }
        precondition(delegate.index == 1498)
        print("previous",delegate.shots[delegate.index].name)
        delegate.application(app,open:[frame(2700)])
        delegate.move(-1)
        stage = 3
    case 3:
        guard delegate.shots.count == 3000 && delegate.viewer.image != nil else { return }
        print("reopen + queued left",delegate.shots[delegate.index].name)
        precondition(delegate.index == 2698)
        let viewer = delegate.viewer
        viewer.layoutSubtreeIfNeeded()
        delegate.command("right")
        precondition(viewer.turns == 1 && viewer.photo.frame.height > viewer.photo.frame.width)
        delegate.move(1)
        precondition(viewer.turns == 0)
        delegate.move(-1)
        precondition(viewer.turns == 1)
        delegate.command("left")
        precondition(viewer.turns == 0)
        viewer.trackPointer(CGPoint(x:viewer.bounds.midX,y:viewer.bounds.maxY-2))
        precondition(!viewer.strip.isHidden)
        stage = 4
    case 4:
        let strip = delegate.viewer.strip
        guard strip.cached(frame(2699)) != nil else { return }
        let mid = CGPoint(x:strip.bounds.midX,y:72)
        precondition(strip.item(at:mid) == 2698)
        strip.pan(-strip.pitch,at:mid)
        precondition(strip.item(at:mid) == 2699 && delegate.index == 2698)
        strip.press(CGPoint(x:20,y:12))
        strip.drag(CGPoint(x:strip.bounds.maxX-1,y:12))
        let end = CGPoint(x:strip.bounds.maxX-70,y:72)
        precondition(strip.item(at:end) == 2999)
        strip.press(end)
        precondition(delegate.index == 2999)
        stage = 5
    case 5:
        let viewer = delegate.viewer
        guard viewer.image != nil, viewer.strip.cached(frame(3000)) != nil else { return }
        let strip = viewer.strip
        if let bitmap = strip.bitmapImageRepForCachingDisplay(in:strip.bounds) {
            strip.cacheDisplay(in:strip.bounds,to:bitmap)
            try? bitmap.representation(using:.png,properties:[:])?.write(to:root.deletingLastPathComponent().appendingPathComponent("strip-test.png"))
        }
        viewer.trackPointer(CGPoint(x:100,y:50))
        precondition(viewer.strip.isHidden)
        print("Rotation, thumbnail loading, strip scroll, seek, selection and hide OK")
        let mid = CGPoint(x:viewer.bounds.midX,y:viewer.bounds.midY)
        viewer.togglePin(at:mid)
        precondition(viewer.pinned && viewer.photo.magnificationFilter == .nearest)
        delegate.move(-1)
        precondition(viewer.pinned)
        viewer.togglePin(at:mid)
        precondition(!viewer.pinned)
        func key(_ code:UInt16,_ chars:String,_ flags:NSEvent.ModifierFlags = []) {
            let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,
                windowNumber:delegate.window.windowNumber,context:nil,characters:chars,
                charactersIgnoringModifiers:chars,isARepeat:false,keyCode:code)!
            delegate.window.sendEvent(event)
        }
        let current = delegate.index
        let f1 = String(UnicodeScalar(NSF1FunctionKey)!)
        key(122,f1,.function)
        guard let guide = viewer.guide else { fatalError("F1 did not open help") }
        for i in 0..<5 {
            precondition(guide.section == i)
            guide.layoutSubtreeIfNeeded()
            if let bitmap = guide.bitmapImageRepForCachingDisplay(in:guide.bounds) {
                guide.cacheDisplay(in:guide.bounds,to:bitmap)
                try? bitmap.representation(using:.png,properties:[:])?.write(to:root.deletingLastPathComponent().appendingPathComponent("help-\(i).png"))
            }
            key(124,"\u{f703}",.function)
        }
        key(15,"r",.command)
        key(51,"\u{7f}")
        precondition(delegate.index == current && delegate.busy == 0 && viewer.turns == 0)
        key(53,"\u{1b}")
        precondition(viewer.guide == nil && delegate.window.firstResponder === viewer)
        key(122,f1,.function)
        key(122,f1,.function)
        precondition(viewer.guide == nil)
        print("Help sections, shortcut isolation, F1 and Esc OK")
        delegate.move(1500-delegate.index-1)
        stage = 7
    case 7:
        guard delegate.viewer.image != nil else { return }
        delegate.command("files")
        let objects = board.readObjects(forClasses:[NSURL.self],options:nil)!
        precondition(objects.count == 2)
        delegate.command("copy")
        stage = 8
    case 8:
        guard let data = board.data(forType:Clipboard.jpeg) else { return }
        precondition(data.starts(with:[255,216]))
        precondition(board.data(forType:.tiff) != nil && board.data(forType:.fileURL) == nil)
        board.releaseGlobally()
        let viewer = delegate.viewer
        let ctx = CGContext(data:nil,width:6000,height:4000,bitsPerComponent:8,bytesPerRow:0,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        viewer.image = ctx.makeImage()
        let p = CGPoint(x:viewer.bounds.midX,y:viewer.bounds.midY)
        viewer.mouseDown(with:NSEvent.mouseEvent(with:.leftMouseDown,location:viewer.convert(p,to:nil),
            modifierFlags:[],timestamp:0,windowNumber:delegate.window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!)
        let x = viewer.photo.frame.minX
        viewer.dragLoupe(to:CGPoint(x:p.x+10,y:p.y))
        viewer.dragLoupe(to:CGPoint(x:p.x+20,y:p.y))
        precondition(abs(viewer.photo.frame.minX-x+20)<1)
        print("Pin, pan and private JPEG/TIFF + file pasteboard OK")
        viewer.resetLoupe()
        if CommandLine.arguments.contains("--test-trash") {
            delegate.command("trash")
            stage = 9
        } else { stage = 11 }
    case 9:
        guard delegate.busy == 0 else { return }
        precondition(delegate.shots.count == 2999 && !fm.fileExists(atPath:frame(1500).path))
        precondition(!fm.fileExists(atPath:album.appendingPathComponent("RAW/test1500.nef").path))
        delegate.command("restore")
        stage = 10
    case 10:
        guard delegate.busy == 0 else { return }
        precondition(delegate.shots.count == 3000 && delegate.index == 1499)
        precondition(fm.fileExists(atPath:frame(1500).path))
        precondition(fm.fileExists(atPath:album.appendingPathComponent("RAW/test1500.nef").path))
        print("AppKit trash and restore OK")
        stage = 11
    default:
        try! fm.removeItem(at:root)
        timer.invalidate()
        exit(0)
    }
}
app.run()
