import AppKit

extension Shot {
    private var rotationKeys: [String] {
        files.filter { Library.priority.contains($0.pathExtension.lowercased()) }.map { "turns." + $0.path }
    }
    var turns: Int {
        for key in rotationKeys {
            if let value = UserDefaults.standard.object(forKey:key) as? Int { return value }
        }
        return 0
    }
    func saveTurns(_ value:Int) {
        for key in rotationKeys {
            if value == 0 { UserDefaults.standard.removeObject(forKey:key) }
            else { UserDefaults.standard.set(value,forKey:key) }
        }
    }
}

final class Filmstrip: NSView {
    static let height: CGFloat = 154
    let pitch: CGFloat = 148
    private let margin: CGFloat = 16
    private let rail: CGFloat = 26
    private let cache = NSCache<NSURL,CGImage>()
    private var pending = Set<URL>()
    private var failed = Set<URL>()
    private var shots = [Shot]()
    private var selected = 0
    private var offset: CGFloat = 0
    private var hover: Int?
    private var scrubbing = false
    var choose: ((Int)->Void)?
    var maximum: CGFloat { max(0,CGFloat(shots.count)*pitch + 2*margin - bounds.width) }
    private var visible: Range<Int> {
        let start = max(0,Int((offset-margin)/pitch))
        let end = min(shots.count,Int((offset+bounds.width-margin)/pitch)+1)
        return min(start,end)..<end
    }

    override init(frame:NSRect) {
        super.init(frame:frame)
        isHidden = true
        cache.totalCostLimit = 64*1024*1024
        cache.countLimit = 320
    }
    required init?(coder:NSCoder) { fatalError() }

    func reset() {
        hide()
        shots = []
        offset = 0
        failed.removeAll()
        cache.removeAllObjects()
    }
    func update(_ list:[Shot], index:Int) {
        let changed = index != selected || list.count != shots.count
        shots = list
        selected = index
        if !isHidden {
            if changed { revealSelection() }
            else { refresh() }
        }
    }
    private func revealSelection() {
        let x = CGFloat(selected)*pitch
        if x < offset || x+pitch+2*margin > offset+bounds.width {
            offset = x+pitch/2+margin-bounds.width/2
        }
        refresh()
    }
    func show() {
        guard isHidden, !shots.isEmpty else { return }
        failed.removeAll()
        isHidden = false
        offset = (CGFloat(selected)+0.5)*pitch+margin-bounds.width/2
        refresh()
    }
    func hide() {
        isHidden = true
        hover = nil
        scrubbing = false
    }
    override func setFrameSize(_ newSize:NSSize) {
        super.setFrameSize(newSize)
        if !isHidden { refresh() }
    }
    private func refresh() {
        offset = min(maximum,max(0,offset))
        needsDisplay = true
        pump()
    }
    func cached(_ url:URL) -> CGImage? { cache.object(forKey:url as NSURL) }
    // Never queue a directory's worth of reads. Re-evaluate the viewport after each completion.
    private func pump() {
        guard !isHidden, pending.count < 2 else { return }
        let range = visible
        let mid = hover ?? (range.lowerBound+range.upperBound)/2
        let nearby = max(0,range.lowerBound-2)..<min(shots.count,range.upperBound+2)
        for i in nearby.sorted(by:{ abs($0-mid) < abs($1-mid) }) {
            let url = shots[i].image
            guard cached(url) == nil, !failed.contains(url), !pending.contains(url) else { continue }
            pending.insert(url)
            DispatchQueue.global(qos:.utility).async {
                let image = autoreleasepool { Decoder.thumbnail(url) }
                DispatchQueue.main.async {
                    self.pending.remove(url)
                    if let image {
                        self.cache.setObject(image,forKey:url as NSURL,cost:image.bytesPerRow*image.height)
                    } else { self.failed.insert(url) }
                    self.needsDisplay = true
                    self.pump()
                }
            }
            if pending.count == 2 { break }
        }
    }

    func item(at point:CGPoint) -> Int? {
        let x = point.x+offset-margin
        guard bounds.contains(point), point.y > rail, x >= 0 else { return nil }
        let i = Int(x/pitch)
        return shots.indices.contains(i) ? i : nil
    }
    func pointAt(_ point:CGPoint) {
        let next = item(at:point)
        if next != hover { hover = next; needsDisplay = true }
    }
    private func seek(_ x:CGFloat) {
        offset = maximum*(x-margin)/max(1,bounds.width-2*margin)
        hover = nil
        refresh()
    }
    func press(_ point:CGPoint) {
        scrubbing = point.y <= rail
        if scrubbing { seek(point.x) }
        else if let i = item(at:point) { choose?(i) }
    }
    func drag(_ point:CGPoint) {
        if scrubbing { seek(point.x) }
    }
    func pan(_ delta:CGFloat, at point:CGPoint) {
        offset -= delta
        refresh()
        pointAt(point)
    }

    override func draw(_ dirtyRect:NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        NSColor(white:0.045,alpha:0.96).setFill()
        bounds.fill()
        let accent = NSColor.systemMint
        for i in visible {
            let shot = shots[i]
            let card = CGRect(x:margin+CGFloat(i)*pitch-offset+3,y:rail,width:pitch-6,height:bounds.height-rail-7)
            let path = NSBezierPath(roundedRect:card,xRadius:7,yRadius:7)
            NSColor(white:hover == i ? 0.24 : 0.105,alpha:1).setFill()
            path.fill()
            if i == selected || i == hover {
                (i == selected ? accent : NSColor.white).setStroke()
                path.lineWidth = i == selected ? 2 : 1
                path.stroke()
            }
            let area = card.insetBy(dx:5,dy:5).divided(atDistance:20,from:.minYEdge).remainder
            if let image = cached(shot.image) {
                let turns = shot.turns
                let w = CGFloat(image.width), h = CGFloat(image.height)
                let scale = turns%2 == 0 ? min(area.width/w,area.height/h) : min(area.width/h,area.height/w)
                ctx.saveGState()
                ctx.translateBy(x:area.midX,y:area.midY)
                ctx.rotate(by:-CGFloat(turns) * .pi/2)
                ctx.scaleBy(x:scale,y:scale)
                ctx.draw(image,in:CGRect(x:-w/2,y:-h/2,width:w,height:h))
                ctx.restoreGState()
            }
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            style.lineBreakMode = .byTruncatingMiddle
            let text = (failed.contains(shot.image) ? "× " : "") + shot.name
            (text as NSString).draw(in:NSRect(x:card.minX+5,y:card.minY+3,width:card.width-10,height:16),
                withAttributes:[.font:NSFont.systemFont(ofSize:11,weight:.medium),.paragraphStyle:style,
                                .foregroundColor:i == selected ? accent : NSColor.white])
        }
        let track = CGRect(x:margin,y:10,width:max(1,bounds.width-2*margin),height:5)
        NSColor.darkGray.setFill()
        NSBezierPath(roundedRect:track,xRadius:2,yRadius:2).fill()
        let width = min(track.width,max(24,track.width*bounds.width/max(1,bounds.width+maximum)))
        let x = margin+(track.width-width)*offset/max(1,maximum)
        accent.setFill()
        NSBezierPath(roundedRect:CGRect(x:x,y:9,width:width,height:7),xRadius:3,yRadius:3).fill()
    }
}
