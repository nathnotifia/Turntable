import SwiftUI

final class Player: ObservableObject {
    @Published var hovering = false
    @Published var scrubbing = false
    @Published private(set) var requestedPosition: Double?
    private(set) var observedAt = Date()
    private var transientFailures = 0
    private var removingLike: (track: String, scope: String?, deadline: Date)?
    private var save: (ticket: String, name: String, deadline: Date)?
    private var removal: (ticket:String, source:PlaylistSource, deadline:Date)?
    @Published private(set) var removalPrompt: PlaylistSource?
    var removable: PlaylistSource? {
        guard let song, song.playing, let target = song.source, target.scope == song.scope,
              target.track == song.track, removal == nil, save == nil, transientFailures == 0 else { return nil }
        return target
    }
    @Published private(set) var song: Song?
    @Published private(set) var cover: NSImage?
    @Published private(set) var status = "connecting"
    @Published private(set) var playlists: [Playlist]?
    @Published private(set) var toast: String?
    @Published private(set) var busy = false
    @Published var size: CGFloat = 248
    var hide: () -> Void = {}
    var visible = true
    @Published private(set) var homeOpen = false
    @Published private(set) var exploring = false
    @Published private(set) var collections = Collections()
    var mixes: [CollectionCover] { collections.mixes }
    @Published private(set) var library: [String] = []
    @Published private(set) var searchText = ""
    @Published private(set) var matches: [MusicMatch] = []
    @Published private(set) var searching = false
    @Published private(set) var launching = false
    @Published private(set) var homeHint: String?
    @Published private(set) var trackPage: TrackPage?
    @Published private(set) var tracks: [TrackItem] = []
    @Published private(set) var moreTracks = false
    @Published private(set) var queueEnded = false
    private var queueTrack: String?
    private var lastQueue: (scope:String,track:String,rows:[TrackItem],time:Date)?
    private var libraryIDs: [String] = []
    private var pageListID: String?
    private var pageKey: String?
    private var snapshotID: String?
    private var liveCount: Int?
    @Published private(set) var pendingTrack: TrackItem?
    private let trackCache:TrackCache
    init(trackCache:TrackCache = .shared) { self.trackCache = trackCache }

    var showingHome: Bool { homeOpen }
    private var automaticHome = false
    var releaseKeyboard: () -> Void = {}
    private var browseTask: DispatchWorkItem?
    private var browseVersion = 0
    private var searchActive = false
    private let catalog = CatalogSearch()
    private var catalogIDs = Set<String>()
    #if PREVIEW
    var testCatalog: ((String,@escaping (SearchResponse)->Void)->Void)?
    #endif
    private let safari = Safari()
    private let images = URLSession(configuration: .ephemeral)
    private var artworkTask: URLSessionDataTask?
    private var pending: DispatchWorkItem?
    private var revision = 0
    private var toastRevision = 0
    // Keep one in-memory snapshot. Only a fresh Safari list may supply a click index.
    private var cache: (scope: String, rows: [Playlist])?
    private var liveRows: [Playlist]?
    private var listScope: String?
    @Published private(set) var queuedIndex: Int?
    @Published private(set) var pickerHint: String?
    private var listTrack: String?
    @Published private(set) var canRetryPicker = false
    private var resumed = false
    private var listStarted = Date()
    #if PREVIEW
    func simulateDelay(_ seconds: Double) { listStarted = Date().addingTimeInterval(-seconds) }
    #endif

    private func artwork(_ url: String) {
        artworkTask?.cancel()
        guard let original = URL(string: url), original.scheme == "https",
              let host = original.host?.lowercased(),
              [".googleusercontent.com", ".ggpht.com", ".ytimg.com"].contains(where: host.hasSuffix) else { cover = nil; return }
        let large = url.replacingOccurrences(of: #"=w\d+-h\d+"#, with: "=w768-h768", options: .regularExpression)
        func load(_ source: URL) {
            artworkTask = images.dataTask(with: source) { [weak self] data, _, _ in
                DispatchQueue.main.async {
                    guard let self, self.song?.art == url else { return }
                    if let data, let image = NSImage(data: data) {
                        self.cover = image
                    } else if source != original {
                        load(original)
                    } else { self.cover = nil }
                }
            }
            artworkTask?.resume()
        }
        load(URL(string: large) ?? original)
    }

    private func message(_ text: String) {
        toastRevision += 1
        let id = toastRevision
        toast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
            if self?.toastRevision == id { self?.toast = nil }
        }
    }

    private func schedule(_ delay: TimeInterval, _ cmd: String = "read") {
        pending?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.perform(cmd) }
        pending = task
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: task)
    }

    func openMusic() {
        if status == "noTab" {
            if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari") {
                NSWorkspace.shared.open([URL(string: "https://music.youtube.com/")!], withApplicationAt: app,
                                        configuration: NSWorkspace.OpenConfiguration())
                schedule(1)
            }
        } else if status == "idle" || song != nil {
            perform("focus")
        } else {
            perform("read")
        }
    }

    func switchHome(explore: Bool) {
        guard !launching else { return }
        automaticHome = false
        exploring = explore
        homeHint = nil
    }

    func playMix(_ item: CollectionCover) {
        guard showingHome, exploring, !launching, let song,
              mixes.contains(item), item.valid else { return }
        automaticHome = false
        browseTask?.cancel()
        pending?.cancel()
        revision += 1
        browseVersion += 1
        launching = true
        homeHint = nil
        var request = Request(cmd:"playMix",track:song.track)
        request.playlistID = item.id
        request.name = item.name
        request.scope = song.scope
        loadMix(request,version:browseVersion,deadline:Date().addingTimeInterval(15))
    }

    private func loadMix(_ request:Request,version:Int,deadline:Date) {
        send(request) { [weak self] response in
            guard let self, self.browseVersion == version, self.showingHome else { return }
            let value = try? JSONDecoder().decode(Song.self,from:Data(response.utf8))
            if value?.phase == "loadingMix" || response == "idle" ||
               (request.cmd == "playMix" && response.hasPrefix("safariError")) {
                if Date() < deadline {
                    var poll = request
                    poll.cmd = "waitMix"
                    poll.scope = nil
                    let task = DispatchWorkItem { [weak self] in
                        guard self?.browseVersion == version else { return }
                        self?.loadMix(poll,version:version,deadline:deadline)
                    }
                    self.browseTask = task
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.45,execute:task)
                    return
                }
            }
            self.launching = false
            if value?.phase == "started" {
                self.stopBrowsing(cleanup:false)
                self.homeOpen = false
                self.releaseKeyboard()
            } else {
                self.homeHint = value?.error ?? "Couldn’t start this mix."
            }
            self.schedule(0.4)
        }
    }

    func openHome() {
        guard !busy, song != nil else { return }
        automaticHome = false
        homeOpen = true
        homeHint = nil
    }

    private func stopBrowsing(cleanup: Bool) {
        browseTask?.cancel()
        browseVersion += 1
        if cleanup && searchActive, let song {
            var request = Request(cmd:"clearSearch", track:song.track)
            request.scope = song.scope
            send(request) { _ in }
        }
        catalog.cancel()
        catalogIDs.removeAll()
        trackPage = nil
        tracks = []
        queueTrack = nil
        queueEnded = false
        snapshotID = nil
        pageListID = nil
        liveCount = nil
        pageKey = nil
        pendingTrack = nil
        moreTracks = false
        searchActive = false
        searchText = ""
        matches = []
        searching = false
        launching = false
        homeHint = nil
    }

    func closeHome() {
        let restart = launching && exploring
        stopBrowsing(cleanup:true)
        if restart && visible { schedule(0.35) }
        homeOpen = false
        releaseKeyboard()
    }

    func search(_ input: String, immediately: Bool = false) {
        if trackPage != nil {
            searchText = String(input.prefix(140))
            return
        }
        guard showingHome, !launching, let song else { return }
        automaticHome = false
        let query = String(input.prefix(140)).trimmingCharacters(in:.whitespacesAndNewlines)
        if query.isEmpty { stopBrowsing(cleanup:true); return }
        browseTask?.cancel()
        browseVersion += 1
        if searchActive {
            var clear = Request(cmd:"clearSearch",track:song.track)
            clear.scope = song.scope
            send(clear) { _ in }
            searchActive = false
        }
        catalog.cancel()
        catalogIDs.removeAll()
        searchText = String(input.prefix(140))
        matches = []
        homeHint = nil
        searching = true
        let version = browseVersion
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.browseVersion == version else { return }
            self.searchCatalog(query,version:version)
        }
        browseTask = work
        if immediately { work.perform() }
        else { DispatchQueue.main.asyncAfter(deadline:.now()+0.45,execute:work) }
    }

    private func searchCatalog(_ query:String, version:Int) {
        let finish:(SearchResponse)->Void = { [weak self] response in
            guard let self, self.browseVersion == version, self.showingHome,
                  self.trackPage == nil, let song = self.song else { return }
            switch response {
            case .results(let rows,let more):
                self.matches = Array(MusicMatch.ranked(rows,query:query).prefix(60))
                self.catalogIDs = Set(self.matches.map(\.id))
                self.searching = more
                self.homeHint = nil
            case .empty:
                self.searching = false
                self.homeHint = "No results. Try a title or artist."
            case .unavailable:
                // A separate attempt in the signed-in tab must also return a
                // results page. Never treat autocomplete as a successful search.
                self.searchActive = true
                var request = Request(cmd:"searchMusic",track:song.track)
                request.scope = song.scope
                request.query = query
                self.browse(request,version:version)
            }
        }
        #if PREVIEW
        if let testCatalog { testCatalog(query,finish) } else { finish(.unavailable) }
        #else
        catalog.search(query,completion:finish)
        #endif
    }

    func playHomeItem(_ name: String, index: Int? = nil, id: String? = nil) {
        guard showingHome, !launching, let song else { return }
        automaticHome = false
        if let index {
            guard library.indices.contains(index), library[index] == name else { return }
        } else {
            guard let id, matches.contains(where: { $0.id == id && $0.name == name }) else { return }
        }
        browseTask?.cancel()
        browseVersion += 1
        catalog.cancel()
        searching = false
        var request = Request(cmd:index == nil ? "playResult" : "playCollection",track:song.track)
        if let id, catalogIDs.contains(id) {
            request.cmd = "playCatalog"
            request.ticket = UUID().uuidString
        }
        request.name = name
        request.index = index
        if index != nil { request.playlistID = collections.cover(name)?.id }
        request.resultID = id
        request.scope = song.scope
        request.query = searchText.trimmingCharacters(in:.whitespacesAndNewlines)
        homeHint = nil
        launching = true
        browse(request,version:browseVersion)
    }

    private func browse(_ request: Request, version: Int, attempt: Int = 0) {
        send(request) { [weak self] response in
            guard let self, self.browseVersion == version, self.showingHome else { return }
            guard let result = try? JSONDecoder().decode(Song.self,from:Data(response.utf8)),
                  result.scope == request.scope else {
                self.searching = false
                self.launching = false
                self.homeHint = "Music unavailable. Try again."
                return
            }
            if result.phase == "searching" && attempt < 14 {
                var poll = request
                poll.cmd = "matches"
                let task = DispatchWorkItem { [weak self] in
                    guard self?.browseVersion == version else { return }
                    self?.browse(poll,version:version,attempt:attempt+1)
                }
                self.browseTask = task
                DispatchQueue.main.asyncAfter(deadline:.now()+0.25,execute:task)
                return
            }
            self.searching = false
            self.launching = false
            if let error = result.error {
                self.homeHint = error
            } else if result.phase == "started" || result.phase == "opening" {
                self.stopBrowsing(cleanup:false)
                self.homeOpen = false
                self.releaseKeyboard()
                self.schedule(0.25)
            } else {
                let query = request.query ?? ""
                self.matches = MusicMatch.ranked(result.results ?? [],query:query)
                if result.phase != "results" {
                    self.homeHint = "Search unavailable. Press Return to retry."
                } else if self.matches.isEmpty {
                    self.homeHint = "No results. Try a title or artist."
                }
            }
        }
    }

    func seek(_ seconds: Double, on track: String) {
        guard track == song?.track, seconds.isFinite, !busy else { return }
        requestedPosition = seconds
        perform("seek", seconds: seconds)
    }

    private func checkLikeRemoval(_ value: Song) {
        guard let pending = removingLike else { return }
        guard pending.track == value.track, pending.scope == value.scope else {
            removingLike = nil
            return
        }
        if value.likeOff == true && !value.liked {
            removingLike = nil
            message("✓ Like removed")
        } else if Date() >= pending.deadline {
            removingLike = nil
            message("Couldn’t confirm removal")
        }
    }

    func askRemoval(_ target: PlaylistSource) {
        guard !busy, !showingHome, playlists == nil, target == removable else { return }
        removalPrompt = target
    }

    func cancelRemoval() { removalPrompt = nil }

    func confirmRemoval(_ target: PlaylistSource) {
        guard !busy, target == removalPrompt, target == removable else { return }
        cancelRemoval()
        removal = (UUID().uuidString,target,Date().addingTimeInterval(4))
        message("Removing…")
        perform("remove")
    }

    private func checkRemoval(_ receipt: SaveReceipt?) {
        guard let current = removal else { return }
        switch receipt?.ticket == current.ticket ? receipt?.status : nil {
        case "removed":
            if song?.source == current.source { song?.source = nil }
            message("✓ Removed from " + current.source.name)
        case "failed": message("Couldn’t remove song")
        default:
            guard Date() >= current.deadline else { return }
            message("Couldn’t confirm removal")
        }
        removal = nil
    }

    private func checkSave(_ receipt: SaveReceipt?) {
        guard let pending = save else { return }
        switch receipt?.ticket == pending.ticket ? receipt?.status : nil {
        case "saved": message("✓ Added to " + pending.name)
        case "duplicate": message("Already in " + pending.name)
        case "failed": message("Couldn’t add to " + pending.name)
        default:
            guard Date() >= pending.deadline else { return }
            message("Couldn’t confirm save")
        }
        save = nil
    }

    private func endPicker() {
        guard listTrack != nil || playlists != nil else { return }
        canRetryPicker = false
        listScope = nil
        listTrack = nil
        playlists = nil
        liveRows = nil
        queuedIndex = nil
        pickerHint = nil
    }

    func pick(_ destination: Playlist, shownAt index: Int) {
        guard let shown = playlists, shown.indices.contains(index),
              queuedIndex == nil, listTrack != nil else { return }
        if liveRows == nil {
            guard shown[index] == destination else { return }
            queuedIndex = index
            if canRetryPicker { retryPicker() }
            return
        }
        // Keep the display in its original order even when Safari moved a
        // recently used playlist. Resolve the actual live index at dispatch.
        if shown[index] == destination, !busy, let current = liveRows,
           let liveIndex = shown == current ? index : current.firstIndex(of:destination) {
            perform("choose",index:liveIndex)
        } else {
            pickerHint = "List changed. Pick again."
        }
    }

    private func receivedList(_ rows: [Playlist], for song: Song) {
        guard !rows.isEmpty, listTrack == song.track, song.scope == listScope else {
            endPicker()
            message("Music changed. Pick again.")
            if visible { schedule(0.3) }
            return
        }
        canRetryPicker = false
        pickerHint = nil
        let cached = playlists ?? []
        let queued = queuedIndex
        queuedIndex = nil
        if let scope = song.scope { cache = (scope,rows) }
        liveRows = rows
        playlists = rows
        guard let queued, cached.indices.contains(queued) else {
            // Avoid moving a target underneath the pointer during refresh.
            let byName = Dictionary(grouping:rows, by: \.name)
            let names = Set(cached.map(\.name))
            if !cached.isEmpty, names.count == cached.count,
               byName.count == rows.count, names.isSubset(of:Set(byName.keys)) {
                playlists = cached.compactMap { byName[$0.name]?.first } +
                    rows.filter { !names.contains($0.name) }
            }
            return
        }
        let target = cached[queued]
        // Counts and order can change after every save. Never use a cached
        // index. A missing or ambiguous destination needs a fresh user click.
        let uniqueName = cached.filter { $0.name == target.name }.count == 1
        let matches = rows.indices.filter { i in
            let row = rows[i]
            guard row.name == target.name else { return false }
            if let id = target.playlistID { return id == row.playlistID }
            return uniqueName
        }
        guard matches.count == 1, let index = matches.first else {
            pickerHint = "List changed. Pick again."
            return
        }
        perform("choose",index:index)
    }

    #if PREVIEW
    var testQuery: ((Request?, @escaping (String) -> Void) -> Void)?
    #endif

    // Recover only the opening of the picker, never a save. Stay in the
    // background and keep the choice available if the tab is suspended.
    func retryPicker() {
        guard canRetryPicker, listTrack != nil, liveRows == nil else { return }
        canRetryPicker = false
        pickerHint = nil
        resumed = false
        listStarted = Date()
        perform("resume")
    }

    private func waitForPicker(_ phase: String, after command: String) {
        let elapsed = Date().timeIntervalSince(listStarted)
        busy = true
        if elapsed >= 12 {
            canRetryPicker = true
            pickerHint = queuedIndex == nil ? "Playlists delayed" : "Not saved yet"
            return
        }
        if !resumed && (elapsed >= 1.5 || command == "interrupted") && phase != "reset" {
            resumed = true
            schedule(0.12,"resume")
            return
        }
        let delay = elapsed >= 1.5 ? 0.42 : (command == phase ? 0.15 : 0.075)
        schedule(delay, phase)
    }

    private func send(_ operation: Request?, completion: @escaping (String)->Void) {
        #if PREVIEW
        if let testQuery { testQuery(operation,completion); return }
        #endif
        safari.query(operation,completion:completion)
    }

    func perform(_ cmd: String, index: Int? = nil, seconds: Double? = nil) {
        if cmd == "like" && removingLike != nil { return }
        let editing = cmd == "remove" || cmd == "removeMenu"
        if editing && removal == nil { return }
        let continuing = ["menu","list","resume","reset"].contains(cmd)
        if continuing && (listTrack == nil || liveRows != nil) { return }
        if busy && !continuing && !editing && !["cancel","read"].contains(cmd) { return }
        if listTrack != nil && !continuing && !["choose","cancel"].contains(cmd) { return }
        if cmd == "choose" {
            guard let i = index, let rows = liveRows, rows.indices.contains(i),
                  listTrack == song?.track, listScope == song?.scope else { return }
        }
        pending?.cancel()
        if cmd == "read" && ["permission", "javascript"].contains(status) { status = "connecting" }
        if cmd == "openList" {
            if save != nil || removal != nil { message("Waiting for YouTube Music…"); schedule(0.35); return }
            guard let current = song else { return }
            listTrack = current.track
            listScope = current.scope
            resumed = false
            let hints = (current.suggestions ?? []).map { Playlist(name:$0,detail:"") }
            playlists = cache?.scope == listScope ? (cache?.rows ?? hints) : hints
            listStarted = Date()
        }
        // The card may still show the previous poll. Let the live Safari button
        // determine which direction this single toggle goes.
        var request = Request(cmd: cmd, track: listTrack ?? song?.track ?? "")
        request.seconds = seconds
        if cmd != "read" { cancelRemoval() }
        request.scope = cmd == "like" ? song?.scope : listScope
        if editing, let removal {
            request.scope = removal.source.scope
            request.ticket = removal.ticket
            request.source = removal.source
        }
        if cmd == "like" && toast == "✓ Like removed" { toast = nil }
        if cmd == "choose", let i = index, let rows = liveRows, rows.indices.contains(i) {
            let ticket = UUID().uuidString
            request.ticket = ticket
            save = (ticket, rows[i].name, Date().addingTimeInterval(8))
            request.index = i
            request.name = rows[i].name
            request.detail = rows[i].detail
            request.playlistID = rows[i].playlistID
            endPicker()
            message("Saving…")
        }
        if cmd == "cancel" { endPicker() }
        busy = cmd != "read"
        revision += 1
        let id = revision
        let completion: (String) -> Void = { [weak self] result in
            guard let self, id == self.revision else { return }
            self.receive(result, cmd: cmd)
        }
        send(cmd == "read" ? nil : request,completion:completion)
    }

    private func receive(_ result: String, cmd: String) {
        busy = false
        requestedPosition = nil
        guard let value = try? JSONDecoder().decode(Song.self, from: Data(result.utf8)) else {
            cancelRemoval()
            if cmd == "remove" {
                removal = nil
                message("Couldn’t open playlist")
            } else { checkRemoval(nil) }
            let interrupted = ["timeout","bridgeError","idle","noTab"].contains(result) || result.hasPrefix("safariError")
            if interrupted && listTrack != nil && liveRows == nil && result != "noTab" {
                waitForPicker(cmd == "reset" ? "reset" : "resume",after:"interrupted")
                return
            }
            if interrupted {
                transientFailures += 1
                if song != nil && transientFailures <= 3 {
                    if queuedIndex != nil { message("Couldn’t load playlist. Try again.") }
                    endPicker()
                    checkSave(nil)
                    if visible { schedule(0.35 * Double(transientFailures)) }
                    return
                }
            }
            status = result.count < 60 ? result : "bridgeError"
            endPicker()
            cache = nil
            library = []
            libraryIDs = []
            collections = Collections()
            lastQueue = nil
            if showingHome || trackPage != nil { closeHome() }
            removingLike = nil
            song = nil
            artwork("")
            if visible && !["permission","javascript"].contains(status) {
                schedule(status == "idle" ? 2 : 4)
            }
            return
        }
        transientFailures = 0
        observedAt = Date()
        let newArt = value.art != song?.art
        status = "ready"
        if song?.scope != value.scope {
            library = []
            libraryIDs = []
            collections = Collections()
            lastQueue = nil
            if showingHome || trackPage != nil { stopBrowsing(cleanup:false) }
        }
        if song == nil && value.title.isEmpty {
            automaticHome = true
            homeOpen = true
        } else if automaticHome && !value.title.isEmpty {
            automaticHome = false
            homeOpen = false
        }
        if let entries = value.suggestions {
            if library != entries { library = entries }
            libraryIDs = value.libraryIDs ?? []
            if let current = value.collections, current != collections {
                collections = Collections(library:current.library.filter { $0.valid },
                    mixes:current.mixes.filter { $0.valid && $0.id.hasPrefix("RDTMAK") })
            }
        }
        if cache?.scope != value.scope { cache = nil }
        song = value
        if trackPage?.queue == true, let origin = queueTrack, origin != value.track, !launching {
            queueTrack = nil
            queueEnded = false
            tracks = []
            lastQueue = nil
            pendingTrack = nil
            liveCount = nil
            loadTracks()
        }
        if newArt { artwork(value.art) }
        if removalPrompt != removable { cancelRemoval() }
        if cmd == "remove" || cmd == "removeMenu" {
            if value.phase == "removeMenu", let current = removal, current.source == value.source,
               current.source.scope == value.scope, current.source.track == value.track, value.playing,
               current.deadline > Date(), value.error == nil, visible {
                busy = true
                schedule(0.12,"removeMenu")
                return
            }
            if value.phase == "removing" {
                removal?.deadline = Date().addingTimeInterval(8)
            } else {
                removal = nil
                message(value.error ?? "Couldn’t verify playlist")
            }
        }
        checkRemoval(value.receipt)
        if cmd == "choose" {
            if value.phase == "selected" { message("Saving…") }
            else { save = nil }
        }
        // The result of a click holds the pre-click state. Verify against a
        // separate snapshot of the same song before showing any success.
        if cmd == "like" && value.phase == "removingLike" && value.error == nil {
            removingLike = (value.track, value.scope, Date().addingTimeInterval(5))
        } else {
            checkLikeRemoval(value)
        }
        checkSave(value.receipt)
        if let error = value.error {
            message(error)
        } else if let phase = value.phase, ["menu","list","reset"].contains(phase) {
            waitForPicker(phase,after:cmd)
            return
        } else if let rows = value.rows {
            receivedList(rows,for:value)
            return
        }
        endPicker()
        if visible {
            let refresh = (save != nil || removal != nil || removingLike != nil) ? 0.35 : (value.playing ? 1.5 : 2.5)
            schedule(cmd == "read" ? refresh : 0.22)
        }
    }

    func dismiss() {
        cancelRemoval()
        if showingHome || trackPage != nil { closeHome() }
        scrubbing = false
        hovering = false
        visible = false
        pending?.cancel()
        if playlists != nil { perform("cancel") }
        hide()
    }
}

struct TrackPage: Equatable {
    let name: String
    let index: Int?
    let ticket = UUID().uuidString
    var queue: Bool { index == nil }
}

extension Player {
    func openQueue() {
        guard !busy, !showingHome, song?.title.isEmpty == false, playlists == nil else { return }
        openTracks(TrackPage(name:"Up Next", index:nil))
    }

    func openPlaylist(_ name:String, index:Int) {
        guard showingHome, !exploring, !launching, library.indices.contains(index),
              library[index] == name else { return }
        openTracks(TrackPage(name:name,index:index))
    }

    private func openTracks(_ page:TrackPage) {
        guard song?.scope != nil else { return }
        automaticHome = false
        stopBrowsing(cleanup:true)
        releaseKeyboard()
        trackPage = page
        showSnapshot(page)
        loadTracks()
    }

    private func showSnapshot(_ page:TrackPage) {
        guard let song, let scope = song.scope else { return }
        if page.queue {
            if let hit = lastQueue, !hit.rows.isEmpty, hit.scope == scope, hit.track == song.track,
               hit.time.timeIntervalSinceNow > -30 {
                tracks = hit.rows
                queueTrack = hit.track
            }
            return
        }
        guard let index = page.index else { return }
        if libraryIDs.indices.contains(index), !libraryIDs[index].isEmpty {
            pageListID = libraryIDs[index]
        }
        guard pageListID != nil || library.filter({$0 == page.name}).count == 1 else { return }
        let key = TrackCache.key(id:pageListID,name:page.name,scope:scope)
        pageKey = key
        trackCache.read(key) { [weak self] hit in
            guard let self, self.trackPage == page, self.song?.scope == scope, self.liveCount == nil,
                  self.pageListID == nil || self.pageListID == hit.playlistID else { return }
            self.snapshotID = hit.playlistID
            self.tracks = hit.songs
            self.moreTracks = hit.more
        }
    }

    // A cached row is a choice of song, never a click address. When Safari
    // reorders a playlist, resolve its stable entry against the fresh rows.
    private func refreshed(_ rows:[TrackItem], result:Song, page:TrackPage) {
        if !page.queue, let expected = pageListID, expected != result.listID {
            pendingTrack = nil
            homeHint = "Playlist changed. Reopen it."
            return
        }
        let sameList = page.queue ? queueTrack == result.track : snapshotID == result.listID
        let selection = pendingTrack
        let oldCount = liveCount ?? 0
        pendingTrack = nil
        liveCount = rows.count
        let keepTail = !page.queue && sameList && result.more == true &&
            !rows.isEmpty && rows.count < tracks.count &&
            zip(rows,tracks).allSatisfy { $0.id == $1.id }
        if keepTail {
            tracks.replaceSubrange(0..<rows.count,with:rows)
        } else {
            if tracks != rows { tracks = rows }
            moreTracks = result.more == true
        }
        if page.queue, let scope = result.scope {
            queueEnded = rows.isEmpty && result.queueEnded == true
            queueTrack = result.track
            lastQueue = (scope,result.track,rows,Date())
        } else if let id = result.listID, !id.isEmpty {
            snapshotID = id
            if let key = pageKey, !keepTail {
                trackCache.save(.init(playlistID:id,songs:rows,more:moreTracks),key:key)
            }
        }
        guard let selection else { return }
        let matches = rows.filter { fresh in
            guard sameList, fresh.name == selection.name else { return false }
            if page.queue { return fresh.id == selection.id }
            guard let video = selection.video, fresh.video == video else { return false }
            if let entry = selection.entry { return entry == fresh.entry }
            return fresh.artist == selection.artist
        }
        if matches.count == 1, let hit = matches.first {
            loadTracks(play:hit)
        } else if keepTail, rows.count > oldCount, tracks.dropFirst(rows.count).contains(selection) {
            pendingTrack = selection
            loadTracks(more:true)
        } else {
            homeHint = page.queue ? "Queue changed. Pick again." : "Playlist changed. Pick again."
        }
    }

    func backFromTracks() {
        stopBrowsing(cleanup:false)
        releaseKeyboard()
        if visible { schedule(0.15) }
    }

    func loadTracks(more:Bool = false, play:TrackItem? = nil) {
        guard let page = trackPage, let song, let scope = song.scope, !launching else { return }
        if let play {
            guard pendingTrack == nil, let index = tracks.firstIndex(of:play) else { return }
            if searching || index >= (liveCount ?? 0) {
                pendingTrack = play
                if !searching { loadTracks(more:liveCount != nil) }
                return
            }
        }
        browseTask?.cancel()
        browseVersion += 1
        homeHint = nil
        searching = play == nil
        launching = play != nil
        let origin = page.queue && play != nil ? (queueTrack ?? song.track) : song.track
        var request = Request(cmd:page.queue ? "queue" : (more ? "moreTracks" : "openTracks"), track:origin)
        request.name = page.name
        request.index = page.index
        request.scope = scope
        request.ticket = page.ticket
        request.playlistID = pageListID
        if more { request.count = liveCount ?? tracks.count }
        if let play {
            request.cmd = page.queue ? "playQueued" : "playListed"
            request.resultID = play.id
            request.query = play.name
        }
        trackRequest(request, version:browseVersion)
    }

    private func trackRequest(_ input:Request, version:Int, attempt:Int = 0) {
        guard version == browseVersion, let page = trackPage, page.ticket == input.ticket else { return }
        send(input) { [weak self] response in
            guard let self, self.browseVersion == version, self.trackPage == page else { return }
            let result = try? JSONDecoder().decode(Song.self,from:Data(response.utf8))
            func later(_ next:Request, after delay:Double, attempt:Int) {
                let work = DispatchWorkItem { [weak self] in
                    self?.trackRequest(next,version:version,attempt:attempt)
                }
                self.browseTask = work
                DispatchQueue.main.asyncAfter(deadline:.now()+delay,execute:work)
            }
            // A single visible row can be a partial render, even when paused.
            // Only accept an empty response after the bridge verified the end.
            if input.cmd == "queue" {
                let incomplete = result?.phase == "loadingTracks" ||
                    (result?.phase == "trackList" && result?.songs?.isEmpty != false && result?.queueEnded != true)
                let interrupted = result == nil
                if (incomplete || interrupted) && (interrupted || result?.scope == input.scope) {
                    self.queueEnded = false
                    if attempt < (interrupted ? 2 : 5) {
                        if self.tracks.isEmpty { self.searching = true }
                        later(input,after:0.34,attempt:attempt+1)
                    } else {
                        self.searching = false
                        self.pendingTrack = nil
                        self.liveCount = nil
                        self.homeHint = "Can’t read Up Next. Retry"
                        if self.visible { later(input,after:3,attempt:0) }
                    }
                    return
                }
            }
            if result?.phase == "loadingTracks", result?.scope == input.scope,
               !self.launching, attempt < 18 {
                var poll = input
                if poll.cmd == "openTracks" { poll.cmd = "tracks" }
                later(poll,after:0.32,attempt:attempt+1)
                return
            }
            self.searching = false
            self.launching = false
            guard let result, result.scope == input.scope else {
                self.pendingTrack = nil
                self.homeHint = "Couldn’t reach YouTube Music"
                return
            }
            if result.phase == "started" {
                self.stopBrowsing(cleanup:false)
                self.homeOpen = false
                self.releaseKeyboard()
                if self.visible { self.schedule(0.25) }
            } else if let rows = result.songs, result.phase == "trackList" {
                self.homeHint = nil
                self.refreshed(rows,result:result,page:page)
                if page.queue, self.visible, self.browseVersion == version {
                    later(input,after:2.5,attempt:0)
                }
            } else {
                self.pendingTrack = nil
                self.homeHint = result.error ?? (input.cmd == "moreTracks" ? "No more songs loaded" :
                    (page.queue ? "Queue unavailable" : "Playlist is still loading"))
            }
        }
    }
}

#if PREVIEW
extension Player {
    func testRecoveryAndReceipts() {
        visible = false
        let track = #"{"title":"First","artist":"Artist","art":"","track":"a","playing":true,"liked":false,"disliked":false}"#
        receive(track, cmd:"read")
        receive("timeout", cmd:"next")
        receive("idle", cmd:"read")
        precondition(status == "ready" && song?.title == "First")
        receive(track.replacingOccurrences(of:"First",with:"Second"), cmd:"read")
        precondition(song?.title == "Second" && transientFailures == 0)
        save = ("123","After Hours",Date().addingTimeInterval(8))
        checkSave(SaveReceipt(ticket:"old",status:"saved"))
        precondition(toast == nil && save != nil)
        checkSave(SaveReceipt(ticket:"123",status:"saved"))
        precondition(toast == "✓ Added to After Hours" && save == nil)
        save = ("456","After Hours",Date().addingTimeInterval(-1))
        checkSave(nil)
        precondition(toast == "Couldn’t confirm save")
        for _ in 1...4 { receive("timeout", cmd:"read") }
        precondition(status == "timeout")
        receive(track, cmd:"read")
        precondition(status == "ready")
        print("Track transitions, timeout recovery and save receipt tests passed")
    }

    func sample(_ state: String) {
        toast = nil
        playlists = nil
        song = Song(title:"Golden Hour",artist:"Kacey Musgraves",art:"",track:"",playing:true,liked:true,disliked:false,phase:nil,error:nil,rows:nil,position:81,duration:205,speed:0,receipt:nil)
        removalPrompt = nil
        if state == "source" || state == "confirm" {
            song?.scope = "tab"
            song?.source = PlaylistSource(name:"🎧 Focus",playlistID:"PLtest",video:"vid",entry:"entry",scope:"tab",track:"")
            if state == "confirm" { removalPrompt = song?.source }
        }
        homeOpen = ["home","results","explore"].contains(state)
        exploring = state == "explore"
        library = ["After Hours","Long Drives","Sunday Morning","On Repeat"]
        collections = Collections(mixes:["Discover Mix","New Release Mix","My Mix 1","My Mix 2"].enumerated().map {
            CollectionCover(name:$0.element,id:"RDTMAK_samplePlaylist_\($0.offset)",art:"")
        })
        searchText = state == "results" ? "Daft Punk" : ""
        matches = state == "results" ? ["One More Time","Get Lucky","Around the World","Instant Crush"].map { MusicMatch(id:$0,name:$0,artist:"Daft Punk") } : []
        trackPage = nil
        if state == "queue" || state == "tracks" {
            trackPage = state == "queue" ? TrackPage(name:"Up Next",index:nil) : TrackPage(name:"🎧 Focus",index:1)
            tracks = [("Midnight City","M83","4:03"),("Innerbloom","RÜFÜS DU SOL","9:38"),
                      ("Sun Models","ODESZA","2:40"),("A Moment Apart","ODESZA","3:55"),("Daylight","David Kushner","3:32")]
                 .map { TrackItem(id:$0.0,name:$0.0,artist:$0.1,duration:$0.2,art:nil) }
        }
        if state == "editions" {
            homeOpen = true
            searchText = "silver tides horizon night"
            matches = [MusicMatch(id:"1",name:"Silver Tides - The Horizon",artist:"Sound Room",duration:"7:02"),
                       MusicMatch(id:"2",name:"The Horizon (Radio Edit)",artist:"Silver Tides"),
                       MusicMatch(id:"3",name:"The Horizon (Coastline VIP Mix)",artist:"Silver Tides")]
        }
        if state == "saved" { toast = "✓ Added to After Hours" }
        if state == "playlist" {
            playlists = library.prefix(4).map { Playlist(name:$0,detail:"") }
        }
        canRetryPicker = state == "waiting"
        if canRetryPicker { playlists = [] }
        if state == "setup" { song = nil; status = "javascript" }
        hovering = ["hover","source","confirm"].contains(state)
    }
}
#endif
