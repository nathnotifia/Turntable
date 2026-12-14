import SwiftUI

struct Card: View {
    @ObservedObject var player: Player
    private var hovering: Bool { player.hovering }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var s: CGFloat { player.size }
    private var radius: CGFloat { s * 0.102 }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius:radius,style:.continuous) }

    var body: some View {
        ZStack {
            Artwork(image:player.cover,side:s).allowsHitTesting(false)
            #if !PREVIEW
            DragSurface()
            #endif
            if let page = player.trackPage {
                TrackListView(player:player,page:page).transition(.opacity)
            } else if player.showingHome {
                HomeView(player:player).transition(.opacity)
            } else if let rows = player.playlists {
                picker(rows)
            } else if player.song?.title.isEmpty == true {
                VStack {
                    if hovering {
                        browseArrow
                    }
                    Spacer()
                    Button(action:player.openHome) {
                        Label("Choose music",systemImage:"music.note.list")
                            .font(.system(size:13,weight:.semibold))
                            .padding(.vertical,10).padding(.horizontal,17)
                            .background(.black.opacity(0.55),in:Capsule())
                    }.buttonStyle(.plain)
                }.padding(12)
            } else if let song = player.song {
                if let target = player.removalPrompt, target == player.removable {
                    confirmRemoval(target).transition(.opacity)
                } else if hovering || player.scrubbing || player.toast != nil {
                    controls(song).transition(.opacity)
                }
            } else {
                setup
            }
        }
        .frame(width:s,height:s)
        .foregroundStyle(.white).preferredColorScheme(.dark)
        .clipShape(shape)
        .overlay(shape.strokeBorder(LinearGradient(colors:[.white.opacity(0.59),.white.opacity(0.11),.white.opacity(0.28)],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:0.85).allowsHitTesting(false))
        .animation(reduceMotion ? nil : .easeInOut(duration:0.19),value:hovering)
        .animation(reduceMotion ? nil : .easeInOut(duration:0.22),value:player.cover)
        .animation(reduceMotion ? nil : .easeOut(duration:0.15),value:player.showingHome)
        .animation(reduceMotion ? nil : .easeOut(duration:0.15),value:player.trackPage)
        .animation(reduceMotion ? nil : .easeOut(duration:0.09),value:player.playlists != nil)
        .animation(reduceMotion ? nil : .easeOut(duration:0.12),value:player.removalPrompt)
    }

    private func corner(_ icon: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Glyph(icon:icon,label:name,size:12,action:action)
            .frame(width:28,height:28)
            .background(.black.opacity(0.38),in:Circle())
            .background(.ultraThinMaterial,in:Circle())
    }

    private var browseArrow: some View {
        corner("arrow.left","Playlists and search",player.openHome)
            .frame(maxWidth:.infinity,alignment:.leading)
    }

    private func controls(_ song: Song) -> some View {
        ZStack(alignment:.bottom) {
            LinearGradient(colors:[.black.opacity(0.19),.clear,.clear,.black.opacity(0.46)],startPoint:.top,endPoint:.bottom)
                .allowsHitTesting(false)
            VStack(spacing:0) {
                HStack {
                    browseArrow
                    Button(action:player.openQueue) {
                        HStack(spacing:5) {
                            Image(systemName:"text.line.first.and.arrowtriangle.forward").font(.system(size:13,weight:.semibold))
                            Text("Up Next").font(.system(size:12,weight:.semibold))
                        }.padding(.horizontal,10).frame(height:28)
                            .background(.black.opacity(0.45),in:Capsule())
                            .background(.ultraThinMaterial,in:Capsule())
                            .contentShape(Capsule())
                    }.buttonStyle(.plain).help("Show upcoming songs")
                }.padding(12)
                Spacer()
                if let toast = player.toast, !player.scrubbing {
                    Text(toast).font(.system(size:12,weight:.medium)).multilineTextAlignment(.center)
                        .lineLimit(1).minimumScaleFactor(0.85).truncationMode(.middle)
                        .padding(.horizontal,11).padding(.vertical,6).background(.black.opacity(0.76),in:Capsule())
                        .padding(5).allowsHitTesting(false)
                }
                VStack(spacing:2) {
                    HStack(spacing:5) {
                        VStack(alignment:.leading,spacing:2) {
                            Text(song.title).font(.system(size:15,weight:.semibold)).lineLimit(1)
                            Text(song.artist).font(.system(size:12,weight:.medium)).opacity(0.75).lineLimit(1)
                        }.frame(maxWidth:.infinity,alignment:.leading).allowsHitTesting(false)
                        if let target = player.removable {
                            Glyph(icon:"text.badge.minus",label:"Remove from \(target.name)",size:17,disc:true) {
                                player.askRemoval(target)
                            }.frame(width:32,height:32)
                        }
                        Glyph(icon:"text.badge.plus",label:"Save to playlist",size:17,disc:true) { player.perform("openList") }
                            .frame(width:32,height:32)
                    }.padding(.horizontal,7)
                    if let length = song.duration, length > 0 {
                        Scrubber(player:player,song:song,length:length)
                            .id(song.track).padding(.horizontal,8)
                    }
                    HStack(spacing:0) {
                        Glyph(icon:song.disliked ? "hand.thumbsdown.fill" : "hand.thumbsdown",label:song.disliked ? "Undo dislike" : "Dislike",size:15) { player.perform("dislike") }
                        Glyph(icon:"backward.fill",label:"Previous track",size:18) { player.perform("previous") }
                        Glyph(icon:song.playing ? "pause.fill" : "play.fill",label:song.playing ? "Pause" : "Play",size:24) { player.perform("toggle") }
                        Glyph(icon:"forward.fill",label:"Next track",size:18) { player.perform("next") }
                        Glyph(icon:song.liked ? "hand.thumbsup.fill" : "hand.thumbsup",label:song.liked ? "Undo like" : "Like",size:15) { player.perform("like") }
                    }.frame(height:35)
                }
                .padding(.horizontal,7).padding(.top,12).padding(.bottom,6)
                .background {
                    GeometryReader { area in
                        Artwork(image:player.cover,side:s).blur(radius:22)
                            .frame(width:area.size.width,height:area.size.height,alignment:.bottom)
                            .clipped().overlay(Color.black.opacity(0.51))
                    }.allowsHitTesting(false)
                }
                .clipShape(RoundedRectangle(cornerRadius:radius-7,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:radius-7,style:.continuous).strokeBorder(.white.opacity(0.23),lineWidth:0.7).allowsHitTesting(false))
                .padding(7)
            }
        }
    }

    private func confirmRemoval(_ target: PlaylistSource) -> some View {
        VStack(spacing:9) {
            CoverArt(record:player.collections.cover(target.name),name:target.name,size:s < 220 ? 38 : 50)
                .clipShape(RoundedRectangle(cornerRadius:8))
            VStack(spacing:4) {
                Text("Remove from \(target.name)?").font(.system(size:15,weight:.semibold))
                    .lineLimit(2).minimumScaleFactor(0.8)
                Text(player.song?.title ?? "").font(.system(size:12,weight:.medium))
                    .lineLimit(2).opacity(0.8)
            }.multilineTextAlignment(.center)
            HStack(spacing:7) {
                Button(action:player.cancelRemoval) {
                    Text("Cancel").frame(maxWidth:.infinity).padding(.vertical,9)
                        .background(.white.opacity(0.16),in:Capsule())
                }
                Button { player.confirmRemoval(target) } label: {
                    Text("Remove").frame(maxWidth:.infinity).padding(.vertical,9)
                        .background(Color(red:0.77,green:0.19,blue:0.20),in:Capsule())
                }
            }.buttonStyle(.plain).font(.system(size:13,weight:.semibold)).padding(.top,4)
        }
        .padding(15).frame(width:s,height:s)
        .background { Artwork(image:player.cover,side:s).blur(radius:26).overlay(.black.opacity(0.61)).allowsHitTesting(false) }
    }

    private func picker(_ rows: [Playlist]) -> some View {
        VStack(spacing:0) {
            HStack {
                corner("chevron.left","Back to artwork") { player.perform("cancel") }
                Text(player.pickerHint ?? "Save to playlist")
                    .font(.system(size:player.pickerHint == nil ? 15 : 13,weight:.semibold))
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer()
            }.padding(.leading,11).padding(.trailing,11).padding(.vertical,10)
            Divider()
            if player.canRetryPicker {
                if rows.isEmpty { Spacer() }
                Button(action:player.retryPicker) {
                    Label(player.queuedIndex == nil ? "Reload playlists" : "Retry selection",systemImage:"arrow.clockwise")
                        .font(.system(size:12,weight:.semibold))
                        .frame(maxWidth:.infinity).padding(.vertical,8)
                        .background(.white.opacity(0.17),in:Capsule())
                        .contentShape(Capsule())
                }.buttonStyle(.plain).padding(.horizontal,15).padding(.vertical,7)
                if rows.isEmpty { Spacer() }
            }
            if rows.isEmpty {
                if !player.canRetryPicker {
                    Spacer()
                    ProgressView().controlSize(.small)
                    Spacer()
                }
            } else {
                let entries = VStack(spacing:0) {
                    ForEach(rows.indices,id:\.self) { index in
                        let destination = rows[index]
                        PlaylistRow(list:destination, cover:player.collections.cover(destination.name), waiting:player.queuedIndex == index) {
                            player.pick(destination,shownAt:index)
                        }
                    }
                }.padding(6)
                #if PREVIEW
                entries.frame(maxHeight:.infinity,alignment:.top)
                #else
                ScrollView { entries }.disabled(player.queuedIndex != nil)
                #endif
            }
        }
        .frame(width:s,height:s)
        .background {
            Artwork(image:player.cover,side:s).blur(radius:27).overlay(.black.opacity(0.62)).allowsHitTesting(false)
        }
    }

    private var setup: some View {
        let state = player.status
        let info: (String,String,String)
        switch state {
        case "connecting": info = ("Turntable","Connecting to Safari…","")
        case "timeout": info = ("Safari didn’t reply","Check for a permission prompt, then try again with YouTube Music open in Safari.","Try again")
        case "bridgeError": info = ("Connection lost","Turntable couldn’t reach its Safari helper. Try again to restart the connection.","Try again")
        case "noTab": info = ("Turntable","Play a song in Safari to see its artwork here.","Open YouTube Music")
        case "idle": info = ("Ready to play","Choose a song in YouTube Music.","Show in Safari")
        case "permission": info = ("Allow Safari access","In System Settings → Privacy & Security → Automation, allow Turntable to control Safari.","Try again")
        case "javascript": info = ("Connect Safari","Safari Settings → Advanced → Show features for web developers. In Developer, enable Allow JavaScript from Apple Events.","Try again")
        default: info = ("Reconnect Safari","Check Safari’s Developer setting for JavaScript from Apple Events.\n\(state)","Try again")
        }
        return ZStack(alignment:.topTrailing) {
            LinearGradient(colors:[.black.opacity(0.17),.black.opacity(0.81)],startPoint:.top,endPoint:.bottom).allowsHitTesting(false)
            VStack(alignment:.leading,spacing:s < 220 ? 6 : 9) {
                Spacer()
                Text(info.0).font(.system(size:19,weight:.semibold))
                Text(info.1).font(.system(size:s < 220 ? 11.5 : 13)).lineSpacing(1).fixedSize(horizontal:false,vertical:true).opacity(0.9)
                if !info.2.isEmpty {
                    Button(action:player.openMusic) {
                        Text(info.2).font(.system(size:12,weight:.semibold)).padding(.vertical,9)
                            .frame(maxWidth:.infinity).background(.white.opacity(0.16),in:Capsule())
                            .overlay(Capsule().strokeBorder(.white.opacity(0.31),lineWidth:0.7))
                            .contentShape(Capsule())
                    }.buttonStyle(.plain).padding(.top,3)
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(s*0.078)
            if hovering { corner("xmark","Hide player",player.dismiss).padding(10) }
        }
    }
}

private struct PlaylistRow: View {
    let list: Playlist
    let cover: CollectionCover?
    let waiting: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action:action) {
            HStack(spacing:8) {
                CoverArt(record:cover,name:list.name,size:30).clipShape(RoundedRectangle(cornerRadius:6))
                VStack(alignment:.leading,spacing:2) {
                    Text(list.name).font(.system(size:13,weight:.medium)).lineLimit(1)
                    if !list.detail.isEmpty { Text(list.detail).font(.system(size:11)).opacity(0.64).lineLimit(1) }
                }
                Spacer()
                if waiting { ProgressView().controlSize(.small) }
                else { Image(systemName:"plus").font(.system(size:12)).opacity(hover ? 1 : 0.52) }
            }.padding(.horizontal,10).frame(height:43)
                .background(.white.opacity(hover ? 0.14 : 0),in:RoundedRectangle(cornerRadius:11))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(list.name).onHover { hover = $0 }
    }
}

private struct Scrubber: View {
    @ObservedObject var player: Player
    let song: Song
    let length: Double
    @State private var preview: Double?
    @State private var over = false

    private func seconds(_ x: CGFloat, _ width: CGFloat) -> Double {
        min(1,max(0,x / max(1,width))) * length
    }

    private func stamp(_ position: Double) -> String {
        let whole = Int(position)
        return String(format:"%d:%02d", whole / 60, whole % 60)
    }

    private func bar(at date: Date) -> some View {
        let elapsed = min(3,max(0,date.timeIntervalSince(player.observedAt)))
        let time = preview ?? player.requestedPosition ?? min(length, max(0,(song.position ?? 0) + elapsed * (song.speed ?? 0)))
        let active = preview != nil || over
        return GeometryReader { geo in
            let w = geo.size.width
            let x = w * time / length
            ZStack(alignment:.leading) {
                Capsule().fill(.white.opacity(0.25)).frame(height:active ? 5 : 3)
                Capsule().fill(.white.opacity(0.94)).frame(width:x,height:active ? 5 : 3)
                Circle().fill(.white).frame(width:active ? 10 : 6, height:active ? 10 : 6)
                    .offset(x:x - (active ? 5 : 3))
                if preview != nil {
                    Text(stamp(time)).font(.system(size:11,weight:.semibold).monospacedDigit())
                        .padding(.horizontal,7).padding(.vertical,3).background(.black.opacity(0.84),in:Capsule())
                        .fixedSize().offset(x:min(w-42,max(0,x-21)),y:-21)
                }
            }
            .frame(width:w,height:geo.size.height)
            .contentShape(Rectangle())
            .onHover { over = $0 }
            .gesture(DragGesture(minimumDistance:0)
                .onChanged { gesture in
                    player.scrubbing = true
                    preview = seconds(gesture.location.x,w)
                }
                .onEnded { gesture in
                    let target = seconds(gesture.location.x,w)
                    player.seek(target,on:song.track)
                    player.scrubbing = false
                    preview = nil
                })
        }
        .frame(height:18)
        .onDisappear { player.scrubbing = false }
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("Song position")
        .accessibilityValue(stamp(time) + " of " + stamp(length))
        .accessibilityAdjustableAction { direction in
            player.seek(min(length,max(0,time + (direction == .increment ? 1 : -1) * length/100)),on:song.track)
        }
    }

    @ViewBuilder var body: some View {
        #if PREVIEW
        bar(at:player.observedAt)
        #else
        TimelineView(.animation(minimumInterval:0.1,paused:!song.playing || preview != nil)) { timeline in
            bar(at:timeline.date)
        }
        #endif
    }
}
