import SwiftUI
@main
struct Render {
    @MainActor static func main() {
        _ = NSApplication.shared
        Player().testRecoveryAndReceipts()
        testPicker()
        testHome()
        testGlobalSearch()
        testCatalogSearch()
        testExplore()
        testPlaylistRemoval()
        testTracks()
        testQueueEnd()
        testTrackCache()
        let player = Player()
        let card = Card(player:player)
        player.size = CommandLine.arguments.contains("small") ? 208 : 248
        for state in ["idle","hover","source","confirm","saved","playlist","waiting","setup","home","explore","results","editions","queue","tracks"] {
            player.sample(state)
            let renderer = ImageRenderer(content: card.frame(width:player.size,height:player.size))
            renderer.scale = 2
            guard let cg = renderer.cgImage else { fatalError() }
            let png = NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:])!
            try! png.write(to:URL(fileURLWithPath:"dist/\(state).png"))
        }
    }
}
