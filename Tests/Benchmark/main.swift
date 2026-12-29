import Foundation
import ImageIO

func now() -> Double { ProcessInfo.processInfo.systemUptime }
func ms(_ t: Double) -> Int { Int((now()-t)*1000) }
func waitUntil(_ deadline: Double, stop: () -> Bool) {
    while now() < deadline && !stop() {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002))
    }
}
for path in CommandLine.arguments.dropFirst() {
    let dir = URL(fileURLWithPath:path,isDirectory:true)
    let start = now()
    let shots = try Library.catalog(dir, first:{ url in
        print("first URL ms",ms(start),url.lastPathComponent)
    }, localReady:{ catalog in
        print("ordered local list ms",ms(start),catalog.shots.count)
    }).shots
    print(dir.lastPathComponent, shots.count, "shots, scan ms", ms(start))
    let groups = Dictionary(grouping:shots) { $0.files.map{$0.pathExtension.lowercased()}.sorted().joined(separator:"+") }
    print(groups.mapValues{$0.count})
    guard !shots.isEmpty else { continue }
    let cache = Cache()
    var ready = false, failed = 0, hits = 0, late = 0
    var times = [Int]()
    cache.updated = { url, image in
        if image == nil { failed += 1 }
        ready = true
    }
    let sample = Array(shots.prefix(16))
    for i in sample.indices {
        ready = false
        let tick = now()
        cache.focus(sample,i,1)
        if ready { hits += 1 }
        waitUntil(tick + (i == 0 ? 15 : 0.2)) { ready }
        if !ready { late += 1 }
        times.append(ms(tick))
        waitUntil(i == 0 ? now()+0.5 : tick+0.2) { false }
    }
    print("5 fps, synchronous hits",hits,"missed deadlines",late,"errors",failed,"wait ms",times)
    cache.reset()
    let raws = shots.compactMap { $0.nef }
    if let nef = raws.first {
        let start = now()
        if let developed = Development.render(nef) {
            print("Full RAW",nef.lastPathComponent,developed.width,developed.height,"ms",ms(start))
        } else { print("RAW development failed",nef.lastPathComponent) }
    }
    for url in raws.suffix(3) {
        try autoreleasepool {
            let length = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
            let tick = now()
            guard let p = try Preview.read(url),let src = CGImageSourceCreateWithData(p.data as CFData,nil) else {
                print(url.lastPathComponent,"no preview"); return
            }
            let decode = now()
            let image = Decoder.render(src,orientation:p.orientation,minimum:1600)
            print(url.lastPathComponent,length,"preview",p.data.count,"read ms",Int((decode-tick)*1000),"decode ms",ms(decode),image?.width ?? 0,image?.height ?? 0)
        }
    }
}
