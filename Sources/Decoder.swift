import Foundation
import ImageIO

// Nikon NEF is classic TIFF. Read only directory pages and the requested JPEG.
struct Preview {
    let data: Data
    let orientation: Int
    var adobeRGB = false
    var rgbSize: (Int,Int)? = nil
    static func read(_ url: URL, small:Bool = false) throws -> Preview? {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var pages = [Int:Data]()
        func bytes(_ offset: Int, _ length: Int) throws -> Data {
            let start = offset / 16384 * 16384
            if pages[start] == nil {
                try handle.seek(toOffset: UInt64(start))
                pages[start] = try handle.read(upToCount: 32768)
            }
            let pos = offset - start
            guard let page = pages[start], pos+length <= page.count else { throw Failure("Incomplete NEF file") }
            return page.subdata(in: pos..<pos+length)
        }
        let magic = try bytes(0,4)
        let little = magic == Data([73,73,42,0])
        guard little || magic == Data([77,77,0,42]) else { return nil }
        func num(_ off: Int, _ n: Int = 4) throws -> Int {
            let part = try bytes(off,n)
            return (little ? Data(part.reversed()) : part).reduce(0) { ($0 << 8) | Int($1) }
        }
        // A Nikon type-3 MakerNote has its own TIFF header and byte order.
        func nikonAdobeRGB(_ exif:Int) throws -> Bool {
            let count = try num(exif,2)
            guard count <= 512 else { return false }
            for i in 0..<count {
                let t = exif+2+i*12
                guard try num(t,2) == 0x927c, try num(t+2,2) == 7 else { continue }
                let length = try num(t+4), note = try num(t+8)
                guard length >= 20, try bytes(note,7) == Data([78,105,107,111,110,0,2]) else { return false }
                let base = note+10, header = try bytes(base,4)
                let le = header == Data([73,73,42,0])
                guard le || header == Data([77,77,0,42]) else { return false }
                func value(_ off:Int,_ size:Int = 2) throws -> Int {
                    let part = try bytes(off,size)
                    return (le ? Data(part.reversed()) : part).reduce(0) { ($0 << 8) | Int($1) }
                }
                let dir = base + (try value(base+4,4))
                guard dir+2 <= note+length else { return false }
                let entries = try value(dir)
                guard entries <= 512, dir+2+entries*12 <= note+length else { return false }
                for j in 0..<entries {
                    let entry = dir+2+j*12
                    if try value(entry) == 0x001e, try value(entry+2) == 3,
                       try value(entry+4,4) == 1 { return try value(entry+8) == 2 }
                }
            }
            return false
        }
        var adobe = false
        var todo = [try num(4)], visited = Set<Int>(), orientation = 1
        var candidates = [(Int,Int)]()
        while let p = todo.popLast(), visited.count < 24 {
            if p == 0 || !visited.insert(p).inserted { continue }
            let count = try num(p,2)
            if count > 512 { continue }
            var fields = [Int:Int]()
            for i in 0..<count {
                let t = p+2+12*i, tag = try num(t,2)
                guard [256,257,259,262,273,274,277,279,284,330,513,514,34665].contains(tag) else { continue }
                let type = try num(t+2,2), n = try num(t+4), v = try num(t+8,type == 3 ? 2 : 4)
                if tag == 330 && n <= 24 {
                    for j in 0..<n { todo.append(n == 1 ? v : try num(v+4*j)) }
                } else if n == 1 { fields[tag] = v }
            }
            if visited.count == 1 {
                orientation = fields[274] ?? 1
                if let exif = fields[34665] { adobe = (try? nikonAdobeRGB(exif)) == true }
            }
            // Nikon IFD0 often contains a tiny, uncompressed 8-bit RGB strip.
            if small, fields[259] == 1, fields[262] == 2, fields[277] == 3,
               (fields[284] ?? 1) == 1, let w = fields[256], let h = fields[257],
               (1...288).contains(w), (1...288).contains(h),
               let offset = fields[273], let length = fields[279], length == 3*w*h {
                try handle.seek(toOffset:UInt64(offset))
                if let data = try handle.read(upToCount:length), data.count == length {
                    return Preview(data:data,orientation:orientation,adobeRGB:adobe,rgbSize:(w,h))
                }
            }
            if let o = fields[513], let l = fields[514] { candidates.append((o,l)) }
            if fields[259] == 6 || fields[259] == 7, let o = fields[273], let l = fields[279] {
                candidates.append((o,l))
            }
            todo.append(try num(p+2+12*count))
        }
        for (off,len) in candidates.sorted(by: { small ? $0.1 < $1.1 : $0.1 > $1.1 }) where len > (small ? 512 : 32768) && len < 100_000_000 {
            try handle.seek(toOffset: UInt64(off))
            if let data = try handle.read(upToCount: len), data.count == len, data.starts(with:[255,216]) {
                // Respect an explicit ICC profile in the JPEG over the camera setting.
                let assign = adobe && data.prefix(65536).range(of:Data("ICC_PROFILE\0".utf8)) == nil
                return Preview(data:data,orientation:orientation,adobeRGB:assign)
            }
        }
        return nil
    }
}

enum Decoder {
    static func load(_ url: URL, display:CGColorSpace? = nil, cancelled:()->Bool = { false }) -> CGImage? {
        if url.pathExtension.lowercased() == "nef", let p = try? Preview.read(url),
           let src = CGImageSourceCreateWithData(p.data as CFData,nil),
           !cancelled(), let image = render(src, orientation:p.orientation, minimum:1600, adobeRGB:p.adobeRGB,display:display) { return image }
        guard !cancelled(), let src = CGImageSourceCreateWithURL(url as CFURL,nil) else { return nil }
        return render(src,display:display)
    }
    static func thumbnail(_ url:URL) -> CGImage? {
        var orientation = 1, adobe = false
        let source:CGImageSource?
        if url.pathExtension.lowercased() == "nef", let p = try? Preview.read(url,small:true) {
            orientation = p.orientation
            adobe = p.adobeRGB
            if let (w,h) = p.rgbSize, let provider = CGDataProvider(data:p.data as CFData),
               let rgb = CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:24,bytesPerRow:3*w,
                                 space:CGColorSpace(name:adobe ? CGColorSpace.adobeRGB1998 : CGColorSpace.sRGB)!,bitmapInfo:[],
                                 provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent) {
                return pixels(rgb,rotation:orientation)
            }
            source = CGImageSourceCreateWithData(p.data as CFData,nil)
        } else {
            source = CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary)
        }
        guard let source else { return nil }
        return render(source,orientation:orientation,thumbnail:true,adobeRGB:adobe)
    }

    static func render(_ src: CGImageSource, orientation: Int = 1, minimum: Int = 0, thumbnail:Bool = false, adobeRGB:Bool = false, display:CGColorSpace? = nil) -> CGImage? {
        guard let props = CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int, max(w,h) >= minimum else { return nil }
        let embedded = props[kCGImagePropertyOrientation] as? Int ?? 1
        let rotation = embedded == 1 ? orientation : embedded
        let decoded: CGImage?
        if thumbnail {
            decoded = CGImageSourceCreateThumbnailAtIndex(src,0,[
                kCGImageSourceCreateThumbnailFromImageIfAbsent:true,
                kCGImageSourceThumbnailMaxPixelSize:288,
                kCGImageSourceShouldCacheImmediately:true
            ] as CFDictionary)
        } else {
            decoded = CGImageSourceCreateImageAtIndex(src,0,
                [kCGImageSourceShouldCache:true,kCGImageSourceShouldCacheImmediately:true] as CFDictionary)
        }
        guard let image = decoded else { return nil }
        if adobeRGB, let space = CGColorSpace(name:CGColorSpace.adobeRGB1998),
           let tagged = image.copy(colorSpace:space) {
            return pixels(tagged,rotation:rotation,display:display)
        }
        return pixels(image,rotation:rotation,display:display)
    }

    private static func pixels(_ image:CGImage, rotation:Int, display:CGColorSpace? = nil) -> CGImage? {
        // Materialize pixels now so Core Animation never triggers JPEG decoding on first display.
        let swap = (5...8).contains(rotation)
        let width = swap ? image.height : image.width, height = swap ? image.width : image.height
        let rgb = display ?? image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
            ?? CGColorSpace(name:CGColorSpace.sRGB)!
        guard let ctx = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
            space:rgb,bitmapInfo:CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            else { return nil }
        ctx.translateBy(x:CGFloat(width)/2,y:CGFloat(height)/2)
        switch rotation {
        case 2: ctx.scaleBy(x:-1,y:1)
        case 3: ctx.rotate(by:.pi)
        case 4: ctx.scaleBy(x:1,y:-1)
        case 5: ctx.rotate(by: -.pi/2); ctx.scaleBy(x:1,y:-1)
        case 6: ctx.rotate(by: -.pi/2)
        case 7: ctx.rotate(by: .pi/2); ctx.scaleBy(x:1,y:-1)
        case 8: ctx.rotate(by: .pi/2)
        default: break
        }
        let x = CGFloat(image.width), y = CGFloat(image.height)
        ctx.draw(image,in:CGRect(x:-x/2,y:-y/2,width:x,height:y))
        return ctx.makeImage()
    }
}

import CoreImage

enum Development {
    private static let context = CIContext(options:[.cacheIntermediates:false])
    static func render(_ url:URL, display:CGColorSpace? = nil) -> CGImage? {
        guard let raw = CIRAWFilter(imageURL:url) else { return nil }
        raw.isDraftModeEnabled = false
        raw.scaleFactor = 1
        guard let output = raw.outputImage else { return nil }
        return context.createCGImage(output,from:output.extent,format:.RGBAh,
                                     colorSpace:display ?? CGColorSpace(name:CGColorSpace.displayP3)!)
    }
}
