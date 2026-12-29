import Foundation
import CoreGraphics

// All scheduling and eviction happen on the main thread. No queue of stale requests.
final class Cache {
    private var images = [URL:CGImage]()
    private var pending = [URL:DispatchWorkItem]()
    var display:CGColorSpace?
    private var failed = Set<URL>()
    private var sizes = [URL:Int]()
    private var wanted = [URL]()
    private let limit = 3 * 1024 * 1024 * 1024
    var updated: ((URL, CGImage?) -> Void)?
    func reset() {
        pending.values.forEach { $0.cancel() }
        images.removeAll()
        sizes.removeAll()
        wanted.removeAll()
        failed.removeAll()
    }
    func focus(_ shots:[Shot], _ index:Int, _ direction:Int) {
        wanted = [0,1,-1,2,3,-2,4,5,6,-3,7,8,9,10,11,12].compactMap {
            let i = index + $0 * direction
            return shots.indices.contains(i) ? shots[i].image : nil
        }
        for (url,job) in pending where !wanted.contains(url) { job.cancel() }
        failed.formIntersection(wanted)
        images = images.filter { wanted.contains($0.key) }
        let url = wanted[0]
        if let image = images[url] { updated?(url,image) }
        else { failed.remove(url) }
        pump()
    }
    private func pump() {
        var total = 0
        var full = false
        for url in wanted {
            if let img = images[url] {
                total += img.bytesPerRow * img.height
                if total > limit && url != wanted.first { images[url] = nil; full = true }
                continue
            }
            if url != wanted.first && total + (sizes[url] ?? 0) > limit { full = true }
            if full || total >= limit { continue }
            if pending[url] != nil || failed.contains(url) { continue }
            guard pending.count < (url == wanted.first ? 4 : 3) else { continue }
            let job = DispatchWorkItem {}
            let target = display
            pending[url] = job
            DispatchQueue.global(qos:url == wanted.first ? .userInitiated : .utility).async {
                let image = autoreleasepool { job.isCancelled ? nil : Decoder.load(url,display:target,cancelled:{ job.isCancelled }) }
                DispatchQueue.main.async {
                    self.pending[url] = nil
                    if !job.isCancelled && self.wanted.contains(url) {
                        if let image { self.sizes[url] = image.bytesPerRow * image.height; self.images[url] = image } else { self.failed.insert(url) }
                        if url == self.wanted.first { self.updated?(url,image) }
                    }
                    self.pump()
                }
            }
        }
    }
}
