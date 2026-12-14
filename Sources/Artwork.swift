import SwiftUI

struct Artwork: View {
    let image: NSImage?
    let side: CGFloat
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red:0.18,green:0.12,blue:0.21), Color(red:0.61,green:0.30,blue:0.23), Color(red:0.11,green:0.10,blue:0.15)], startPoint:.topLeading, endPoint:.bottomTrailing)
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
                    .frame(width: side, height: side).clipped().transition(.opacity)
                    .id(ObjectIdentifier(image))
            } else {
                RadialGradient(colors: [Color(red:1,green:0.77,blue:0.48), Color(red:0.88,green:0.37,blue:0.17).opacity(0.55),.clear],
                    center:UnitPoint(x:0.84,y:0.09),startRadius:0,endRadius:side*0.83)
                ZStack {
                    Circle().fill(AngularGradient(colors: [.black,.gray,.black,.black,.gray,.black], center:.center))
                    ForEach(0..<24,id:\.self) { n in
                        Circle().inset(by:CGFloat(n)*side*0.013).stroke(.white.opacity(0.15),lineWidth:0.5)
                    }
                    Circle().fill(.orange).frame(width:side*0.28)
                    Circle().fill(.black).frame(width:side*0.045)
                }.frame(width:side*0.97,height:side*0.97).rotationEffect(.degrees(-50))
                    .offset(x:side*0.23,y:side*0.06).opacity(0.74)
            }
        }.frame(width:side,height:side).clipped()
    }
}

struct DragSurface: NSViewRepresentable {
    final class Handle: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with:event) }
    }
    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ view: Handle, context: Context) {}
}

struct Glyph: View {
    let icon: String
    let label: String
    var size: CGFloat = 16
    var disc = false
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action:action) {
            Image(systemName:icon)
                .font(.system(size:size,weight:.semibold))
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                .background {
                    Circle().fill(.white.opacity(hover ? 0.21 : disc ? 0.11 : 0))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label).help(label)
        .scaleEffect(hover ? 1.085 : 1)
        .onHover { hover = $0 }
        .animation(.easeOut(duration:0.13),value:hover)
    }
}
