import SwiftUI
@main
struct Icon {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let side = CGFloat(412)
        let border = RoundedRectangle(cornerRadius:96,style:.continuous)
        let icon = Artwork(image:nil,side:side)
            .clipShape(border)
            .overlay(border.strokeBorder(.white.opacity(0.28),lineWidth:3))
            .shadow(color:.black.opacity(0.24),radius:9,y:8)
            .frame(width:512,height:512)
        // Each ICNS chunk has a four-byte type and a big-endian length.
        func chunk(_ type:String, _ body:Data) -> Data {
            let size = UInt32(body.count + 8).bigEndian
            return Data(type.utf8) + withUnsafeBytes(of:size) { Data($0) } + body
        }
        var images = Data()
        for (pixels, types) in [(16, ["icp4"]), (32, ["icp5", "ic11"]),
                                (64, ["icp6", "ic12"]), (128, ["ic07"]),
                                (256, ["ic08", "ic13"]), (512, ["ic09", "ic14"]),
                                (1024, ["ic10"])] {
            let renderer = ImageRenderer(content:icon)
            renderer.scale = CGFloat(pixels) / 512
            guard let image = renderer.cgImage,
                  let png = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])
                else { fatalError("Could not render icon at \(pixels)px") }
            for type in types { images.append(chunk(type,png)) }
        }
        try chunk("icns",images).write(to:URL(fileURLWithPath:"dist/AppIcon.icns"))
    }
}
