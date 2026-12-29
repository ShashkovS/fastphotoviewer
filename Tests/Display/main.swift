import AppKit

// Time assignment through the real viewer and CA flush, excluding decoding and display scanout.
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let viewer = Viewer(frame:NSRect(x:0,y:0,width:960,height:640))
let window = NSWindow(contentRect:viewer.bounds,styleMask:[.titled,.closable],backing:.buffered,defer:false)
window.contentView = viewer
window.title = "FastPhotoViewer · Display timing"
window.center()
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps:true)
let display = window.screen!.colorSpace!.cgColorSpace!
let source = CGColorSpace(name:CGColorSpace.adobeRGB1998)!
let ctx = CGContext(data:nil,width:6016,height:4016,bitsPerComponent:8,bytesPerRow:0,
    space:source,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
let gradient = CGGradient(colorSpace:source, colorComponents:[0,0.2,0.4,1,0.2,0.8,0.7,1],locations:nil,count:2)!
ctx.drawLinearGradient(gradient,start:.zero,end:CGPoint(x:6016,y:4016),options:[])
let data = NSMutableData()
let dst = CGImageDestinationCreateWithData(data,"public.jpeg" as CFString,1,nil)!
CGImageDestinationAddImage(dst,ctx.makeImage()!,nil)
precondition(CGImageDestinationFinalize(dst))
let src = CGImageSourceCreateWithData(data,nil)!
var times = [[Double](),[Double]()]
func run(_ n:Int) {
    if n == 14 {
        for i in 0...1 {
            let sorted = times[i].dropFirst().sorted()
            print(i == 0 ? "source" : "display","median main-thread ms",sorted[sorted.count/2],sorted)
        }
        exit(0)
    }
    let i = n % 2
    DispatchQueue.global(qos:.userInitiated).async {
        let image = autoreleasepool { Decoder.render(src,display:i == 0 ? nil : display)! }
        DispatchQueue.main.async {
            let start = CACurrentMediaTime()
            viewer.image = image
            window.displayIfNeeded()
            CATransaction.flush()
            times[i].append((CACurrentMediaTime()-start)*1000)
            DispatchQueue.main.asyncAfter(deadline:.now()+0.05) { run(n+1) }
        }
    }
}
DispatchQueue.main.asyncAfter(deadline:.now()+0.3) { run(0) }
app.run()
