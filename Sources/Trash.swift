import Foundation
import Darwin

// Each entry retains its own original directory (e.g. album and album/RAW).
struct TrashBatch {
    private struct Entry {
        let source: URL
        let stored: URL
        let device: dev_t
        let inode: ino_t
        let privateFolder: Bool
    }
    let shot: Shot
    let folder: URL
    private var entries = [Entry]()
    var count: Int { entries.count }
    var usedPrivateFolder: Bool { entries.contains { $0.privateFolder } }

    init(_ shot:Shot, folder:URL) {
        self.shot = shot
        self.folder = folder
    }

    private func info(_ url:URL) throws -> stat? {
        var s = stat()
        if lstat(url.path,&s) == 0 { return s }
        if errno == ENOENT { return nil }
        throw Failure("\(url.lastPathComponent) — \(String(cString:strerror(errno)))")
    }

    private func moveExclusive(_ from:URL, _ to:URL) throws {
        if renamex_np(from.path,to.path,UInt32(RENAME_EXCL)) != 0 {
            let code = errno
            if code == ENOTSUP || code == EINVAL {
                // Some network volumes lack renamex_np. FileManager refuses existing destinations.
                try FileManager.default.moveItem(at:from,to:to)
            } else {
                throw Failure("\(from.lastPathComponent) — \(String(cString:strerror(code)))")
            }
        }
    }

    private func store(_ url:URL, privateOnly:Bool) throws -> Entry {
        let fm = FileManager.default
        guard let s = try info(url), s.st_mode & S_IFMT == S_IFREG else {
            throw Failure("File missing or replaced — " + url.lastPathComponent)
        }
        let parent = url.deletingLastPathComponent()
        let network = try parent.resourceValues(forKeys:[.volumeIsLocalKey]).volumeIsLocal == false
        func entry(_ target:URL, privateFolder:Bool) -> Entry {
            // SMB servers may assign a new file identifier on move.
            let stored = (try? info(target)) ?? s
            return Entry(source:url,stored:target,device:stored.st_dev,inode:stored.st_ino,privateFolder:privateFolder)
        }
        if !privateOnly {
            do {
                var location:NSURL?
                try fm.trashItem(at:url,resultingItemURL:&location)
                guard let target = location as URL? else {
                    throw Failure("macOS did not return a recovery path for " + url.lastPathComponent)
                }
                return entry(target,privateFolder:false)
            } catch {
                guard network, let current = try info(url), current.st_dev == s.st_dev,
                      current.st_ino == s.st_ino else { throw error }
            }
        }
        let trash = parent.appendingPathComponent(".FastPhotoViewer-Trash",isDirectory:true)
        if try info(trash) == nil {
            try fm.createDirectory(at:trash,withIntermediateDirectories:false)
        }
        guard let dir = try info(trash), dir.st_mode & S_IFMT == S_IFDIR, dir.st_dev == s.st_dev else {
            throw Failure("Unsafe Trash location — " + trash.path)
        }
        let container = trash.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:container,withIntermediateDirectories:false)
        let target = container.appendingPathComponent(url.lastPathComponent)
        do { try moveExclusive(url,target) }
        catch { _ = rmdir(container.path); throw error }
        return entry(target,privateFolder:true)
    }

    mutating func trash(privateOnly:Bool = false, allowUndated:Bool = false) throws {
        try shot.validate(allowUndated:allowUndated)
        guard entries.isEmpty else { throw Failure("These files are already in the Trash") }
        do {
            for file in shot.files {
                let item = try store(file,privateOnly:privateOnly)
                entries.append(item)
            }
        } catch {
            if !entries.isEmpty {
                do { try restore() }
                catch { throw Failure("Some files are still in the Trash. Try ⌘Z again. " + error.localizedDescription) }
            }
            throw error
        }
    }

    mutating func restore() throws {
        for entry in entries {
            guard try info(entry.source) == nil else {
                throw Failure("Path already in use — " + entry.source.path)
            }
            guard let s = try info(entry.stored), s.st_mode & S_IFMT == S_IFREG,
                  s.st_dev == entry.device, s.st_ino == entry.inode else {
                throw Failure("Could not identify the original in the Trash — " + entry.source.lastPathComponent)
            }
        }
        while let entry = entries.last {
            try moveExclusive(entry.stored,entry.source)
            entries.removeLast()
            if entry.privateFolder { _ = rmdir(entry.stored.deletingLastPathComponent().path) }
        }
    }
}
