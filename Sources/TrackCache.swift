import SwiftUI
import CryptoKit
import ImageIO

// A snapshot is for display only. Playlist IDs exposed by the library can
// survive relaunch. Special collections such as LM are unique only per tab.
final class TrackCache {
    struct Snapshot: Codable {
        let playlistID: String
        let songs: [TrackItem]
        let more: Bool
        var saved = Date()
    }

    private final class Entry {
        let value: Snapshot
        init(_ value: Snapshot) { self.value = value }
    }
    static let shared = TrackCache()
    private let memory = NSCache<NSString,Entry>()
    private let files = DispatchQueue(label:"Turntable.TrackCache",qos:.utility)
    private let root: URL
    private let lifetime: TimeInterval = 14*24*3600

    init(folder:URL? = nil) {
        root = folder ?? FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("org.turntableplayer.Turntable/Tracks",isDirectory:true)
        memory.countLimit = 40
        memory.totalCostLimit = 25000
        files.async { self.prune() }
    }

    static func key(id:String?,name:String,scope:String) -> String {
        if let id, id.hasPrefix("PL"), id.count > 10 { return "library/" + id }
        return scope + "/" + (id.map { "id/" + $0 } ?? "name/" + name)
    }

    private func url(_ key:String) -> URL {
        let hash = SHA256.hash(data:Data(key.utf8)).map { String(format:"%02x",$0) }.joined()
        return root.appendingPathComponent(hash + ".json")
    }

    private func prune() {
        let manager = FileManager.default
        let keys:Set<URLResourceKey> = [.contentModificationDateKey,.fileSizeKey]
        let urls = (try? manager.contentsOfDirectory(at:root,includingPropertiesForKeys:Array(keys))) ?? []
        let info = urls.filter { $0.pathExtension == "json" }.map { ($0,try? $0.resourceValues(forKeys:keys)) }
        var bytes = 0
        for (url,attrs) in info.sorted(by:{ ($0.1?.contentModificationDate ?? .distantPast) > ($1.1?.contentModificationDate ?? .distantPast) }) {
            bytes += attrs?.fileSize ?? 0
            if bytes > 24*1024*1024 || (attrs?.contentModificationDate ?? .distantPast).timeIntervalSinceNow < -lifetime {
                try? manager.removeItem(at:url)
            }
        }
    }

    func read(_ key:String, receive:@escaping (Snapshot)->Void) {
        if let hit = memory.object(forKey:key as NSString)?.value, hit.saved.timeIntervalSinceNow > -lifetime {
            receive(hit)
            return
        }
        memory.removeObject(forKey:key as NSString)
        files.async {
            guard let data = try? Data(contentsOf:self.url(key)),
                  let snapshot = try? JSONDecoder().decode(Snapshot.self,from:data),
                  snapshot.saved.timeIntervalSinceNow > -self.lifetime else { return }
            DispatchQueue.main.async {
                if self.memory.object(forKey:key as NSString) == nil {
                    self.memory.setObject(Entry(snapshot),forKey:key as NSString,cost:snapshot.songs.count)
                    receive(snapshot)
                }
            }
        }
    }

    func save(_ value:Snapshot, key:String) {
        memory.setObject(Entry(value),forKey:key as NSString,cost:value.songs.count)
        files.async {
            guard let data = try? JSONEncoder().encode(value) else { return }
            try? FileManager.default.createDirectory(at:self.root,withIntermediateDirectories:true)
            try? data.write(to:self.url(key),options:.atomic)
            self.prune()
        }
    }

    #if PREVIEW
    func flush() { files.sync {} }
    #endif
}

// Keep small decoded covers for quick scrolling and reuse image responses
// under a separate, bounded URL cache. Only visible rows request artwork.
final class TrackArt {
    static let shared = TrackArt()
    private let memory = NSCache<NSURL,NSImage>()
    private let session: URLSession
    private init() {
        memory.totalCostLimit = 12*1024*1024
        let config = URLSessionConfiguration.default
        let root = FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("org.turntableplayer.Turntable/Thumbnails",isDirectory:true)
        config.urlCache = URLCache(memoryCapacity:4*1024*1024,diskCapacity:64*1024*1024,directory:root)
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        session = URLSession(configuration:config)
    }

    func image(_ url:URL) -> NSImage? { memory.object(forKey:url as NSURL) }

    func load(_ url:URL) async -> NSImage? {
        if let hit = image(url) { return hit }
        guard let (data,response) = try? await session.data(from:url),
              !Task.isCancelled, data.count <= 3*1024*1024, response.mimeType?.hasPrefix("image/") == true,
              let source = CGImageSourceCreateWithData(data as CFData,nil) else { return nil }
        let settings = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                        kCGImageSourceThumbnailMaxPixelSize:96,
                        kCGImageSourceShouldCacheImmediately:true] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source,0,settings) else { return nil }
        let image = NSImage(cgImage:cg,size:NSSize(width:cg.width,height:cg.height))
        memory.setObject(image,forKey:url as NSURL,cost:cg.bytesPerRow*cg.height)
        return image
    }
}

struct TrackThumbnail: View {
    let url:URL
    @State private var restored:NSImage?
    var body:some View {
        Group {
            if let image = restored ?? TrackArt.shared.image(url) {
                Image(nsImage:image).resizable().scaledToFill()
            } else { Color.clear }
        }.task(id:url) {
            let image = await TrackArt.shared.load(url)
            if !Task.isCancelled { restored = image }
        }
    }
}
