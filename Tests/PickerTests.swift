import Foundation

// Drive the real controller with delayed Safari replies. No browser or library changes.
func testPicker() {
    func song(_ extras: [String:Any] = [:]) -> String {
        let base: [String:Any] = ["title":"First","artist":"Artist","art":"","track":"a",
                                  "playing":true,"liked":false,"disliked":false,"scope":"tab1"]
        return String(decoding:try! JSONSerialization.data(withJSONObject:base.merging(extras){_,new in new}),as:UTF8.self)
    }
    let first = ["name":"After Hours","detail":"10 songs"]
    let second = ["name":"Early","detail":"2 songs","playlistID":"A"]
    let updated = ["name":"After Hours","detail":"11 songs"]
    func list(_ rows: [[String:String]]) -> String { song(["rows":rows,"phase":"ready"]) }
    let old = list([first,second])
    var sent = [Request?]()
    var complete: ((String)->Void)!
    func setup() -> Player {
        let player = Player()
        player.visible = false
        player.testQuery = { r,callback in sent.append(r); complete = callback }
        player.perform("read")
        complete(song())
        player.perform("openList")
        precondition(player.playlists == [])
        complete(song(["phase":"menu"]))
        player.perform("menu")
        complete(song(["phase":"list"]))
        player.perform("list")
        complete(old)
        precondition(player.playlists?.count == 2)
        player.perform("cancel")
        complete(song())
        sent.removeAll()
        player.perform("openList")
        precondition(player.busy && player.playlists?.first?.name == first["name"])
        precondition(sent.count == 1 && sent[0]?.scope == "tab1")
        return player
    }

    func pick(_ player:Player, _ i:Int) {
        let target = player.playlists![i]
        player.pick(target,shownAt:i)
        precondition(player.queuedIndex == i && sent.count == 1)
    }

    func startRemoval() -> Player {
        let player = Player()
        player.visible = false
        player.testQuery = { r,callback in sent.append(r); complete = callback }
        player.perform("read")
        complete(song(["liked":true]))
        player.perform("like")
        precondition(sent.last??.cmd == "like" && sent.last??.scope == "tab1")
        complete(song(["liked":true,"phase":"removingLike"]))
        precondition(player.toast == nil)
        return player
    }
    let fast = Player()
    fast.visible = false
    fast.testQuery = { r,callback in sent.append(r); complete = callback }
    fast.perform("read")
    complete(song(["likeOff":true]))
    fast.perform("like")
    precondition(sent.last??.cmd == "like")
    complete(song(["phase":"addingLike","likeOff":true]))
    precondition(fast.song?.liked == false)
    fast.perform("like")
    precondition(sent.last??.cmd == "like" && sent.last??.scope == "tab1")
    complete(song(["liked":true,"phase":"removingLike"]))
    precondition(fast.toast == nil)
    fast.perform("read")
    complete(song(["likeOff":true]))
    precondition(fast.toast == "✓ Like removed")
    fast.perform("like")
    precondition(fast.toast == nil)
    complete(song(["phase":"addingLike","likeOff":true]))
    fast.perform("read")
    complete(song(["liked":true]))
    precondition(fast.song?.liked == true && fast.toast == nil)
    print("Quick like, unlike, confirmation and re-like passed")

    let removal = startRemoval()
    let before = sent.count
    removal.perform("like")
    precondition(sent.count == before)
    for snapshot in [song(["liked":true]),song(["likeOff":false])] {
        removal.perform("read")
        complete(snapshot)
        precondition(removal.toast == nil)
    }
    removal.perform("read")
    complete(song(["likeOff":true]))
    precondition(removal.toast == "✓ Like removed")
    for changed in [song(["track":"b","likeOff":true]),song(["scope":"other","likeOff":true])] {
        let other = startRemoval()
        other.perform("read")
        complete(changed)
        precondition(other.toast == nil)
    }
    print("Like removal confirmation, stale controls and tab/track change tests passed")

    let p = setup()
    pick(p,0)
    p.pick(p.playlists![1],shownAt:1)
    precondition(p.queuedIndex == 0)
    complete(song(["phase":"menu"]))
    p.perform("menu")
    complete(song(["phase":"list"]))
    p.perform("list")
    let finish = complete!
    finish(list([second,updated]))
    finish(old) // stale duplicate completion
    let chosen = sent.compactMap{$0}.filter{$0.cmd == "choose"}
    precondition(chosen.count == 1 && chosen.first?.index == 1 && chosen.first?.detail == "11 songs")
    precondition(p.playlists == nil && p.queuedIndex == nil)
    complete(song(["phase":"selected","receipt":["ticket":chosen[0].ticket!, "status":"saved"]]))
    precondition(p.toast == "✓ Added to After Hours")
    p.perform("openList")
    precondition(p.playlists?.first?.name == "Early")

    for rows in [[second],[updated,first],[["name":"Renamed","detail":"10 songs"]]] {
        let q = setup()
        pick(q,0)
        complete(list(rows))
        precondition(q.pickerHint != nil && !q.busy && q.queuedIndex == nil && sent.count == 1)
        q.pick(q.playlists![0],shownAt:0)
        precondition(sent.last??.cmd == "choose")
    }
    let reordered = setup()
    complete(list([second,updated]))
    precondition(reordered.playlists?.first?.name == "After Hours")
    reordered.pick(reordered.playlists![0],shownAt:0)
    precondition(sent.last??.index == 1 && sent.last??.name == "After Hours")

    let replaced = setup()
    pick(replaced,1)
    complete(list([first,["name":"Early","detail":"2 songs","playlistID":"B"]]))
    precondition(sent.count == 1 && replaced.pickerHint != nil)

    let cancelled = setup()
    pick(cancelled,0)
    let delayed = complete!
    cancelled.perform("cancel")
    delayed(old)
    complete(song())
    precondition(cancelled.playlists == nil && sent.count == 2 && sent[1]?.cmd == "cancel")

    for reply in [song(["track":"b","error":"Track changed"]),song(["scope":"tab2","error":"YouTube Music tab changed"])] {
        let changed = setup()
        pick(changed,0)
        complete(reply)
        precondition(changed.playlists == nil && changed.queuedIndex == nil && sent.count == 1)
    }
    for stalledResponse in [song(["phase":"menu"]),song(["phase":"list"]),"timeout"] {
        let stalled = setup()
        pick(stalled,0)
        stalled.simulateDelay(12)
        complete(stalledResponse)
        precondition(stalled.canRetryPicker && stalled.queuedIndex == 0 && sent.count == 1)
        stalled.retryPicker()
        precondition(!sent.contains { $0?.cmd == "focus" })
        precondition(sent.last??.cmd == "resume" && sent.last??.scope == "tab1")
        complete(list([second,updated]))
        precondition(sent.last??.cmd == "choose" && sent.last??.index == 1)
        precondition(sent.compactMap{$0}.filter{$0.cmd == "choose"}.count == 1)
    }
    let wakeCancelled = setup()
    pick(wakeCancelled,0)
    complete("timeout")
    wakeCancelled.perform("resume")
    let lateResume = complete!
    wakeCancelled.perform("cancel")
    lateResume(song())
    complete(song())
    wakeCancelled.perform("resume")
    precondition(wakeCancelled.playlists == nil && sent.last??.cmd == "cancel")
    print("Suspended tab recovery, cached choice and late cancellation passed")

    let guide = Player()
    guide.visible = false
    sent.removeAll()
    guide.testQuery = { r,callback in sent.append(r); complete = callback }
    guide.perform("read")
    complete(song(["suggestions":["Early","Read only","After Hours"]]))
    guide.perform("openList")
    precondition(guide.playlists?.count == 3 && guide.playlists?.first?.name == "Early")
    guide.pick(guide.playlists![2],shownAt:2)
    guide.simulateDelay(2)
    complete(song(["phase":"menu"]))
    guide.perform("resume")
    complete(old)
    precondition(sent.last??.index == 0 && sent.last??.name == "After Hours")
    precondition(sent.filter{$0?.cmd == "choose"}.count == 1)
    precondition(!sent.contains{$0?.cmd == "focus"})
    print("Cold start suggestions and background-only save passed")

    let swapped = setup()
    complete(song(["scope":"tab2","error":"YouTube Music tab changed"]))
    swapped.perform("openList")
    precondition(swapped.playlists == [])
    print("Picker cache, early selection, single dispatch, refresh, identity and cancellation tests passed")
}

func testHome() {
    let p = Player()
    p.visible = false
    var sent = [Request?]()
    var reply: ((String)->Void)!
    p.testQuery = { req, finish in sent.append(req); reply = finish }
    let idle = #"{"title":"","artist":"","art":"","track":"idle","playing":false,"liked":false,"disliked":false,"scope":"tab1","suggestions":["Focus","Chill"]}"#
    let track = idle.replacingOccurrences(of:#""title":"""#,with:#""title":"Current""#)
    func withPhase(_ suffix:String) -> String { String(track.dropLast()) + "," + suffix + "}" }
    p.perform("read")
    reply(idle)
    precondition(p.showingHome && p.library.count == 2)
    p.closeHome()
    precondition(!p.showingHome)
    p.openHome()
    p.playHomeItem("Chill",index:1)
    precondition(sent.last??.cmd == "playCollection" && sent.last??.index == 1)
    reply(withPhase(#""phase":"started""#))
    precondition(!p.showingHome)
    p.perform("read")
    reply(track)
    p.openHome()
    p.search("First",immediately:true)
    let old = reply!
    p.search("Second",immediately:true)
    old(withPhase(#""results":[{"name":"Old","id":"1","artist":"A"}]"#))
    precondition(p.matches.isEmpty)
    reply(withPhase(#""results":[{"name":"New","id":"2","artist":"B"}]"#))
    precondition(p.matches.first?.name == "New")
    p.playHomeItem("New",id:"2")
    precondition(sent.last??.cmd == "playResult" && sent.last??.resultID == "2")
    reply(withPhase(#""phase":"started""#))
    precondition(!p.showingHome && p.matches.isEmpty)
    p.openHome()
    p.search("Back test",immediately:true)
    let late = reply!
    p.closeHome()
    late(withPhase(#""results":[{"name":"Late","id":"3","artist":"A"}]"#))
    precondition(!p.showingHome && p.matches.isEmpty && sent.last??.cmd == "clearSearch")
    precondition(!sent.contains{$0?.cmd == "focus"})
    print("Idle Home, play, back, stale search and selection passed without Safari focus")
}

func testExplore() {
    let player = Player()
    player.visible = false
    let mix = CollectionCover(name:"Discover Mix",id:"RDTMAK_testPlaylist123456",art:"")
    let base = #"{"title":"First","artist":"Artist","art":"","track":"a","playing":true,"liked":false,"disliked":false,"scope":"tab1""#
    var sent = [Request?]()
    var reply: ((String)->Void)!
    player.testQuery = { request,callback in sent.append(request); reply=callback }
    player.perform("read")
    reply(base + #","suggestions":["Focus"],"collections":{"library":[{"name":"Focus","id":"PLtest1234567890","art":""}],"mixes":[{"name":"Discover Mix","id":"RDTMAK_testPlaylist123456","art":""},{"name":"Invalid","id":"bad","art":""}]}}"#)
    precondition(player.mixes == [mix] && player.collections.cover("Focus")?.id == "PLtest1234567890")
    player.openHome()
    player.switchHome(explore:true)
    player.playMix(mix)
    precondition(sent.last??.cmd == "playMix" && sent.last??.playlistID == mix.id)
    let late=reply!
    reply(base + #","phase":"loadingMix"}"#)
    player.closeHome()
    late(base + #","phase":"started"}"#)
    precondition(!player.launching && !player.showingHome)
    player.openHome()
    player.playMix(mix)
    reply(base + #","phase":"started"}"#)
    precondition(!player.launching && !player.showingHome)
    precondition(!sent.contains{$0?.cmd == "focus"})
    player.perform("read")
    reply(base.replacingOccurrences(of:"tab1",with:"tab2") + "}")
    precondition(player.mixes.isEmpty && player.collections.library.isEmpty)
    print("Explore navigation, playback and cancellation passed")
}

func testPlaylistRemoval() {
    let player = Player()
    var sent = [Request?]()
    var reply: ((String)->Void)!
    player.testQuery = { request,callback in sent.append(request); reply=callback }
    let source = ["name":"Focus","scope":"tab","video":"abcdefgh123","entry":"one","playlistID":"PL12345678901234","track":"a"]
    func sample(_ extras:[String:Any] = [:]) -> String {
        let data:[String:Any] = ["title":"Song","artist":"Artist","art":"","track":"a","scope":"tab",
                                "playing":true,"liked":true,"disliked":false,"source":source]
        return String(decoding:try! JSONSerialization.data(withJSONObject:data.merging(extras){_,new in new}),as:UTF8.self)
    }
    player.perform("read")
    reply(sample())
    let target = player.removable!
    player.askRemoval(target)
    player.cancelRemoval()
    player.confirmRemoval(target)
    precondition(sent.count == 1)
    player.askRemoval(target)
    player.perform("read")
    reply(sample(["playing":false]))
    precondition(player.removalPrompt == nil && player.removable == nil)
    player.confirmRemoval(target)
    precondition(sent.count == 2)
    player.perform("read")
    reply(sample())
    player.askRemoval(target)
    player.perform("read")
    reply(sample(["scope":"new"]))
    player.confirmRemoval(target)
    precondition(sent.count == 4 && player.removalPrompt == nil)
    player.perform("read")
    reply(sample())
    player.askRemoval(target)
    player.confirmRemoval(target)
    player.confirmRemoval(target)
    let operation = sent.last!!
    precondition(sent.count == 6 && operation.cmd == "remove" && operation.source == target && operation.scope == "tab")
    reply(sample(["phase":"removeMenu"]))
    precondition(player.busy && player.removable == nil)
    player.perform("removeMenu")
    precondition(sent.last??.ticket == operation.ticket && sent.last??.source == target)
    reply(sample(["phase":"removing","receipt":["ticket":operation.ticket!,"status":"pending"]]))
    precondition(player.toast == "Removing…" && player.removable == nil)
    player.perform("read")
    reply(sample(["receipt":["ticket":"old","status":"removed"]]))
    precondition(player.toast == "Removing…")
    player.perform("read")
    reply(sample(["receipt":["ticket":operation.ticket!,"status":"removed"]]))
    precondition(player.toast == "✓ Removed from Focus" && player.removable == nil)
    precondition(!sent.contains{$0?.cmd == "focus" || $0?.cmd == "like"})
    print("Removal confirmation, cancellation, stale playback, single dispatch and matching receipt passed")
}

func testTracks() {
    let player = Player()
    player.visible = false
    var sent = [Request?]()
    var reply: ((String)->Void)!
    player.testQuery = { req, callback in sent.append(req); reply = callback }
    func snapshot(_ extras:[String:Any] = [:]) -> String {
        let data:[String:Any] = ["scope":"page","title":"Current","artist":"Artist","art":"",
            "track":"current","playing":true,"liked":false,"disliked":false,"suggestions":["Focus"]]
        return String(decoding:try! JSONSerialization.data(withJSONObject:data.merging(extras){_,new in new}),as:UTF8.self)
    }
    let items = [["id":"1","name":"Hello","artist":"One"],["id":"2","name":"Hello","artist":"Two"]]
    let page = snapshot(["phase":"trackList","songs":items,"more":true])
    player.perform("read")
    reply(snapshot())
    player.openQueue()
    precondition(player.trackPage?.queue == true && sent.last??.cmd == "queue")
    let stale = reply!
    player.backFromTracks()
    stale(page)
    precondition(player.trackPage == nil && player.tracks.isEmpty && !player.showingHome)
    player.openQueue()
    reply(snapshot(["phase":"trackList","songs":items,"track":"advanced"]))
    let queued = player.tracks[1]
    player.loadTracks(play:queued)
    player.loadTracks(play:queued)
    precondition(sent.count == 4 && sent.last??.track == "advanced" && sent.last??.cmd == "playQueued")
    reply(snapshot(["error":"Queue changed"]))
    precondition(player.homeHint == "Queue changed" && !player.launching)
    player.loadTracks()
    reply(page)
    player.loadTracks(play:queued)
    reply(snapshot(["phase":"started"]))
    precondition(player.trackPage == nil && !player.showingHome)
    player.openHome()
    player.openPlaylist("Focus",index:0)
    precondition(sent.last??.cmd == "openTracks")
    let late = reply!
    reply(snapshot(["phase":"loadingTracks"]))
    player.backFromTracks()
    late(page)
    precondition(player.showingHome && player.trackPage == nil && player.tracks.isEmpty)
    player.openPlaylist("Focus",index:0)
    let ticket = sent.last??.ticket
    reply(page)
    precondition(player.moreTracks && player.tracks.count == 2)
    let beforeFilter = sent.count
    player.search("Two")
    precondition(sent.count == beforeFilter && player.searchText == "Two")
    player.loadTracks(more:true)
    precondition(sent.last??.cmd == "moreTracks" && sent.last??.count == 2 && sent.last??.ticket == ticket)
    reply(page)
    player.loadTracks(play:player.tracks[1])
    let play = sent.last!!
    precondition(play.cmd == "playListed" && play.resultID == "2" && play.ticket == ticket && play.scope == "page")
    reply(snapshot(["phase":"started"]))
    precondition(player.trackPage == nil && !player.showingHome && player.searchText.isEmpty)
    precondition(!sent.contains{$0?.cmd == "focus" || $0?.cmd == "playCollection"})
    print("Up Next and playlist browsing, cancellation, filter, pagination and playback checks passed")
}

// Exercise real disk and memory caching without opening Safari.
func testTrackCache() {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let id = "PLtest1234567890"
    let cache = TrackCache(folder:folder)
    let player = Player(trackCache:cache)
    player.visible = false
    var sent = [Request?]()
    var reply: ((String)->Void)!
    player.testQuery = { req, callback in sent.append(req); reply = callback }
    func response(_ extras:[String:Any] = [:]) -> String {
        let fields:[String:Any] = ["scope":"sameTab","title":"Current","artist":"Artist","art":"",
            "track":"current","playing":true,"liked":false,"disliked":false,
            "suggestions":["Focus"],"libraryIDs":[id]]
        return String(decoding:try! JSONSerialization.data(withJSONObject:fields.merging(extras){_,new in new}),as:UTF8.self)
    }
    func track(_ key:String, _ entry:String, _ position:Int) -> [String:String] {
        ["name":"Shared title","artist":"A","video":key,"entry":entry,"id":"row-\(position)-\(key)-\(entry)"]
    }
    let one = track("v1","copy1",0), two = track("v2","copy2",1), three = track("v3","copy3",2)
    func page(_ items:[[String:String]],more:Bool = false,list:String = id) -> String {
        response(["phase":"trackList","listID":list,"songs":items,"more":more])
    }
    func open() { player.openPlaylist("Focus",index:0) }
    player.perform("read")
    reply(response())
    player.openHome()
    open()
    precondition(player.tracks.isEmpty && player.searching)
    reply(page([one,two,three]))
    cache.flush()
    player.backFromTracks()
    let start = Date()
    open()
    let elapsed = Date().timeIntervalSince(start)
    precondition(player.tracks.count == 3 && player.searching && sent.last??.playlistID == id)
    print("Warm list visible before Safari replied in \(Int(elapsed * 1000000)) microseconds")
    player.search("Shared")
    let original = player.tracks[1]
    let early = sent.count
    player.loadTracks(play:original)
    player.loadTracks(play:player.tracks[0])
    precondition(player.pendingTrack == original && sent.count == early)
    let refresh = reply!
    refresh(page([track("v2","copy2",0),track("v1","copy1",1),three]))
    refresh(page([one,two,three]))
    precondition(sent.count == early+1 && sent.last??.cmd == "playListed" && sent.last??.resultID == "row-0-v2-copy2")
    reply(response(["phase":"started"]))
    player.openHome()
    open()
    player.loadTracks(play:player.tracks[0])
    let abandoned = reply!
    player.backFromTracks()
    let count = sent.count
    abandoned(page([one,two,three]))
    precondition(sent.count == count && player.tracks.isEmpty && player.pendingTrack == nil)
    open()
    player.loadTracks(play:player.tracks[0])
    reply(page([one,three,track("v2","other-copy",2)]))
    precondition(player.pendingTrack == nil && player.homeHint != nil && sent.last??.cmd == "openTracks")
    player.backFromTracks()
    open()
    player.loadTracks(play:player.tracks[1])
    reply(page([one,three],list:"PLother1234567"))
    precondition(player.pendingTrack == nil && sent.last??.cmd == "openTracks")
    player.backFromTracks()
    open()
    reply(page([one,two,three]))
    player.backFromTracks()
    open()
    player.loadTracks(play:player.tracks[2])
    reply(page([one,two],more:true))
    precondition(sent.last??.cmd == "moreTracks" && sent.last??.count == 2 && player.tracks.count == 3)
    reply(page([one,two,three]))
    precondition(sent.last??.cmd == "playListed" && sent.last??.resultID == three["id"])
    reply(response(["phase":"started"]))
    cache.flush()

    let restored = TrackCache(folder:folder)
    let key = TrackCache.key(id:id,name:"Focus",scope:"newTab")
    var hit:TrackCache.Snapshot?
    restored.read(key) { hit = $0 }
    let deadline = Date().addingTimeInterval(2)
    while hit == nil && Date() < deadline {
        RunLoop.main.run(until:Date().addingTimeInterval(0.01))
    }
    precondition(hit?.songs.count == 3 && hit?.playlistID == id)
    precondition(TrackCache.key(id:"LM",name:"Liked",scope:"a") != TrackCache.key(id:"LM",name:"Liked",scope:"b"))
    precondition(TrackCache.key(id:nil,name:"Same",scope:"a") != TrackCache.key(id:nil,name:"Same",scope:"b"))
    player.openQueue()
    reply(response(["phase":"trackList","songs":[one,two]]))
    player.backFromTracks()
    player.openQueue()
    precondition(player.tracks.count == 2 && player.searching)
    player.loadTracks(play:player.tracks[0])
    reply(response(["phase":"trackList","songs":[two],"track":"new track"]))
    precondition(player.pendingTrack == nil && sent.last??.cmd == "queue")
    player.backFromTracks()
    player.openHome()
    open()
    player.loadTracks(play:player.tracks[0])
    reply("timeout")
    precondition(player.pendingTrack == nil && player.homeHint != nil && sent.last??.cmd == "openTracks")
    cache.flush()
    restored.flush()
    print("Disk restore, early taps, reordered songs, duplicate copies, deep rows, cancellation and queue freshness passed")
}

func testGlobalSearch() {
    let p = Player()
    p.visible = false
    var sent = [Request?]()
    var reply: ((String)->Void)!
    var complete: ((SearchResponse)->Void)!
    var queries = [String]()
    p.testQuery = { request,callback in sent.append(request); reply=callback }
    p.testCatalog = { query,callback in queries.append(query); complete=callback }
    let base = #"{"scope":"tab","title":"Current","artist":"Artist","art":"","track":"song","playing":true,"liked":false,"disliked":false"#
    p.perform("read")
    reply(base+"}")
    p.openHome()
    p.search("under the morning sun",immediately:true)
    let first = complete!
    p.search("bright skies",immediately:true)
    precondition(queries == ["under the morning sun","bright skies"] && sent.count == 1)
    let mor = MusicMatch(id:"sampleid001",name:"Under The Morning Sun",artist:"Morning Star")
    first(.results([mor],loadingMore:false))
    precondition(p.matches.isEmpty)
    let a = MusicMatch(id:"one",name:"Bright Skies",artist:"A")
    let b = MusicMatch(id:"two",name:"Bright Skies",artist:"B")
    complete(.results([a,b],loadingMore:false))
    precondition(p.matches.count == 2 && p.homeHint == nil)
    p.playHomeItem("Bright Skies",id:b.id)
    precondition(sent.last??.cmd == "playCatalog" && sent.last??.resultID == b.id && sent.last??.query == "bright skies")
    reply(base + #","phase":"opening"}"#)
    p.openHome()
    p.search("under the morning sun",immediately:true)
    complete(.results([a,mor,b],loadingMore:false))
    precondition(p.matches.first == mor && !p.searching && p.homeHint == nil)
    p.search("nothing",immediately:true)
    complete(.empty)
    precondition(p.homeHint?.hasPrefix("No results") == true && sent.count == 2)
    p.search("backup",immediately:true)
    complete(.unavailable)
    precondition(sent.last??.cmd == "searchMusic" && sent.last??.query == "backup")
    reply(base + #","phase":"results","results":[{"id":"a","name":"Backup","artist":"Artist"}]}"#)
    precondition(p.matches.first?.name == "Backup" && !p.searching)
    p.closeHome()
    precondition(sent.last??.cmd == "clearSearch" && !sent.contains{$0?.cmd == "focus"})
    print("Direct-first search, duplicate titles, empty vs failed searches, fallback and delayed results passed")
}

func testCatalogSearch() {
    let player = Player()
    player.visible = false
    var sent = [Request?]()
    var reply: ((String)->Void)!
    var complete: ((SearchResponse)->Void)!
    player.testQuery = { req, callback in sent.append(req); reply = callback }
    player.testCatalog = { _,callback in complete=callback }
    let base = #"{"scope":"tab","title":"Current","artist":"Artist","art":"","track":"song","playing":true,"liked":false,"disliked":false"#
    let radio = MusicMatch(id:"sampleid004",name:"The Horizon (Radio Edit)",artist:"Silver Tides")
    let remix = MusicMatch(id:"sampleid002",name:"The Horizon (Coastline VIP Mix)",artist:"Silver Tides")
    let upload = MusicMatch(id:"sampleid003",name:"Silver Tides - The Horizon",artist:"Sound Room",duration:"7:02")
    let term = "silver tides horizon night"
    player.perform("read")
    reply(base+"}")
    player.openHome()
    player.search(term,immediately:true)
    complete(.results([remix,radio],loadingMore:true))
    precondition(player.searching && player.matches == [radio,remix])
    complete(.results([remix,radio,upload,radio],loadingMore:false))
    precondition(!player.searching && player.matches == [upload,radio,remix])
    precondition(MusicMatch.ranked(player.matches,query:"Silver Tides VIP").first == remix)
    precondition(MusicMatch.ranked(player.matches,query:"Silver Tides Radio Edit").first == radio)
    let late = complete!
    player.playHomeItem(upload.name,id:upload.id)
    precondition(sent.last??.cmd == "playCatalog" && sent.last??.resultID == upload.id && sent.last??.ticket != nil)
    reply(base + #","phase":"opening"}"#)
    late(.results([remix],loadingMore:false))
    precondition(!player.showingHome && player.matches.isEmpty)
    let url = CatalogSearch.address("C++ & friends #1")!.absoluteString
    precondition(url.contains("C%2B%2B") && url.contains("%26") && url.contains("%23"))
    precondition(CatalogSearch.filterURL("https://music.youtube.com/search?q=bright+skies&sp=abc",query:"bright skies") != nil)
    precondition(CatalogSearch.filterURL("https://example.org/search?q=a&sp=abc",query:"a") == nil)
    precondition(CatalogSearch.filterURL("https://music.youtube.com/search?q=b&sp=abc",query:"a") == nil)
    print("Unfiltered overview, merged songs and videos, original/edit ranking, cancellation and URL checks passed")
}

func testQueueEnd() {
    let p = Player()
    p.visible = false
    var reply:((String)->Void)!
    var sent = [String]()
    p.testQuery = { req,callback in sent.append(req?.cmd ?? "read"); reply=callback }
    let base = #"{"scope":"tab","title":"Current","artist":"Artist","art":"","track":"song","playing":true,"liked":false,"disliked":false"#
    let blank = base + #","phase":"trackList","songs":[]}"#
    let end = base + #","phase":"trackList","songs":[],"queueEnded":true}"#
    p.perform("read")
    reply(base+"}")
    p.openQueue()
    reply(blank)
    precondition(p.searching && !p.queueEnded && p.tracks.isEmpty)
    RunLoop.main.run(until:Date().addingTimeInterval(0.42))
    precondition(sent == ["read","queue","queue"])
    reply(base + #","phase":"trackList","songs":[{"id":"first","name":"After","artist":"A"}]}"#)
    precondition(!p.searching && !p.queueEnded && p.tracks.first?.name == "After")
    p.perform("read")
    reply(base.replacingOccurrences(of:"song",with:"new")+"}")
    precondition(p.tracks.isEmpty && p.searching && sent.last == "queue")
    reply(end.replacingOccurrences(of:#""track":"song""#,with:#""track":"new""#))
    precondition(!p.searching && p.queueEnded && p.tracks.isEmpty)
    p.backFromTracks()
    precondition(!p.queueEnded && p.trackPage == nil)
    p.openQueue()
    precondition(!p.queueEnded && p.searching)
    reply(blank)
    p.backFromTracks()
    let count=sent.count
    RunLoop.main.run(until:Date().addingTimeInterval(0.42))
    precondition(count == sent.count)
    print("Empty queue confirmation, delayed recovery, track change and retry cancellation passed")
}
