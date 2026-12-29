import Foundation
import ImageIO

let fm = FileManager.default
let root = URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("build/"+UUID().uuidString)
let folder = root.appendingPathComponent("picked")
try fm.createDirectory(at:folder,withIntermediateDirectories:true)
defer { try? fm.removeItem(at:root) }
func file(_ name:String)->URL { root.appendingPathComponent(name) }
func check(_ value: @autoclosure () throws -> Bool) rethrows { let b = try value(); precondition(b) }
func rejects(_ body:() throws -> Void) {
    do { try body(); fatalError("unexpected success") } catch {}
}
for name in ["DSC2.NEF","dsc2.JPG","DSC2.XML","DSC2.nef.xmp","DSC10.nef","other.xml","picked/hidden.jpg"] {
    try Data("test".utf8).write(to:file(name))
}
let shots = try Library.scan(root), shot = shots[0]
precondition(shots.count == 2 && shot.name == "dsc2.JPG" && shot.files.count == 4)
let xmpCatalog = try Library.catalog(root)
precondition(xmpCatalog.linkedIndex(for:file("DSC2.nef.xmp")) == 0)
precondition(xmpCatalog.linkedIndex(for:file("other.xmp")) == nil)
let sel = Selection(folder:folder)
rejects { _ = try Selection(folder:root).apply(shot,keep:true) }
try check(sel.apply(shot,keep:true) == .complete)
try check(sel.apply(shot,keep:true) == .complete)
try fm.removeItem(at:file("picked/DSC2.XML"))
try check(sel.apply(shot) == .partial)
try check(sel.apply(shot,keep:false) == .empty)
try Data("foreign".utf8).write(to:file("picked/dsc2.JPG"))
rejects { _ = try sel.apply(shot,keep:true) }
rejects { _ = try sel.apply(shot,keep:false) }
try check(Data(contentsOf:file("picked/dsc2.JPG")) == Data("foreign".utf8))
try fm.removeItem(at:file("picked/dsc2.JPG"))
try check(sel.apply(shot,keep:true,copy:true) == .complete)
try check(sel.apply(shot,keep:false) == .empty)
try check(sel.apply(shot,keep:true,copy:true) == .complete)
try Data("changed".utf8).write(to:file("picked/dsc2.JPG"))
rejects { _ = try sel.apply(shot,keep:false) }
for f in shot.files {
    UserDefaults.standard.removeObject(forKey:"copy."+folder.appendingPathComponent(f.lastPathComponent).path)
    try check(Data(contentsOf:f) == Data("test".utf8))
}
print("Grouping, links, copies, conflicts OK")
let album = file("album")
let child = file("album/negatives")
let deeper = child.appendingPathComponent("nested")
try fm.createDirectory(at:deeper,withIntermediateDirectories:true)
for name in ["album/Test.JpEg","album/test.xml","album/negatives/TEST.nEf",
             "album/negatives/test.nef.XMP","album/negatives/unrelated.nef",
             "album/negatives/nested/TeSt.NEF","album/negatives/nested/lower.NEF","album/lower.jpg"] {
    try Data("fixture".utf8).write(to:file(name))
}
for i in 1...9 { try fm.createDirectory(at:file("album/dir-\(i)"),withIntermediateDirectories:false) }
let parents = try Library.scan(album)
let paired = parents.first { $0.name == "Test.JpEg" }!
precondition(parents.count == 2 && paired.files.count == 4 && paired.nef?.lastPathComponent == "TEST.nEf")
precondition(parents.first { $0.name == "lower.jpg" }?.nef == nil)
let children = try Library.scan(child)
precondition(children.count == 2 && children.contains { Set($0.files) == Set(paired.files) })
let descendants = try Library.scan(deeper)
precondition(descendants.count == 2 && descendants.allSatisfy { $0.image != $0.nef })
rejects { _ = try Selection(folder:child).apply(paired,keep:true) }
rejects { _ = try sel.apply(paired,keep:true) }
try check(sel.apply(paired,keep:true,allowUndated:true) == .complete)
try check(sel.apply(paired,keep:false,allowUndated:true) == .empty)
try fm.createDirectory(at:file("album/eleventh"),withIntermediateDirectories:false)
try check(Library.scan(album).allSatisfy { $0.nef == nil })
print("Ancestor, direct children, 10/11 threshold, multi-folder selection OK")
let w = 6000, h = 4000
let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:4*w,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
let pixels = ctx.data!.assumingMemoryBound(to:UInt32.self)
var seed:UInt32 = 123
for i in 0..<w*h {
    seed = seed &* 1664525 &+ 1013904223
    pixels[i] = (seed >> 26) &* 0x01010100
}
let jpeg = file("test.jpg")
let out = CGImageDestinationCreateWithURL(jpeg as CFURL,"public.jpeg" as CFString,1,nil)!
CGImageDestinationAddImage(out,ctx.makeImage()!,[kCGImageDestinationLossyCompressionQuality:0.87] as CFDictionary)
precondition(CGImageDestinationFinalize(out))
let data = try Data(contentsOf:jpeg)
var nef = Data([73,73,42,0,8,0,0,0,3,0])
func tag(_ id:UInt16,_ n:UInt32) {
    nef.append(contentsOf:withUnsafeBytes(of:id.littleEndian,Array.init))
    nef.append(contentsOf:[4,0,1,0,0,0])
    nef.append(contentsOf:withUnsafeBytes(of:n.littleEndian,Array.init))
}
tag(274,6); tag(513,64); tag(514,UInt32(data.count))
nef.count = 64
nef.append(data)
nef.count = 30_000_000
let raw = file("test.nef")
try nef.write(to:raw)
try check(Preview.read(raw)?.data == data)
precondition(Decoder.load(raw)?.width == h)
precondition(Decoder.thumbnail(raw)?.height == 288)
precondition(Decoder.thumbnail(jpeg)?.width == 288)
var times = [Double]()
for _ in 0..<7 {
    let start = Date()
    autoreleasepool {
        let image = Decoder.load(jpeg)!
        precondition(image.width == w && image.height == h)
    }
    times.append(-start.timeIntervalSinceNow * 1000)
}
print("JPEG bytes",data.count,"24 MP local load+decode median ms",times.sorted()[3])
let cache = Cache()
var hit = false
cache.updated = { url,image in
    precondition(image != nil)
    hit = true
}
let one = [Shot(image:jpeg,files:[jpeg])]
cache.focus(one,0,1)
let deadline = Date().addingTimeInterval(5)
while !hit && Date() < deadline { RunLoop.main.run(until:Date().addingTimeInterval(0.01)) }
precondition(hit)
hit = false
cache.focus(one,0,-1)
precondition(hit)
print("Embedded JPEG, orientation, synchronous cache hit OK")

// Populate real directory entries without creating 3000 large copies.
let large = file("large")
try fm.createDirectory(at:large,withIntermediateDirectories:false)
for n in 1...3000 { try fm.linkItem(at:jpeg,to:large.appendingPathComponent("shot\(n).jpg")) }
let raws = large.appendingPathComponent("RAW")
try fm.createDirectory(at:raws,withIntermediateDirectories:false)
try fm.linkItem(at:raw,to:raws.appendingPathComponent("SHOT1500.NEF"))
let clock = ProcessInfo.processInfo
let start = clock.systemUptime
var firstTime:Double?, localTime:Double?
let full = try Library.catalog(large,first:{ url in
    precondition(firstTime == nil && localTime == nil)
    firstTime = clock.systemUptime - start
},localReady:{ catalog in
    localTime = clock.systemUptime - start
    precondition(firstTime != nil && catalog.shots.count == 3000)
    precondition(catalog.shots[1499].nef == nil)
})
let selected = large.appendingPathComponent("shot1500.jpg")
let position = full.positions[Library.key(selected)]!
precondition(position == 1499 && full.shots[position].nef != nil)
precondition(full.shots[position-1].name == "shot1499.jpg" && full.shots[position+1].name == "shot1501.jpg")
print("3000 names: first URL, ordered list, complete ms",firstTime!*1000,localTime!*1000,(clock.systemUptime-start)*1000)
var cancel = false
rejects { _ = try Library.catalog(large,first:{ _ in cancel = true },cancelled:{ cancel }) }

let trashRoot = file("trash-case")
let trashRAW = trashRoot.appendingPathComponent("RAW")
try fm.createDirectory(at:trashRAW,withIntermediateDirectories:true)
let originals = [file("trash-case/p.jpg"), file("trash-case/RAW/p.nef"),file("trash-case/RAW/p.xmp")]
for f in originals { try Data(f.path.utf8).write(to:f) }
var batch = TrashBatch(Shot(image:originals[0],files:originals),folder:trashRoot)
try batch.trash(privateOnly:true,allowUndated:true)
precondition(batch.count == 3 && batch.usedPrivateFolder && originals.allSatisfy{ !fm.fileExists(atPath:$0.path) })
try Data("unrelated".utf8).write(to:originals[1])
rejects { try batch.restore() }
try check(Data(contentsOf:originals[1]) == Data("unrelated".utf8))
precondition(batch.count == 3 && !fm.fileExists(atPath:originals[0].path))
try fm.removeItem(at:originals[1])
try batch.restore()
for f in originals { try check(Data(contentsOf:f) == Data(f.path.utf8)) }
try fm.removeItem(at:originals.last!)
rejects { try batch.trash(privateOnly:true,allowUndated:true) }
precondition(batch.count == 0 && fm.fileExists(atPath:originals[0].path))
var single = TrashBatch(Shot(image:originals[0],files:[originals[0]]),folder:trashRoot)
try single.trash(privateOnly:true)
try single.restore()
print("Private trash, restore collision, rollback and single-file undo OK")

func dated(_ url:URL, _ time:String) {
    let dst = CGImageDestinationCreateWithURL(url as CFURL,"public.jpeg" as CFString,1,nil)!
    let tiny = ctx.makeImage()!.cropping(to:CGRect(x:0,y:0,width:16,height:16))!
    CGImageDestinationAddImage(dst,tiny,[kCGImagePropertyExifDictionary:[kCGImagePropertyExifDateTimeOriginal:time]] as CFDictionary)
    precondition(CGImageDestinationFinalize(dst))
}
let day = file("sessions"), day2 = file("sessions/Day2")
try fm.createDirectory(at:day2,withIntermediateDirectories:true)
let jpg1 = day.appendingPathComponent("DSC_0001.jpg"), nef2 = day2.appendingPathComponent("DSC_0001.NEF")
dated(jpg1,"2022:04:15 11:15:00")
dated(nef2,"2022:04:16 11:15:00")
for dir in [day,day2] {
    let pair = try Library.scan(dir)[0]
    precondition(pair.files.count == 2)
    rejects { _ = try sel.apply(pair,keep:true,allowUndated:true) }
    var trash = TrashBatch(pair,folder:dir)
    rejects { try trash.trash(privateOnly:true,allowUndated:true) }
    precondition(trash.count == 0 && pair.files.allSatisfy{ fm.fileExists(atPath:$0.path) })
}
dated(nef2,"2022:04:15 11:15:00")
let correct = try Library.scan(day)[0]
try check(sel.apply(correct,keep:true) == .complete)
try check(sel.apply(correct,keep:false) == .empty)
let unavailable = try Library.catalog(day,localReady:{ _ in try! fm.moveItem(at:day2,to:file("offline")) }).shots[0]
precondition(unavailable.unreadable != nil)
rejects { _ = try sel.apply(unavailable,keep:true) }
rejects { _ = try sel.apply(unavailable) }
var unsafeTrash = TrashBatch(unavailable,folder:day)
rejects { try unsafeTrash.trash(privateOnly:true) }
precondition(fm.fileExists(atPath:jpg1.path))
print("Cross-directory dates, inaccessible folder, selection and trash protection OK")
