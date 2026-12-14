import AppKit
if CommandLine.arguments.contains("--test-helper") { SafariHelper.run(test: false, echo: true) }
if CommandLine.arguments.contains("--test") { SafariHelper.run(test: true) }
if CommandLine.arguments.contains("--safari") { SafariHelper.run(test: false) }
import SwiftUI

final class MusicPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if firstResponder is NSTextView, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let selector = ["a":#selector(NSText.selectAll(_:)), "v":#selector(NSText.paste(_:)),
                           "x":#selector(NSText.cut(_:)), "c":#selector(NSText.copy(_:))][event.charactersIgnoringModifiers ?? ""] {
            return NSApp.sendAction(selector,to:nil,from:self)
        }
        return super.performKeyEquivalent(with:event)
    }
}

final class CardHost: NSHostingView<Card> {
    private var area: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard area == nil else { return }
        let tracker = NSTrackingArea(rect:.zero, options:[.activeAlways,.inVisibleRect,.mouseEnteredAndExited],owner:self,userInfo:nil)
        addTrackingArea(tracker)
        area = tracker
    }
    override func mouseEntered(with event:NSEvent) {
        if event.trackingArea === area { rootView.player.hovering = true }
        else { super.mouseEntered(with:event) }
    }
    override func mouseExited(with event:NSEvent) {
        if event.trackingArea === area { rootView.player.hovering = false }
        else { super.mouseExited(with:event) }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class Turntable: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    let player = Player()
    var panel: NSPanel!
    var item: NSStatusItem!
    let settings = UserDefaults.standard
    let sizes = [208, 248, 320]
    let menu = NSMenu()

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let other = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier!)
            .first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            other.activate()
            NSApp.terminate(nil)
            return
        }
        let stored = settings.integer(forKey:"side")
        player.size = CGFloat(sizes.contains(stored) ? stored : 248)
        let side = player.size
        panel = MusicPanel(contentRect:NSRect(x:0,y:0,width:side,height:side),
            styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        panel.title = "Turntable"
        panel.becomesKeyOnlyIfNeeded = true
        player.releaseKeyboard = { [weak self] in
            self?.panel.makeFirstResponder(nil)
            if self?.panel.isKeyWindow == true { self?.panel.resignKey() }
        }
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        let host = CardHost(rootView:Card(player:player))
        host.sizingOptions = []
        panel.contentView = host
        if let origin = settings.string(forKey:"origin") {
            panel.setFrameOrigin(NSPointFromString(origin))
        } else { resetPosition() }
        constrain()
        panel.delegate = self
        player.hide = { [weak self] in self?.panel.orderOut(nil) }
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName:"record.circle",accessibilityDescription:"Turntable")
        item.button?.toolTip = "Turntable"
        menu.delegate = self
        item.menu = menu
        NotificationCenter.default.addObserver(self,selector:#selector(constrain),
            name:NSApplication.didChangeScreenParametersNotification,object:nil)
        show()
    }

    @objc func resetPosition() {
        guard let area = NSScreen.main?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x:area.maxX-player.size-22,y:area.minY+22))
    }

    @objc func constrain() {
        guard let area = panel.screen?.visibleFrame else { resetPosition(); return }
        let f = panel.frame
        panel.setFrameOrigin(NSPoint(x:max(area.minX,min(f.minX,area.maxX-f.width)),
                                     y:max(area.minY,min(f.minY,area.maxY-f.height))))
    }

    func windowDidMove(_ notification: Notification) {
        settings.set(NSStringFromPoint(panel.frame.origin),forKey:"origin")
    }

    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        show()
        return true
    }

    func show() {
        player.visible = true
        panel.orderFrontRegardless()
        player.hovering = panel.frame.contains(NSEvent.mouseLocation)
        if player.playlists == nil { player.perform("read") }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title:String, _ action:Selector) -> NSMenuItem {
            let entry = NSMenuItem(title:title,action:action,keyEquivalent:"")
            entry.target = self
            menu.addItem(entry)
            return entry
        }
        _ = add(panel.isVisible ? "Hide Turntable" : "Show Turntable", #selector(toggle))
        _ = add("Show YouTube Music", #selector(openMusic))
        menu.addItem(.separator())
        for (i,size) in sizes.enumerated() {
            let row = add(["Small","Medium","Large"][i], #selector(resize(_:)))
            row.tag = size
            row.state = CGFloat(size) == player.size ? .on : .off
        }
        _ = add("Reset Position",#selector(resetPosition))
        menu.addItem(.separator())
        _ = add("Quit Turntable", #selector(quit))
    }
    @objc func toggle() { if panel.isVisible { player.dismiss() } else { show() } }
    @objc func openMusic() { player.openMusic() }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func resize(_ item:NSMenuItem) {
        let side = CGFloat(item.tag)
        let old = panel.frame
        player.size = side
        settings.set(item.tag,forKey:"side")
        panel.setFrame(NSRect(x:old.midX-side/2,y:old.midY-side/2,width:side,height:side),display:true)
        constrain()
        panel.invalidateShadow()
    }
}

let app = NSApplication.shared
let delegate = Turntable()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
