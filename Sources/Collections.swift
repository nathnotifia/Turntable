import SwiftUI
import ImageIO

struct CollectionCover: Codable, Hashable, Identifiable {
    let name, id, art: String
    var valid: Bool {
        id.range(of: #"^[A-Za-z0-9_-]{1,128}$"#,options:.regularExpression) != nil && !name.isEmpty
    }
}

struct Collections: Decodable, Equatable {
    var library: [CollectionCover] = []
    var mixes: [CollectionCover] = []

    func cover(_ name:String) -> CollectionCover? {
        let hits = library.filter { $0.name == name }
        return hits.count == 1 ? hits.first : nil
    }
}

final class ArtCache {
    static let shared = ArtCache()
    private let memory = NSCache<NSString,NSImage>()
    private let folder = FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0]
        .appendingPathComponent("org.turntableplayer.Turntable/Covers",isDirectory:true)
    private let session = URLSession(configuration:.ephemeral)
    private init() {
        memory.totalCostLimit = 28 * 1024 * 1024
        try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    }

    func image(_ item:CollectionCover) -> NSImage? {
        guard item.valid else { return nil }
        if let hit = memory.object(forKey:item.id as NSString) { return hit }
        let path = folder.appendingPathComponent(item.id + ".img")
        guard let source = CGImageSourceCreateWithURL(path as CFURL,nil) else { return nil }
        return thumbnail(source,item.id)
    }

    private func thumbnail(_ source:CGImageSource,_ id:String) -> NSImage? {
        let opts = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                    kCGImageSourceCreateThumbnailWithTransform:true,
                    kCGImageSourceThumbnailMaxPixelSize:312] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source,0,opts) else { return nil }
        let image = NSImage(cgImage:cg,size:NSSize(width:cg.width,height:cg.height))
        memory.setObject(image,forKey:id as NSString,cost:cg.width * cg.height * 4)
        return image
    }

    // If macOS evicts a cover, restore only the public image. Safari sign-in
    // data stays in Safari.
    func restore(_ item:CollectionCover) async -> NSImage? {
        guard item.valid, let url = URL(string:item.art), url.scheme == "https",
              let host = url.host?.lowercased(),
              ["yt3.googleusercontent.com","lh3.googleusercontent.com","i.ytimg.com","www.gstatic.com"].contains(host) ||
              (host == "music.youtube.com" && url.path == "/image/mixart"),
              let (data,response) = try? await session.data(from:url),
              data.count <= 4*1024*1024, response.mimeType?.hasPrefix("image/") == true,
              let source = CGImageSourceCreateWithData(data as CFData,nil),
              let result = thumbnail(source,item.id) else { return nil }
        try? data.write(to:folder.appendingPathComponent(item.id + ".img"),options:.atomic)
        return result
    }
}

struct CoverArt:View {
    let record:CollectionCover?
    let name:String
    let size:CGFloat
    @State private var restored:NSImage?
    private var hue: Double { Double(name.utf8.reduce(0) { ($0 * 31 + Int($1)) % 360 })/360 }
    var body:some View {
        let cached = record.flatMap { ArtCache.shared.image($0) }
        return ZStack {
            if let image = cached ?? restored {
                Image(nsImage:image).resizable().scaledToFill()
            } else {
                LinearGradient(colors:[Color(hue:hue,saturation:0.49,brightness:0.91),
                                       Color(hue:(hue+0.13).truncatingRemainder(dividingBy:1),saturation:0.82,brightness:0.39)],
                               startPoint:.topLeading,endPoint:.bottomTrailing)
                Text(String(name.prefix(1)).uppercased()).font(.system(size:size*0.45,weight:.heavy,design:.rounded))
            }
        }
        .frame(width:size,height:size).clipped()
        .task(id:record?.id) {
            restored = nil
            if cached == nil, let record, let image = await ArtCache.shared.restore(record), !Task.isCancelled {
                restored = image
            }
        }
    }
}
