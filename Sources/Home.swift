import SwiftUI

// Keep the floating panel non-activating until the user clicks in the editor.
private struct SongField: NSViewRepresentable {
    @ObservedObject var player: Player

    var focusOnOpen = false
    final class Editor: NSTextField {
        override var needsPanelToBecomeKey: Bool { true }
        override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
        override func mouseDown(with event:NSEvent) {
            window?.makeKey()
            super.mouseDown(with:event)
        }
    }
    final class Coordinator: NSObject, NSTextFieldDelegate {
        let player: Player
        init(_ p:Player) { player = p }
        func controlTextDidChange(_ note:Notification) {
            guard let field = note.object as? NSTextField,
                  (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
            player.search(field.stringValue)
        }
        func control(_ control:NSControl,textView:NSTextView,doCommandBy command:Selector) -> Bool {
            if command == #selector(NSResponder.insertNewline(_:)) {
                player.search(control.stringValue,immediately:true)
                return true
            }
            if command == #selector(NSResponder.cancelOperation(_:)) {
                if player.trackPage != nil && player.searchText.isEmpty { player.backFromTracks() }
                else if player.searchText.isEmpty { player.closeHome() }
                else { player.search("") }
                return true
            }
            return false
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(player) }
    func makeNSView(context:Context) -> NSTextField {
        let field = Editor(frame:.zero)
        field.delegate = context.coordinator
        field.isBordered = false
        field.focusRingType = .none
        field.drawsBackground = false
        field.textColor = .white
        field.font = .systemFont(ofSize:13)
        field.maximumNumberOfLines = 1
        field.cell?.isScrollable = true
        field.placeholderAttributedString = NSAttributedString(string:"Search songs",attributes:[.foregroundColor:NSColor.white.withAlphaComponent(0.67)])
        field.setAccessibilityLabel("Search songs")
        field.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        if focusOnOpen {
            DispatchQueue.main.async { [weak field] in
                guard let field, let window = field.window else { return }
                window.makeKey()
                window.makeFirstResponder(field)
            }
        }
        return field
    }
    func updateNSView(_ field:NSTextField,context:Context) {
        if field.stringValue != player.searchText && (field.currentEditor() as? NSTextView)?.hasMarkedText() != true {
            field.stringValue = player.searchText
        }
    }
}

struct HomeView: View {
    @ObservedObject var player:Player
    private var s: CGFloat { player.size }
    private var explore: Bool { player.exploring }
    private var compact:Bool { s < 230 }

    var body: some View {
        VStack(spacing:0) {
            HStack {
                Glyph(icon:"chevron.left",label:"Back to artwork",size:12,disc:true) {
                    player.closeHome()
                }.frame(width:26,height:26)
                if player.searchText.isEmpty {
                    HStack(spacing:1) {
                        tab("Playlists",isExplore:false)
                        tab("Explore",isExplore:true)
                    }.padding(2).background(.black.opacity(0.24),in:Capsule())
                } else {
                    Spacer()
                    Text("Search results").font(.system(size:15,weight:.semibold))
                    Spacer()
                    Color.clear.frame(width:26,height:26)
                }
            }.padding(.top,compact ? 7 : 10).padding(.bottom,compact ? 5 : 8)
            HStack(spacing:6) {
                if player.searching || player.launching { ProgressView().controlSize(.small) }
                else { Image(systemName:"magnifyingglass").font(.system(size:12,weight:.medium)).opacity(0.75) }
                #if PREVIEW
                Text(player.searchText.isEmpty ? "Search songs" : player.searchText).font(.system(size:13))
                    .opacity(player.searchText.isEmpty ? 0.67 : 1).frame(maxWidth:.infinity,alignment:.leading)
                #else
                SongField(player:player).frame(height:17)
                #endif
                if !player.searchText.isEmpty {
                    Glyph(icon:"xmark.circle.fill",label:"Clear search",size:13) { player.search("") }
                        .frame(width:19,height:22).opacity(0.8)
                }
            }.padding(.horizontal,10).frame(height:compact ? 27 : 31)
                .background(.white.opacity(0.12),in:Capsule()).overlay(Capsule().strokeBorder(.white.opacity(0.15),lineWidth:0.6))
                .padding(.bottom,compact ? 7 : 10)
            if let info = player.homeHint {
                Text(info).font(.system(size:12,weight:.medium)).multilineTextAlignment(.center).padding(.vertical,5)
            }
            if player.searchText.isEmpty && (explore ? player.mixes.isEmpty : player.library.isEmpty) {
                Spacer()
                Text(explore ? "Load your mixes on YouTube Music Home in Safari." : "Search for a song to play").font(.system(size:12)).multilineTextAlignment(.center).opacity(0.8)
                Spacer()
            } else {
                #if PREVIEW
                entries.frame(height:s - (compact ? 84 : 99),alignment:.top).clipped()
                #else
                ScrollView { entries }.id(player.searchText.isEmpty ? "tab-\(explore)" : "search-\(player.searchText)").scrollIndicators(.hidden).disabled(player.launching)
                #endif
            }
        }
        .padding(.horizontal,compact ? 10 : 12).padding(.bottom,compact ? 10 : 12)
        .frame(width:s,height:s)
        .background {
            Artwork(image:player.cover,side:s).blur(radius:28).overlay(.black.opacity(0.63)).allowsHitTesting(false)
        }
    }

    private func tab(_ label:String,isExplore:Bool) -> some View {
        let active = explore == isExplore
        return Button { player.switchHome(explore:isExplore) } label: {
            Text(label).font(.system(size:compact ? 11 : 12,weight:.semibold))
                .foregroundStyle(.white.opacity(active ? 1 : 0.7))
                .frame(maxWidth:.infinity).frame(height:24)
                .background(.white.opacity(active ? 0.19 : 0),in:Capsule())
                .contentShape(Capsule())
        }.buttonStyle(.plain).disabled(player.launching)
    }

    @ViewBuilder private var entries: some View {
        if player.searchText.isEmpty {
            let names = explore ? player.mixes.map(\.name) : player.library
            let w = (s - (compact ? 20 : 24) - 8) / 2
            #if PREVIEW
            let count = min(4,names.count)
            #else
            let count = names.count
            #endif
            VStack(spacing:10) {
                ForEach(0..<((count + 1)/2),id:\.self) { line in
                    HStack(alignment:.top,spacing:8) {
                        ForEach(0..<2,id:\.self) { col in
                            let index = line * 2 + col
                            if index < count {
                                let name = names[index]
                                let cover = explore ? player.mixes[index] : player.collections.cover(name)
                                MusicTile(name:name,cover:cover,width:w,browse:explore ? nil : {
                                    player.openPlaylist(name,index:index)
                                }) {
                                    if explore, let cover { player.playMix(cover) }
                                    else { player.playHomeItem(name,index:index) }
                                }.id(cover?.id ?? name)
                            } else { Color.clear.frame(width:w) }
                        }
                    }
                }
            }
        } else {
            VStack(spacing:0) {
                ForEach(player.matches) { hit in
                    MatchRow(hit:hit,height:compact ? 55 : 59) {
                        player.playHomeItem(hit.name,id:hit.id)
                    }
                }
            }
        }
    }
}

private struct MusicTile: View {
    let name:String
    let cover:CollectionCover?
    let width:CGFloat
    let browse:(()->Void)?
    let action:()->Void
    @State private var hover = false
    var body: some View {
        ZStack(alignment:.topTrailing) {
          Button(action:browse ?? action) {
            VStack(alignment:.leading,spacing:5) {
                CoverArt(record:cover,name:name,size:width)
                    .clipShape(RoundedRectangle(cornerRadius:11,style:.continuous))
                    .overlay(RoundedRectangle(cornerRadius:11,style:.continuous).strokeBorder(.white.opacity(hover ? 0.65 : 0.21),lineWidth:0.7))
                    .overlay(alignment:.bottomTrailing) {
                        if hover && browse == nil {
                            Image(systemName:"play.fill").font(.system(size:11,weight:.bold))
                                .frame(width:27,height:27).background(.black.opacity(0.75),in:Circle()).padding(6)
                        }
                    }
                Text(name).font(.system(size:12,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.9)
                    .frame(width:width,alignment:.leading)
            }.contentShape(Rectangle())
          }.buttonStyle(.plain).help((browse == nil ? "Play " : "Browse ") + name)
          if browse != nil {
            Button(action:action) {
                Image(systemName:"play.fill").font(.system(size:11,weight:.bold))
                    .frame(width:28,height:28).background(.black.opacity(0.74),in:Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.23),lineWidth:0.6))
                    .contentShape(Circle())
            }.buttonStyle(.plain).help("Play " + name).accessibilityLabel("Play " + name)
                .padding(.trailing,6).padding(.top,width-34)
          }
        }.onHover { hover = $0 }
    }
}

private struct MatchRow:View {
    let hit:MusicMatch
    let height:CGFloat
    let action:()->Void
    @State private var over = false
    var body:some View {
        Button(action:action) {
            HStack(spacing:9) {
                Image(systemName:"play.fill").font(.system(size:10,weight:.semibold))
                    .frame(width:27,height:27).background(.white.opacity(0.14),in:Circle())
                VStack(alignment:.leading,spacing:2) {
                    Text(hit.name).font(.system(size:13,weight:.medium)).lineLimit(2).minimumScaleFactor(0.9).multilineTextAlignment(.leading)
                    HStack(spacing:5) {
                        Text(hit.artist).font(.system(size:11)).opacity(0.75).lineLimit(1)
                        if let duration = hit.duration {
                            Text(duration).font(.system(size:10.5).monospacedDigit())
                                .opacity(0.65).fixedSize()
                        }
                    }
                }
                Spacer(minLength:0)
            }.padding(.horizontal,6).frame(height:height)
                .background(.white.opacity(over ? 0.13 : 0),in:RoundedRectangle(cornerRadius:10))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { over = $0 }.help(hit.name + " · " + hit.artist)
    }
}

struct TrackListView: View {
    @ObservedObject var player: Player
    let page: TrackPage
    @State private var filtering = false
    private var s: CGFloat { player.size }
    private var rowHeight: CGFloat { s < 220 ? 38 : 46 }
    private var rows: [TrackItem] {
        let query = player.searchText.trimmingCharacters(in:.whitespacesAndNewlines)
        if query.isEmpty { return player.tracks }
        return player.tracks.filter { $0.name.localizedCaseInsensitiveContains(query) ||
                                      $0.artist.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        let results = rows
        VStack(spacing:0) {
            HStack(spacing:8) {
                Glyph(icon:"chevron.left",label:page.queue ? "Back to artwork" : "Back to playlists",size:12,disc:true) {
                    player.backFromTracks()
                }.frame(width:27,height:27)
                if filtering {
                    SongField(player:player,focusOnOpen:true).frame(height:20)
                        .padding(.horizontal,8).padding(.vertical,4).background(.white.opacity(0.12),in:Capsule())
                    Glyph(icon:"xmark",label:"Close filter",size:11,disc:true) {
                        player.search("")
                        player.releaseKeyboard()
                        filtering = false
                    }.frame(width:26,height:26)
                } else {
                    Text(page.name).font(.system(size:15,weight:.semibold))
                        .lineLimit(1).minimumScaleFactor(0.82).frame(maxWidth:.infinity,alignment:.leading)
                    if (player.searching && (page.queue || results.isEmpty)) || player.launching {
                        ProgressView().controlSize(.small).frame(width:27,height:27)
                    } else if page.queue {
                        Glyph(icon:"arrow.clockwise",label:"Refresh queue",size:12,disc:true) {
                            player.loadTracks()
                        }.frame(width:27,height:27)
                    } else {
                        Glyph(icon:"magnifyingglass",label:"Filter loaded songs",size:13,disc:true) {
                            filtering = true
                        }.frame(width:27,height:27)
                    }
                }
            }.padding(.horizontal,11).padding(.vertical,s < 220 ? 7 : 10)
            Divider()
            if let hint = player.homeHint {
                Button { player.loadTracks() } label: {
                    HStack {
                        Text(hint).font(.system(size:12,weight:.medium)).lineLimit(2)
                        Image(systemName:"arrow.clockwise").font(.system(size:12))
                    }.padding(7).background(.white.opacity(0.12),in:RoundedRectangle(cornerRadius:10))
                }.buttonStyle(.plain).padding(6)
            }
            if results.isEmpty {
                Spacer()
                if player.homeHint == nil {
                    Text(page.queue ? (player.queueEnded && !player.searching ? "End of queue" : "Checking Up Next…") :
                         player.searching ? "Loading songs…" :
                         player.searchText.isEmpty ? "No songs here" : "No matching songs")
                        .font(.system(size:13,weight:.medium)).opacity(0.78)
                }
                if player.moreTracks { moreButton }
                Spacer()
            } else {
                #if PREVIEW
                VStack(spacing:0) {
                    ForEach(results.prefix(4)) { item in row(item) }
                }.padding(.top,3)
                Spacer(minLength:0)
                #else
                ScrollView {
                    LazyVStack(spacing:0) {
                        ForEach(results) { item in row(item) }
                        if player.moreTracks { moreButton }
                    }.padding(.vertical,4)
                }.scrollIndicators(.hidden).id(player.searchText)
                    .disabled(player.launching || player.pendingTrack != nil)
                #endif
            }
        }.frame(width:s,height:s)
            .background { Artwork(image:player.cover,side:s).blur(radius:28).overlay(.black.opacity(0.63)).allowsHitTesting(false) }
    }

    private var moreButton:some View {
        Button(player.searching ? "Loading…" : "Load more songs") { player.loadTracks(more:true) }
            .font(.system(size:12,weight:.semibold)).buttonStyle(.plain)
            .padding(9).background(.white.opacity(0.12),in:Capsule()).padding(.vertical,7)
            .disabled(player.searching || player.launching)
    }

    private func row(_ item:TrackItem) -> some View {
        TrackRow(item:item,height:rowHeight,waiting:player.pendingTrack == item) { player.loadTracks(play:item) }
            .padding(.horizontal,7)
    }
}

private struct TrackRow: View {
    let item:TrackItem
    let height:CGFloat
    let waiting:Bool
    let action:()->Void
    @State private var over = false
    private var artwork:URL? {
        guard let art = item.art, let url = URL(string:art), url.scheme == "https",
              let host = url.host?.lowercased(),
              [".googleusercontent.com",".ggpht.com",".ytimg.com"].contains(where:host.hasSuffix) else { return nil }
        return url
    }
    var body:some View {
        Button(action:action) {
            HStack(spacing:8) {
                ZStack {
                    Color.white.opacity(0.12)
                    Image(systemName:"music.note").font(.system(size:13)).opacity(0.75)
                    if let artwork {
                        TrackThumbnail(url:artwork).id(artwork)
                    }
                    if waiting {
                        Color.black.opacity(0.54)
                        ProgressView().controlSize(.small)
                    } else if over {
                        Color.black.opacity(0.54)
                        Image(systemName:"play.fill").font(.system(size:11,weight:.bold))
                    }
                }.frame(width:height-10,height:height-10).clipShape(RoundedRectangle(cornerRadius:6))
                VStack(alignment:.leading,spacing:2) {
                    Text(item.name).font(.system(size:13,weight:.medium)).lineLimit(1)
                    if !item.artist.isEmpty { Text(item.artist).font(.system(size:11)).opacity(0.7).lineLimit(1) }
                }.frame(maxWidth:.infinity,alignment:.leading)
                if let length = item.duration, length.contains(":"), length.count < 10 {
                    Text(length).font(.system(size:10.5).monospacedDigit()).opacity(0.62).fixedSize()
                }
            }.padding(.horizontal,6).frame(height:height)
                .background(.white.opacity(over ? 0.13 : 0),in:RoundedRectangle(cornerRadius:10))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { over = $0 }.help("Play " + item.name + " · " + item.artist)
    }
}
