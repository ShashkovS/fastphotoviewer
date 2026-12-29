import AppKit

final class Viewer: NSView {
    private(set) var guide: ViewerHelp?
    @objc func toggleHelp() {
        if let guide {
            guide.removeFromSuperview()
            self.guide = nil
            window?.makeFirstResponder(self)
        } else {
            strip.hide()
            if !pinned { resetLoupe() }
            let guide = ViewerHelp(frame:bounds)
            guide.dismiss = { [weak self] in self?.toggleHelp() }
            guide.autoresizingMask = [.width,.height]
            self.guide = guide
            addSubview(guide)
            window?.makeFirstResponder(guide)
        }
    }
    let photo = CALayer()
    let strip = Filmstrip(frame:.zero)
    private var tracking: NSTrackingArea?
    private var stripPressed = false
    private(set) var turns = 0

    func displayTurns(_ value:Int) {
        guard turns != value else { return }
        if var a = anchor {
            for _ in 0..<((value-turns+4)%4) { a = CGPoint(x:a.y,y:1-a.x) }
            anchor = a
        }
        turns = value
        position()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect:.zero,options:[.activeInKeyWindow,.mouseMoved,.mouseEnteredAndExited,.inVisibleRect],
                                  owner:self,userInfo:nil)
        addTrackingArea(area)
        tracking = area
    }
    func trackPointer(_ p:CGPoint) {
        guard guide == nil, (anchor == nil || pinned && lastDrag == nil), !stripPressed else { return }
        if p.y >= bounds.maxY-38 { strip.show() }
        if !strip.isHidden {
            if p.y < strip.frame.minY { strip.hide() }
            else { strip.pointAt(strip.convert(p,from:self)) }
        }
    }
    override func mouseMoved(with event:NSEvent) { trackPointer(convert(event.locationInWindow,from:nil)) }
    override func mouseEntered(with event:NSEvent) { mouseMoved(with:event) }
    override func mouseExited(with event:NSEvent) { if !stripPressed { strip.hide() } }
    private func stripPoint(_ event:NSEvent) -> CGPoint? {
        let p = strip.convert(event.locationInWindow,from:nil)
        return !strip.isHidden && strip.bounds.contains(p) ? p : nil
    }
    let caption = NSTextField(labelWithString:"")
    let stamp = NSTextField(labelWithString:"")
    let center = NSTextField(labelWithString:"")
    var navigate: ((Int)->Void)?
    var command: ((String)->Void)?
    private var anchor: CGPoint?
    private var cursor = CGPoint.zero
    private var lastDrag: CGPoint?
    private(set) var pinned = false
    func resetLoupe() {
        pinned = false
        lastDrag = nil
        anchor = nil
        position()
    }
    func togglePin(at point:CGPoint) {
        if pinned { resetLoupe() }
        else {
            guard image != nil else { return }
            if anchor == nil {
                let f = photo.frame
                cursor = f.contains(point) ? point : CGPoint(x:f.midX,y:f.midY)
                anchor = CGPoint(x:(cursor.x-f.minX)/f.width,y:(cursor.y-f.minY)/f.height)
            }
            strip.hide()
            pinned = true
            right = true
            position()
        }
        command?("zoom")
    }
    private var right = false
    private var scroll: CGFloat = 0
    private var zoomKey = "zoom"
    var zoom: CGFloat = 2.5
    func restoreZoom(for folder:URL) {
        zoomKey = "zoom." + folder.path
        let saved = UserDefaults.standard.double(forKey:zoomKey)
        zoom = (0.25...8).contains(saved) ? saved : 2.5
    }
    var image: CGImage? { didSet { position() } }
    let metadata = NSScrollView()
    func showMetadata(_ contents:String,name:String) {
        let text = NSTextView(frame:metadata.contentView.bounds)
        text.isEditable = false
        text.isSelectable = true
        text.font = .monospacedSystemFont(ofSize:13,weight:.regular)
        text.textContainerInset = NSSize(width:16,height:16)
        text.autoresizingMask = [.width]
        text.isVerticallyResizable = true
        text.textContainer?.widthTracksTextView = true
        text.string = contents
        metadata.documentView = text
        metadata.isHidden = false
        caption.stringValue = "  " + name + "   ·   XMP  "
        needsLayout = true
    }
    override func hitTest(_ point:NSPoint)->NSView? {
        metadata.isHidden && guide == nil ? self : super.hitTest(point)
    }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override init(frame: NSRect) {
        super.init(frame:frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.addSublayer(photo)
        photo.minificationFilter = .trilinear
        photo.magnificationFilter = .nearest
        for label in [caption,stamp,center] {
            label.font = .monospacedSystemFont(ofSize:14,weight:.medium)
            label.textColor = .white
            label.backgroundColor = NSColor.black.withAlphaComponent(0.7)
            label.drawsBackground = true
            label.lineBreakMode = .byTruncatingMiddle
            addSubview(label)
        }
        addSubview(strip)
        metadata.hasVerticalScroller = true
        metadata.isHidden = true
        addSubview(metadata)
        stamp.textColor = .systemMint
        center.font = .systemFont(ofSize:19,weight:.medium)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        metadata.frame = NSRect(x:24,y:54,width:max(0,bounds.width-48),height:max(0,bounds.height-90))
        strip.frame = NSRect(x:0,y:bounds.height-Filmstrip.height,width:bounds.width,height:Filmstrip.height)
        position()
        for label in [caption,stamp,center] {
            // An empty NSTextField still paints its 4-point-wide background.
            label.isHidden = label.stringValue.isEmpty
            if label.isHidden { continue }
            label.sizeToFit()
            let w = min(label.frame.width,max(0,bounds.width-48))
            let x = label === center ? (bounds.width-w)/2 : label === stamp ? bounds.width-w-24 : 24
            let y = label === center ? bounds.midY : label === stamp ? bounds.height-62 : 20
            label.frame = NSRect(x:x,y:y,width:w,height:label.frame.height)
        }
    }
    private func position() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        photo.contents = image
        guard let image else { return }
        let pixel = 1 / (window?.backingScaleFactor ?? 2)
        let swap = turns%2 != 0
        let w = CGFloat(swap ? image.height : image.width), h = CGFloat(swap ? image.width : image.height)
        let fit = min(pixel,bounds.width/w,bounds.height/h)
        var rect = CGRect(x:(bounds.width-w*fit)/2,y:(bounds.height-h*fit)/2,width:w*fit,height:h*fit)
        if let a = anchor {
            let s = pixel * (right ? 1 : zoom)
            func origin(_ point:CGFloat,_ fraction:CGFloat,_ length:CGFloat,_ screen:CGFloat)->CGFloat {
                length <= screen ? (screen-length)/2 : max(screen-length,min(0,point-fraction*length))
            }
            rect = CGRect(x:origin(cursor.x,a.x,w*s,bounds.width),y:origin(cursor.y,a.y,h*s,bounds.height),width:w*s,height:h*s)
        }
        if anchor != nil {
            rect.origin.x = (rect.origin.x/pixel).rounded()*pixel
            rect.origin.y = (rect.origin.y/pixel).rounded()*pixel
        }
        photo.bounds = CGRect(x:0,y:0,width:swap ? rect.height : rect.width,height:swap ? rect.width : rect.height)
        photo.position = CGPoint(x:rect.midX,y:rect.midY)
        photo.setAffineTransform(CGAffineTransform(rotationAngle:-CGFloat(turns) * .pi/2))
    }
    private func down(_ event:NSEvent, _ secondary:Bool) {
        guard guide == nil else { return }
        if let p = stripPoint(event) {
            if !secondary { stripPressed = true; strip.press(p) }
            return
        }
        let p = convert(event.locationInWindow,from:nil)
        let f = photo.frame
        guard image != nil, f.contains(p) else { return }
        lastDrag = p
        if pinned { return }
        cursor = p
        anchor = CGPoint(x:(cursor.x-f.minX)/f.width,y:(cursor.y-f.minY)/f.height)
        right = secondary
        position()
    }
    override func mouseDown(with event:NSEvent) { down(event,false) }
    override func rightMouseDown(with event:NSEvent) { down(event,true) }
    override func mouseUp(with event:NSEvent) {
        if stripPressed {
            stripPressed = false
            trackPointer(convert(event.locationInWindow,from:nil))
            return
        }
        lastDrag = nil
        if !pinned { anchor = nil; position() }
    }
    override func rightMouseUp(with event:NSEvent) { mouseUp(with:event) }
    override func mouseDragged(with event:NSEvent) {
        if stripPressed { strip.drag(strip.convert(event.locationInWindow,from:nil)); return }
        dragLoupe(to:convert(event.locationInWindow,from:nil))
    }
    func dragLoupe(to p:CGPoint) {
        guard var a = anchor, let last = lastDrag, photo.frame.width > 0 else { return }
        lastDrag = p
        let f = photo.frame
        if f.width > bounds.width {
            a.x = max(0,min(1,(cursor.x-f.minX+p.x-last.x)/f.width))
        }
        if f.height > bounds.height {
            a.y = max(0,min(1,(cursor.y-f.minY+p.y-last.y)/f.height))
        }
        anchor = a
        position()
    }
    override func rightMouseDragged(with event:NSEvent) { mouseDragged(with:event) }
    override func scrollWheel(with event:NSEvent) {
        guard guide == nil else { return }
        if let p = stripPoint(event) {
            let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
            let delta = abs(dx) > abs(dy) ? dx : dy
            strip.pan(event.hasPreciseScrollingDeltas ? delta : delta*strip.pitch,at:p)
            return
        }
        guard event.momentumPhase.isEmpty else { return }
        if event.phase.contains(.began) { scroll = 0 }
        let d = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        guard d != 0 else { return }
        scroll += d
        if !event.hasPreciseScrollingDeltas || abs(scroll) >= 55 {
            navigate?(scroll < 0 ? 1 : -1)
            scroll = 0
        }
    }
    override func performKeyEquivalent(with event:NSEvent)->Bool {
        if event.keyCode == 122 {
            if !event.isARepeat { toggleHelp() }
            return true
        }
        if guide != nil { return false }
        if event.modifierFlags.contains(.command) {
            switch event.keyCode {
            case 8: if !event.isARepeat { command?(event.modifierFlags.contains(.shift) ? "files" : "copy") }; return true
            case 6: if !event.isARepeat { command?("restore") }; return true
            case 51,117: if !event.isARepeat { command?("trash") }; return true
            case 24,69: zoom = min(8,zoom+0.25)
            case 27,78: zoom = max(0.25,zoom-0.25)
            case 15: command?(event.modifierFlags.contains(.shift) ? "left" : "right"); return true
            case 31: command?("open"); return true
            case 2: command?("destination"); return true
            default: return super.performKeyEquivalent(with:event)
            }
            UserDefaults.standard.set(Double(zoom),forKey:zoomKey)
            position()
            command?("zoom")
            return true
        }
        return super.performKeyEquivalent(with:event)
    }
    override func keyDown(with event:NSEvent) {
        if let guide { guide.keyDown(with:event); return }
        switch event.keyCode {
        case 122: if !event.isARepeat { toggleHelp() }
        case 36,76:
            if !event.isARepeat {
                togglePin(at:convert(window?.mouseLocationOutsideOfEventStream ?? .zero,from:nil))
            }
        case 51,117: if !event.isARepeat { command?("trash") }
        case 33: command?("left")
        case 30: command?("right")
        case 115: command?("home")
        case 123: navigate?(-1)
        case 124,49: navigate?(1)
        case 15: if !event.isARepeat { command?("raw") }
        case 40: if !event.isARepeat { command?(event.modifierFlags.contains(.shift) ? "undo" : "keep") }
        case 53: if !strip.isHidden { strip.hide() } else if pinned { togglePin(at:.zero) } else if window?.styleMask.contains(.fullScreen) == true { window?.toggleFullScreen(nil) }
        case 3: window?.toggleFullScreen(nil)
        default: super.keyDown(with:event)
        }
    }
}
