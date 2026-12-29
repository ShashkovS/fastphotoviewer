import AppKit
import ImageIO

enum Clipboard {
    static let jpeg = NSPasteboard.PasteboardType("public.jpeg")

    // Produce image data, not a file reference. Bake in rotation and convert for messengers.
    static func encode(_ image:CGImage, turns:Int) -> Data? {
        let w = image.width, h = image.height
        let width = turns%2 == 0 ? w : h, height = turns%2 == 0 ? h : w
        guard let ctx = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
              space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return nil }
        ctx.translateBy(x:CGFloat(width)/2,y:CGFloat(height)/2)
        ctx.rotate(by:-CGFloat(turns) * .pi/2)
        ctx.draw(image,in:CGRect(x:-CGFloat(w)/2,y:-CGFloat(h)/2,width:CGFloat(w),height:CGFloat(h)))
        let data = NSMutableData()
        guard let output = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithData(data,"public.jpeg" as CFString,1,nil) else { return nil }
        CGImageDestinationAddImage(dest,output,[kCGImageDestinationLossyCompressionQuality:0.94] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    static func writeImage(_ data:Data, to board:NSPasteboard) -> Bool {
        let item = NSPasteboardItem()
        guard item.setData(data,forType:jpeg) else { return false }
        item.setDataProvider(provider,forTypes:[.tiff])
        board.clearContents()
        return board.writeObjects([item])
    }
    static func writeFiles(_ files:[URL], to board:NSPasteboard) -> Bool {
        guard !files.isEmpty else { return false }
        board.clearContents()
        return board.writeObjects(files.map { $0 as NSURL })
    }
    // Only expand a large JPEG into TIFF if the receiving app requests it.
    private static let provider = TIFFProvider()
    private final class TIFFProvider: NSObject, NSPasteboardItemDataProvider {
        func pasteboard(_ pasteboard:NSPasteboard?, item:NSPasteboardItem,
                        provideDataForType type:NSPasteboard.PasteboardType) {
            if let data = item.data(forType:Clipboard.jpeg), let tiff = NSBitmapImageRep(data:data)?.tiffRepresentation {
                item.setData(tiff,forType:type)
            }
        }
    }
}
