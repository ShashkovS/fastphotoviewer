import AppKit

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let viewer = Viewer(frame:NSRect(x:0,y:0,width:1100,height:720))
    let cache = Cache()
    let io = DispatchQueue(label:"selection",qos:.userInitiated)
    var window: NSWindow!
    var shots = [Shot]()
    private let development = OperationQueue()
    private var developed = [(URL,CGImage)]()
    private var rawRequested = false
    private var decodeFailed = false
    private var preview: CGImage?
    private var sourceFolder: URL?
    var index = 0
    var revision = 0
    var destination: URL?
    var copying = false
    var busy = 0
    func applicationDidFinishLaunching(_ notification:Notification) {
        development.maxConcurrentOperationCount = 1
        development.qualityOfService = .userInitiated
        let bar = NSMenu()
        let menu = NSMenu()
        let item = NSMenuItem()
        bar.addItem(item)
        item.submenu = menu
        menu.addItem(withTitle:"Quit FastPhotoViewer",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let help = NSMenu(title:"Help")
        let helpItem = NSMenuItem()
        bar.addItem(helpItem)
        helpItem.submenu = help
        let guide = help.addItem(withTitle:"FastPhotoViewer Help",action:#selector(Viewer.toggleHelp),
                                 keyEquivalent:String(UnicodeScalar(NSF1FunctionKey)!))
        guide.keyEquivalentModifierMask = []
        guide.target = viewer
        NSApp.mainMenu = bar
        window = NSWindow(contentRect:viewer.bounds,styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        window.minSize = NSSize(width:650,height:400)
        window.title = "FastPhotoViewer"
        window.delegate = self
        window.acceptsMouseMovedEvents = true
        viewer.strip.choose = { [weak self] i in
            guard let self, i != self.index else { return }
            self.move(i-self.index)
        }
        window.contentView = viewer
        window.center()
        window.collectionBehavior = .fullScreenPrimary
        window.makeKeyAndOrderFront(nil)
        cache.display = window.screen?.colorSpace?.cgColorSpace
        window.makeFirstResponder(viewer)
        NSApp.activate(ignoringOtherApps:true)
        viewer.navigate = { [weak self] delta in self?.move(delta) }
        viewer.command = { [weak self] key in self?.command(key) }
        cache.updated = { [weak self] url,image in
            guard let self, self.shots.indices.contains(self.index), self.shots[self.index].image == url else { return }
            self.decodeFailed = image == nil
            self.preview = image
            if !self.rawRequested { self.viewer.image = image }
            self.message(image == nil ? "Could not open \(url.lastPathComponent)" : "")
        }
        message("⌘O   Open a photo folder     ·     F1   Help")
        window.toggleFullScreen(nil)
        if let file = launchFile {
            launchFile = nil
            openFolder(file.deletingLastPathComponent(),selected:file)
        }
    }
    func windowDidChangeScreen(_ notification:Notification) {
        guard let target = window.screen?.colorSpace?.cgColorSpace, target != cache.display else { return }
        cache.display = target
        cache.reset()
        developed.removeAll()
        if shots.indices.contains(index) { cache.focus(shots,index,direction) }
    }
    var first = true
    func windowDidEnterFullScreen(_ notification: Notification) {
        if first { first = false; DispatchQueue.main.async { if self.sourceFolder == nil { self.command("open") } } }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool { true }
    private var exitConfirmed = false
    private func mayExit() -> Bool {
        if busy == 0 || exitConfirmed { return true }
        let alert = NSAlert()
        alert.messageText = "File operation in progress"
        alert.informativeText = "Quitting now may leave an incomplete set of files. You will also lose your undo history."
        alert.addButton(withTitle:"Wait")
        alert.addButton(withTitle:"Quit")
        exitConfirmed = alert.runModal() == .alertSecondButtonReturn
        return exitConfirmed
    }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        mayExit() ? .terminateNow : .terminateCancel
    }
    func windowShouldClose(_ sender:NSWindow)->Bool { mayExit() }
    func message(_ text:String) { viewer.center.stringValue = text; viewer.needsLayout = true }
    func choose(_ title:String, create:Bool = false)->URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = create
        panel.prompt = title
        panel.directoryURL = create ? destination ?? sourceFolder : nil
        if !create { sourcePanel = panel }
        defer { if !create { sourcePanel = nil } }
        return panel.runModal() == .OK ? panel.url : nil
    }
    // Finder may deliver open documents before applicationDidFinishLaunching.
    private var launchFile: URL?
    private var sourcePanel: NSOpenPanel?
    private var scan: DispatchWorkItem?
    private var listingReady = false
    private var queuedSteps = 0
    private var awaitingPairs = false
    private var complete: Library.Catalog?
    private var pendingPicks = [(key:String, target:URL, keep:Bool, copy:Bool)]()
    private var direction = 1

    func application(_ application:NSApplication, open urls:[URL]) {
        guard let file = urls.first(where:{ Library.priority.contains($0.pathExtension.lowercased()) || $0.pathExtension.lowercased() == "xmp" }) else { return }
        first = false
        guard window != nil else { launchFile = file; return }
        sourcePanel?.cancel(nil)
        window.makeKeyAndOrderFront(nil)
        openFolder(file.deletingLastPathComponent(), selected:file)
    }

    private func openFolder(_ folder:URL, selected:URL? = nil) {
        guard pendingPicks.isEmpty, !changingFiles else {
            message("Wait for the file operation to finish")
            return
        }
        if viewer.guide != nil { viewer.toggleHelp() }
        pendingFiles = nil
        scan?.cancel()
        let task = DispatchWorkItem {}
        scan = task
        revision += 1
        sourceFolder = folder
        resetRaw()
        developed.removeAll()
        cache.reset()
        viewer.strip.reset()
        viewer.metadata.isHidden = true
        window.makeFirstResponder(viewer)
        viewer.resetLoupe()
        notice = ""
        viewer.restoreZoom(for:folder)
        shots = []
        index = 0
        queuedSteps = 0
        direction = 1
        listingReady = false
        complete = nil
        awaitingPairs = true
        viewer.image = nil
        viewer.caption.stringValue = ""
        viewer.stamp.stringValue = ""
        destination = nil
        copying = false
        message("Reading folder…")
        let xmp = selected?.pathExtension.lowercased() == "xmp" ? selected : nil
        if let selected, xmp == nil { startFrame(selected) }

        DispatchQueue.global(qos:.userInitiated).async {
            do {
                let catalog = try Library.catalog(folder,first:{ url in
                    guard selected == nil else { return }
                    DispatchQueue.main.async {
                        guard self.scan === task else { return }
                        self.startFrame(url)
                    }
                },localReady:{ catalog in
                    let linked = xmp.flatMap { catalog.linkedIndex(for:$0) }
                    if xmp != nil && linked == nil { return }
                    DispatchQueue.main.async {
                        guard self.scan === task else { return }
                        if let linked { self.startFrame(catalog.shots[linked].image) }
                        self.install(catalog,preferFirst:selected == nil && self.preview == nil && self.queuedSteps == 0)
                    }
                },cancelled:{ task.isCancelled })
                if let xmp, catalog.linkedIndex(for:xmp) == nil {
                    let content = try String(contentsOf:xmp,encoding:.utf8)
                    DispatchQueue.main.async {
                        guard self.scan === task else { return }
                        self.awaitingPairs = false
                        self.listingReady = true
                        self.message("")
                        self.viewer.showMetadata(content,name:xmp.lastPathComponent)
                    }
                    return
                }
                DispatchQueue.main.async {
                    guard self.scan === task else { return }
                    self.awaitingPairs = false
                    self.complete = catalog
                    self.install(catalog)
                    self.finishPicks(catalog)
                }
            } catch {
                DispatchQueue.main.async {
                    guard self.scan === task else { return }
                    self.awaitingPairs = false
                    self.listingReady = true
                    self.message(error.localizedDescription)
                    self.finishPicks(nil)
                }
            }
        }
    }

    private func startFrame(_ file:URL) {
        shots = [Shot(image:file,files:[file])]
        move(0)
    }

    private func install(_ catalog:Library.Catalog, preferFirst:Bool = false) {
        let old = shots.indices.contains(index) ? shots[index] : nil
        listingReady = true
        guard !catalog.shots.isEmpty else {
            if old == nil { message("No photos   ·   ⌘O") }
            return
        }
        let base = preferFirst ? 0 : old.flatMap { catalog.positions[$0.key] } ?? 0
        shots = catalog.shots
        index = min(shots.count-1,max(0,base+queuedSteps))
        if queuedSteps != 0 { direction = queuedSteps < 0 ? -1 : 1 }
        queuedSteps = 0
        if old?.key != shots[index].key {
            move(0)
        } else {
            // Keep the displayed frame (and loupe) until its preferred version is decoded.
            caption()
            cache.focus(shots,index,direction)
            status()
        }
    }

    private func finishPicks(_ catalog:Library.Catalog?) {
        for pick in pendingPicks {
            busy -= 1
            if let catalog, let i = catalog.positions[pick.key] {
                select(catalog.shots[i],pick.target,pick.keep,pick.copy)
            } else { message("Could not identify all the files for this pick") }
        }
        pendingPicks.removeAll()
        if let pick = pendingFiles, pasteboard.changeCount == pick.change,
           let catalog, let row = catalog.positions[pick.key] {
            writeFiles(catalog.shots[row])
        }
        pendingFiles = nil
    }

    private var trashHistory = [TrashBatch]()
    private var changingFiles = false
    private var restoreAfterTrash = false
    private var clipboardRequest = 0
    private var pendingFiles: (key:String,change:Int)?
    var pasteboard: NSPasteboard = .general
    private var notice = ""
    private var noticeID = 0

    private func notify(_ text:String) {
        noticeID += 1
        let token = noticeID
        notice = text
        caption()
        DispatchQueue.main.asyncAfter(deadline:.now()+2.5) {
            guard self.noticeID == token else { return }
            self.notice = ""
            self.caption()
        }
    }

    private func writeFiles(_ shot:Shot) {
        guard shot.unreadable == nil else { notify("Could not verify the file set"); return }
        let ok = Clipboard.writeFiles(shot.files,to:pasteboard)
        notify(ok ? "Files copied — \(shot.files.count)" : "Could not copy files")
    }

    private func copyCurrent(files:Bool) {
        guard shots.indices.contains(index), let preview else { NSSound.beep(); return }
        let shot = shots[index]
        clipboardRequest += 1
        pendingFiles = nil
        if files {
            if awaitingPairs {
                pendingFiles = (shot.key,pasteboard.changeCount)
                notify("Finding related files…")
            } else if complete != nil {
                writeFiles(shot)
            } else { notify("Could not read the file set") }
            return
        }
        let token = clipboardRequest, change = pasteboard.changeCount, turns = viewer.turns
        notify("Preparing JPEG…")
        DispatchQueue.global(qos:.userInitiated).async {
            let data = autoreleasepool { Clipboard.encode(preview,turns:turns) }
            DispatchQueue.main.async {
                guard self.clipboardRequest == token, self.pasteboard.changeCount == change else { return }
                guard let data, Clipboard.writeImage(data,to:self.pasteboard) else {
                    self.notify("Could not copy JPEG")
                    return
                }
                self.notify("JPEG copied — " + shot.name)
            }
        }
    }

    private func confirmUndated(_ error:UndatedPair, action:String) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Do these files belong to the same shot?"
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle:"Cancel")
        alert.addButton(withTitle:action)
        return alert.runModal() == .alertSecondButtonReturn
    }

    private func changeTrash(restore:Bool, confirmed:TrashBatch? = nil) {
        if changingFiles {
            if restore { restoreAfterTrash = true }
            return
        }
        guard !awaitingPairs else { notify("Wait for related files to load"); return }
        let initial: TrashBatch
        if restore {
            guard let last = trashHistory.last else { NSSound.beep(); return }
            initial = last
        } else if let confirmed {
            initial = confirmed
        } else {
            guard let folder = sourceFolder, complete != nil, shots.indices.contains(index),
                  viewer.image != nil || decodeFailed else { notify("Wait for related files to load"); return }
            initial = TrashBatch(shots[index],folder:folder)
        }
        changingFiles = true
        busy += 1
        notify(restore ? "Restoring…" : "Moving to Trash…")
        io.async {
            var batch = initial
            let result = Result {
                if restore { try batch.restore() } else { try batch.trash(allowUndated:confirmed != nil) }
            }
            let finished = batch
            DispatchQueue.main.async {
                self.busy -= 1
                self.changingFiles = false
                if restore { self.trashHistory.removeLast() }
                if finished.count > 0 { self.trashHistory.append(finished) }
                let undoNow = self.restoreAfterTrash
                self.restoreAfterTrash = false
                switch result {
                case .failure(let error):
                    self.notify("")
                    if let undated = error as? UndatedPair {
                        if !undoNow && self.confirmUndated(undated,action:"Move All to Trash") {
                            self.changeTrash(restore:false,confirmed:initial)
                        }
                        return
                    }
                    let alert = NSAlert()
                    alert.messageText = restore ? "Could not restore files" : "Could not move files to Trash"
                    alert.informativeText = error.localizedDescription
                    alert.runModal()
                case .success:
                    self.applyTrash(finished,restore:restore)
                    if undoNow && !restore { self.changeTrash(restore:true) }
                }
            }
        }
    }

    private func applyTrash(_ batch:TrashBatch, restore:Bool) {
        let shot = batch.shot
        let text = restore ? "Restored — " + shot.name :
            (batch.usedPrivateFolder ? "In NAS Trash" : "In Trash") + " — \(batch.count)   ·   ⌘Z"
        guard sourceFolder == batch.folder else {
            notify(text)
            return
        }
        if restore {
            if let i = shots.firstIndex(where:{ $0.key == shot.key }) {
                shots[i] = shot
                index = i
            } else {
                index = shots.firstIndex { shot.name.localizedStandardCompare($0.name) == .orderedAscending } ?? shots.count
                shots.insert(shot,at:index)
            }
        } else if let i = shots.firstIndex(where:{ $0.image == shot.image }) {
            shots.remove(at:i)
            if i < index { index -= 1 }
            index = max(0,min(index,shots.count-1))
        }
        complete = Library.Catalog(ordered:shots)
        if shots.isEmpty {
            revision += 1
            resetRaw()
            cache.reset()
            viewer.strip.reset()
            viewer.image = nil
            viewer.caption.stringValue = ""
            viewer.stamp.stringValue = ""
            message("No photos   ·   ⌘Z Restore " + shot.name)
        } else {
            move(0)
            notify(text)
        }
    }

    func command(_ key:String) {
        if changingFiles && ["keep","undo","files"].contains(key) { NSSound.beep(); return }
        switch key {
        case "trash","restore": changeTrash(restore:key == "restore")
        case "copy","files": copyCurrent(files:key == "files")
        case "open":
            guard let folder = choose("Open") else { return }
            openFolder(folder)
        case "left","right":
            guard !shots.isEmpty, viewer.image != nil else { return }
            let turns = (viewer.turns + (key == "right" ? 1 : 3)) % 4
            shots[index].saveTurns(turns)
            caption()
        case "home": if listingReady { move(-index) }
        case "raw": toggleRaw()
        case "destination":
            if let folder = choose("Choose Picks Folder",create:true) {
                destination = folder
                copying = false
                status()
            }
        case "keep","undo":
            guard viewer.image != nil || decodeFailed, !shots.isEmpty else { NSSound.beep(); return }
            let shot = shots[index]
            if destination == nil { command("destination") }
            guard let folder = destination else { return }
            if awaitingPairs {
                busy += 1
                pendingPicks.append((shot.key,folder,key == "keep",copying))
                viewer.stamp.stringValue = "  FINDING RELATED FILES  "
                viewer.needsLayout = true
            } else if let complete, let row = complete.positions[shot.key] {
                select(complete.shots[row],folder,key == "keep",copying)
            } else { message("Reopen the folder to pick photos   ·   ⌘O") }
        default: caption()
        }
    }
    private func resetRaw() {
        development.cancelAllOperations()
        rawRequested = false
        preview = nil
        decodeFailed = false
    }
    private func toggleRaw() {
        guard let preview, !shots.isEmpty, let url = shots[index].nef else {
            NSSound.beep()
            return
        }
        rawRequested.toggle()
        development.cancelAllOperations()
        message("")
        if !rawRequested {
            viewer.image = preview
            caption()
            return
        }
        if let hit = developed.first(where: { $0.0 == url }) {
            viewer.image = hit.1
            caption()
            return
        }
        caption()
        let token = revision
        let target = cache.display
        development.addOperation {
            let image = autoreleasepool { Development.render(url,display:target) }
            DispatchQueue.main.async {
                guard token == self.revision else { return }
                if let image {
                    self.developed.removeAll { $0.0 == url }
                    self.developed.insert((url,image),at:0)
                    if self.developed.count > 2 { self.developed.removeLast() }
                    if self.rawRequested { self.viewer.image = image }
                } else if self.rawRequested {
                    self.rawRequested = false
                    self.message("Could not develop " + url.lastPathComponent)
                }
                self.caption()
            }
        }
    }
    func caption() {
        guard !shots.isEmpty else { return }
        let shot = shots[index]
        viewer.displayTurns(shot.turns)
        viewer.strip.update(shots,index:index)
        var title = shot.name
        if let nef = shot.nef {
            if rawRequested {
                title = viewer.image === preview ? "Developing " + nef.lastPathComponent + "…" : nef.lastPathComponent + "   ·   RAW"
            } else if shot.image != nef { title += " + NEF" }
            title += "   ·   R"
        }
        if viewer.turns != 0 { title += "   ·   \(viewer.turns*90)°" }
        let counter = listingReady ? "\(index+1) / \(shots.count)" : "…"
        let zoom = viewer.pinned ? "100% locked" : "\(Int(viewer.zoom*100))%"
        let suffix = notice.isEmpty ? "" : "   ·   " + notice
        viewer.caption.stringValue = "  \(counter)   ·   \(title)   ·   \(zoom)\(suffix)  "
        viewer.needsLayout = true
    }
    func move(_ step:Int) {
        if !listingReady && step != 0 { queuedSteps += step; return }
        if step != 0 { direction = step < 0 ? -1 : 1 }
        guard shots.indices.contains(index+step) else { return }
        resetRaw()
        index += step
        revision += 1
        viewer.image = nil
        message("Loading…")
        caption()
        cache.focus(shots,index,direction)
        status()
    }
    func status() {
        viewer.stamp.stringValue = ""
        viewer.needsLayout = true
        guard !awaitingPairs, !shots.isEmpty else { return }
        if shots[index].unreadable != nil {
            viewer.stamp.stringValue = "  COULD NOT VERIFY FILE SET  "
            return
        }
        guard let folder = destination else { return }
        let shot = shots[index], token = revision
        DispatchQueue.main.asyncAfter(deadline:.now()+0.08) {
            guard self.revision == token && self.destination == folder else { return }
            self.io.async {
                let state = try? Selection(folder:folder).apply(shot)
                DispatchQueue.main.async {
                    guard self.revision == token && self.destination == folder else { return }
                    switch state {
                    case .complete: self.viewer.stamp.stringValue = "  ✓ PICKED  "
                    case .partial: self.viewer.stamp.stringValue = "  INCOMPLETE SET  "
                    case .conflict: self.viewer.stamp.stringValue = "  NAME CONFLICT  "
                    case nil: self.viewer.stamp.stringValue = "  PICKS UNAVAILABLE  "
                    case .empty: self.viewer.stamp.stringValue = ""
                    }
                    self.viewer.needsLayout = true
                }
            }
        }
    }
    func select(_ shot:Shot,_ folder:URL,_ keep:Bool,_ copy:Bool, allowUndated:Bool = false) {
        busy += 1
        io.async {
            let result = Result { try Selection(folder:folder).apply(shot,keep:keep,copy:copy,allowUndated:allowUndated) }
            DispatchQueue.main.async {
                self.busy -= 1
                self.status()
                guard case .failure(let error) = result else { return }
                if let undated = error as? UndatedPair {
                    if self.confirmUndated(undated,action:keep ? "Pick All" : "Remove from Picks") {
                        self.select(shot,folder,keep,copy,allowUndated:true)
                    }
                    return
                }
                let alert = NSAlert()
                alert.messageText = shot.name
                alert.informativeText = error.localizedDescription
                if error is LinkFailure {
                    alert.informativeText += "\nCould not create a hard link. Copy all files to \(folder.path) and keep using copies until you change folders?"
                    alert.addButton(withTitle:"Copy")
                    alert.addButton(withTitle:"Cancel")
                    if alert.runModal() == .alertFirstButtonReturn {
                        if self.destination == folder { self.copying = true }
                        self.select(shot,folder,true,true,allowUndated:allowUndated)
                    }
                } else { alert.runModal() }
            }
        }
    }
}
