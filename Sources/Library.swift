import Foundation
import Darwin
import ImageIO

struct Shot {
    let image: URL
    let files: [URL]
    var unreadable: URL? = nil
    var nef: URL? { files.first { $0.pathExtension.lowercased() == "nef" } }
    var name: String { image.lastPathComponent }
    var key: String { Library.key(image) }
    // Never open files for EXIF during the directory scan. Validate only the requested group.
    func validate(allowUndated:Bool = false) throws {
        if let unreadable {
            throw Failure("Could not check related files in \(unreadable.path). Check access and reopen the folder.")
        }
        let photos = files.filter { ["jpg","jpeg","nef"].contains($0.pathExtension.lowercased()) }
        guard Set(photos.map { $0.deletingLastPathComponent().path }).count > 1 else { return }
        var dates = Set<String>()
        var details = [String]()
        var missing = false
        for file in photos {
            let time = Library.captureTime(file)
            if let time { dates.insert(time) } else { missing = true }
            details.append(file.path + " — " + (time ?? "no date"))
        }
        let list = details.joined(separator:"\n")
        if dates.count > 1 { throw Failure("Capture times differ. Operation canceled.\n" + list) }
        if missing && !allowUndated { throw UndatedPair(errorDescription:"Could not verify capture times.\n" + list) }
    }
}

struct UndatedPair: LocalizedError {
    let errorDescription: String?
}

enum Library {
    static func captureTime(_ file:URL) -> String? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let exif = props[kCGImagePropertyExifDictionary] as? [CFString:Any],
              let time = exif[kCGImagePropertyExifDateTimeOriginal] as? String,
              time.count == 19, Int(time.prefix(4)) ?? 0 > 0 else { return nil }
        return time
    }

    static let priority = ["jpg","jpeg","heic","heif","png","tif","tiff","nef"]
    static let sidecars = ["xml","xmp","dop","pp3","nksc","aae","on1","json","wav"]
    static let jpeg = ["jpg","jpeg"]
    static func key(_ url:URL) -> String {
        url.deletingPathExtension().lastPathComponent.lowercased()
    }

    struct Catalog {
        let shots: [Shot]
        let positions: [String:Int]
        init(ordered:[Shot]) {
            shots = ordered
            positions = Dictionary(uniqueKeysWithValues:ordered.enumerated().map { ($1.key,$0) })
        }
        init(_ groups:[String:[URL]], unreadable:[String:URL] = [:]) {
            var rows = [(String,String,Shot)]()
            for (key,urls) in groups {
                let files = urls.sorted { $0.lastPathComponent < $1.lastPathComponent }
                guard let image = files.min(by: { Self.rank($0) < Self.rank($1) }), Self.rank(image) < priority.count else { continue }
                rows.append((key,image.lastPathComponent,Shot(image:image,files:files,unreadable:unreadable[key])))
            }
            rows.sort { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
            shots = rows.map { $0.2 }
            positions = Dictionary(uniqueKeysWithValues:rows.enumerated().map { ($1.0,$0) })
        }
        func linkedIndex(for sidecar:URL) -> Int? {
            let base = sidecar.deletingPathExtension()
            let key = Library.priority.contains(base.pathExtension.lowercased())
                ? Library.key(base) : base.lastPathComponent.lowercased()
            guard let i = positions[key], shots[i].files.contains(where:{ $0.path == sidecar.path }) else { return nil }
            return i
        }
        private static func rank(_ url:URL) -> Int {
            priority.firstIndex(of:url.pathExtension.lowercased()) ?? priority.count
        }
    }

    private struct Listing {
        var groups = [String:[URL]]()
        var children = [URL]()
        init(_ dir:URL, matching names:Set<String>? = nil, first:((URL)->Void)? = nil,
             cancelled:()->Bool) throws {
            let keys:Set<URLResourceKey> = [.isRegularFileKey,.isDirectoryKey,.isSymbolicLinkKey]
            var failure:Error?
            guard let entries = FileManager.default.enumerator(at:dir,includingPropertiesForKeys:Array(keys),
                options:[.skipsHiddenFiles,.skipsSubdirectoryDescendants],errorHandler:{ _,error in
                    failure = error
                    return false
                }) else { throw Failure("Could not read folder") }
            var announced = false
            for case let url as URL in entries {
                if cancelled() { throw CancellationError() }
                let ext = url.pathExtension.lowercased()
                let base = url.deletingPathExtension()
                let name = sidecars.contains(ext) && priority.contains(base.pathExtension.lowercased())
                    ? key(base) : base.lastPathComponent.lowercased()
                if let names, !names.contains(name) { continue }
                let info = try url.resourceValues(forKeys:keys)
                if info.isSymbolicLink == true { continue }
                if info.isDirectory == true { children.append(url); continue }
                guard info.isRegularFile == true, priority.contains(ext) || sidecars.contains(ext) else { continue }
                groups[name,default:[]].append(url)
                if !announced && priority.contains(ext) {
                    announced = true
                    first?(url)
                }
            }
            if let failure { throw failure }
        }
    }

    static func scan(_ folder: URL) throws -> [Shot] {
        try catalog(folder).shots
    }

    static func catalog(_ folder:URL, first:((URL)->Void)? = nil,
                        localReady:((Catalog)->Void)? = nil,
                        cancelled:()->Bool = { false }) throws -> Catalog {
        let local = try Listing(folder,first:first,cancelled:cancelled)
        let initial = Catalog(local.groups)
        localReady?(initial)
        if cancelled() { throw CancellationError() }
        var changed = false
        var unreadable = [String:URL]()
        var groups = local.groups
        var needJPEG = Set<String>(), needNEF = Set<String>()
        for (name,files) in groups {
            let extensions = Set(files.map { $0.pathExtension.lowercased() })
            let jpg = !extensions.isDisjoint(with:jpeg)
            if extensions.contains("nef") && !jpg { needJPEG.insert(name) }
            if jpg && !extensions.contains("nef") { needNEF.insert(name) }
        }
        // Only a local image can start a group. Prefer the closest matching directory.
        func merge(_ dir:URL, _ wanted:inout Set<String>, _ types:[String]) {
            let listing: Listing
            do { listing = try Listing(dir,matching:wanted,cancelled:cancelled) }
            catch {
                for key in wanted where unreadable[key] == nil { unreadable[key] = dir }
                wanted.removeAll()
                return
            }
            for (name,files) in listing.groups {
                let matches = files.filter { types.contains($0.pathExtension.lowercased()) }
                guard !matches.isEmpty else { continue }
                groups[name,default:[]] += matches + files.filter { sidecars.contains($0.pathExtension.lowercased()) }
                changed = true
                wanted.remove(name)
            }
        }
        var ancestor = folder.standardizedFileURL
        let volume = try? folder.resourceValues(forKeys:[.volumeURLKey]).volume?.standardizedFileURL
        while !needJPEG.isEmpty && ancestor.path != "/" && ancestor.path != volume?.path {
            if cancelled() { throw CancellationError() }
            ancestor.deleteLastPathComponent()
            if ancestor.path == "/Volumes" { break }
            merge(ancestor,&needJPEG,jpeg)
        }
        if local.children.count <= 10 && !needNEF.isEmpty {
            let children = local.children.sorted {
                let a = $0.lastPathComponent, b = $1.lastPathComponent
                if (a.lowercased() == "raw") != (b.lowercased() == "raw") { return a.lowercased() == "raw" }
                return a < b
            }
            for child in children {
                if cancelled() { throw CancellationError() }
                merge(child,&needNEF,["nef"])
                if needNEF.isEmpty { break }
            }
        }
        return changed || !unreadable.isEmpty ? Catalog(groups,unreadable:unreadable) : initial
    }
}

struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

struct LinkFailure: LocalizedError {
    let code: Int32
    var errorDescription: String? { String(cString: strerror(code)) }
}

struct Selection {
    private func key(_ dst: URL) -> String { "copy." + dst.path }
    private func signature(_ src: URL, _ b: stat) -> String {
        "\(src.path)|\(b.st_dev)|\(b.st_ino)|\(b.st_size)|\(b.st_mtimespec.tv_sec)|\(b.st_mtimespec.tv_nsec)|\(b.st_birthtimespec.tv_sec)"
    }
    let folder: URL
    enum State { case empty, partial, complete, conflict }
    private func info(_ url: URL) throws -> stat? {
        var s = stat()
        if lstat(url.path, &s) == 0 { return s }
        if errno == ENOENT { return nil }
        throw Failure("\(url.lastPathComponent) — \(String(cString: strerror(errno)))")
    }
    private func check(_ src: URL, _ dst: URL) throws -> State {
        guard let a = try info(src), a.st_mode & S_IFMT == S_IFREG else {
            throw Failure("Source file unavailable \(src.lastPathComponent)")
        }
        guard let b = try info(dst) else { return .empty }
        guard b.st_mode & S_IFMT == S_IFREG else { return .conflict }
        if UserDefaults.standard.string(forKey:key(dst)) == signature(src,b) { return .complete }
        return a.st_dev == b.st_dev && a.st_ino == b.st_ino && b.st_nlink > 1 ? .complete : .conflict
    }
    func apply(_ shot: Shot, keep: Bool? = nil, copy: Bool = false, allowUndated:Bool = false) throws -> State {
        if keep != nil { try shot.validate(allowUndated:allowUndated) }
        if shot.unreadable != nil { throw Failure("Could not verify the file set") }
        guard let b = try info(folder), b.st_mode & S_IFMT == S_IFDIR else {
            throw Failure("Picks folder unavailable")
        }
        var useCopy = copy
        for parent in Set(shot.files.map { $0.deletingLastPathComponent() }) {
            guard let a = try info(parent), a.st_dev != b.st_dev || a.st_ino != b.st_ino else {
                throw Failure("Choose a picks folder separate from all source folders")
            }
            if a.st_dev != b.st_dev { useCopy = true }
        }
        guard Set(shot.files.map { $0.lastPathComponent.lowercased() }).count == shot.files.count else {
            throw Failure("Files in different folders share the same name")
        }
        var pairs = [(URL,URL,State)]()
        for src in shot.files {
            let dst = folder.appendingPathComponent(src.lastPathComponent)
            pairs.append((src,dst,try check(src,dst)))
        }
        if pairs.contains(where: { $0.2 == .conflict }) {
            if keep == nil { return .conflict }
            throw Failure("A different file with this name already exists in the picks folder")
        }
        guard let keep else {
            let n = pairs.filter { $0.2 == .complete }.count
            return n == 0 ? .empty : n == pairs.count ? .complete : .partial
        }
        var created = [(URL, URL)]()
        do {
            for (src,dst,state) in pairs {
                if keep && state == .empty {
                    if useCopy {
                        guard copyfile(src.path,dst.path,nil,copyfile_flags_t(COPYFILE_ALL | COPYFILE_EXCL | COPYFILE_NOFOLLOW)) == 0 else {
                            throw Failure(String(cString:strerror(errno)))
                        }
                        guard let b = try info(dst) else { throw Failure("Could not access the copy") }
                        UserDefaults.standard.set(signature(src,b),forKey:key(dst))
                    } else if link(src.path,dst.path) != 0 { throw LinkFailure(code:errno) }
                    created.append((src,dst))
                } else if !keep && state == .complete {
                    guard try check(src,dst) == .complete else { throw Failure("File changed") }
                    guard unlink(dst.path) == 0 else { throw Failure(String(cString:strerror(errno))) }
                    UserDefaults.standard.removeObject(forKey:key(dst))
                }
            }
            let result = try apply(shot)
            guard result == (keep ? State.complete : .empty) else { throw Failure("Check hard link support on the destination volume") }
            return result
        } catch {
            for (src,dst) in created where (try? check(src,dst)) == .complete { _ = unlink(dst.path) }
            throw error
        }
    }
}
