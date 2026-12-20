import AppKit
import Carbon.HIToolbox
import SwiftUI

#if !TESTING
@main
enum Igris {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif

/// Register specific chords with Carbon. No keyboard monitoring or event taps.
@MainActor
final class HotKey {
    private var shortcut: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let id: UInt32
    private let onChange: (Bool) -> Void
    private var pressed = false

    init(id: UInt32, onChange: @escaping (Bool) -> Void) {
        self.id = id
        self.onChange = onChange
    }

    func register(code: Int, modifiers: Int) -> Bool {
        let events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let handlerStatus = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard status == noErr, key.signature == 0x49475231 else { return OSStatus(eventNotHandledErr) }
            let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let actionID = key.id
            return MainActor.assumeIsolated {
                let hotKey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
                guard hotKey.id == actionID else { return OSStatus(eventNotHandledErr) }
                if hotKey.pressed != down {
                    hotKey.pressed = down
                    hotKey.onChange(down)
                }
                return noErr
            }
        }, events.count, events, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard handlerStatus == noErr else { return false }
        let key = EventHotKeyID(signature: 0x49475231, id: id)
        let success = RegisterEventHotKey(UInt32(code), UInt32(modifiers),
                                          key, GetApplicationEventTarget(), 0, &shortcut) == noErr
        if !success { unregister() }
        return success
    }

    func unregister() {
        if let shortcut { UnregisterEventHotKey(shortcut) }
        if let handler { RemoveEventHandler(handler) }
        shortcut = nil
        handler = nil
        pressed = false
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let session = Session()
    private var panel: NSWindow!
    private var statusItem: NSStatusItem!
    private var hotKey: HotKey?
    private var talkKey: HotKey?
    private var holdStart: Task<Void, Never>?
    private var fullFrame: CGRect?
    private var previousLayout = 0
    private var statusGlyph: NSImage?
    private let marker = WindowMarker()
    private lazy var selectionService = SelectionService(session: session)

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        menus()
        let frame = CGRect(x: 0, y: 0, width: 720, height: 578)
        panel = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        panel.title = "Igris"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isRestorable = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.delegate = self
        let content = NSHostingView(rootView: PanelView(session: session))
        content.sizingOptions = []
        panel.contentView = content
        panel.setContentSize(frame.size)
        panel.minSize = NSSize(width: 630, height: 515)
        panel.maxSize = NSSize(width: 1100, height: 960)
        panel.center()
        session.bringForward = { [weak self] in self?.show() }
        session.pointOut = { [weak self] target, box in
            guard let self, let panel, panel.isVisible, panel.isKeyWindow else { return false }
            return marker.show(target, box: box, above: panel)
        }
        session.clearEdits = { [weak self] in
            self?.panel?.undoManager?.removeAllActions()
        }
        session.layoutChanged = { [weak self] in self?.applyLayout() }
        session.configureTalk = { [weak self] enabled in self?.configureTalk(enabled) == true }
        session.liveVisible = { [weak self] in
            guard let panel = self?.panel, panel.isVisible, !panel.isMiniaturized,
                  panel.occlusionState.contains(.visible), !NSApp.isHidden else { return false }
            return NSScreen.screens.contains { $0.visibleFrame.contains(CGPoint(x: panel.frame.midX, y: panel.frame.midY)) }
        }
        session.hideLive = { [weak self] in self?.panel?.orderOut(nil) }
        session.microphoneChanged = { [weak self] active in self?.displayMicrophone(active) }
        applyLayout()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let icon = Artwork.canvas(66, 66) { c in
                Artwork.paintEmblem(c, at: CGPoint(x: 33, y: 33), width: 62, template: true)
            }
            let glyph = NSImage(cgImage: icon, size: .init(width: 19, height: 19))
            glyph.isTemplate = true
            statusGlyph = glyph
            button.image = glyph
            button.toolTip = "Igris — click to open or right-click for options"
            button.setAccessibilityLabel("Igris")
            button.target = self
            button.action = #selector(statusClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        let key = HotKey(id: 1) { [weak self] down in
            if down { self?.togglePanel(quick: true) }
        }
        hotKey = key
        if !key.register(code: kVK_Space, modifiers: optionKey | shiftKey) {
            session.shortcut = key.register(code: kVK_ANSI_I, modifiers: controlKey | optionKey) ? "⌃⌥I" : ""
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
                     NSWorkspace.screensDidSleepNotification] {
            center.addObserver(self, selector: #selector(hideAndClear), name: name, object: nil)
        }
        #if !IGRIS_CONTROL
        NSApp.servicesProvider = selectionService
        #else
        session.prepareLive()
        #endif
        show()
    }

    private func menus() {
        let main = NSMenu()
        let appMenu = NSMenu(title: "Igris")
        appMenu.addItem(withTitle: "Quit Igris", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let appRoot = NSMenuItem()
        main.addItem(appRoot)
        appRoot.submenu = appMenu
        let edit = NSMenu(title: "Edit")
        for (name, action, key) in [
            ("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"),
            ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
            ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")
        ] { edit.addItem(withTitle: name, action: action, keyEquivalent: key) }
        let editRoot = NSMenuItem()
        main.addItem(editRoot)
        editRoot.submenu = edit
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let windowRoot = NSMenuItem()
        main.addItem(windowRoot)
        windowRoot.submenu = window
        NSApp.mainMenu = main
    }

    @objc private func statusClicked() {
        guard NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true
        else { togglePanel(); return }
        guard let button = statusItem.button else { return }
        let options = NSMenu()
        #if IGRIS_CONTROL
        options.addItem(withTitle: PhoneStation.shared.stage == .paired ? "iPhone connected…" : "iPhone…",
                        action: #selector(showPhone), keyEquivalent: "").target = self
        options.addItem(withTitle: "Live voice", action: #selector(showVoice), keyEquivalent: "").target = self
        #endif
        options.addItem(withTitle: "Show Igris", action: #selector(show), keyEquivalent: "").target = self
        options.addItem(withTitle: "Clear & Hide", action: #selector(hideAndClear), keyEquivalent: "").target = self
        options.addItem(.separator())
        options.addItem(withTitle: "Quit Igris", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        options.popUp(positioning: nil, at: .init(x: 0, y: button.bounds.height + 3), in: button)
    }

    private func displayMicrophone(_ active: Bool) {
        guard let button = statusItem?.button else { return }
        button.image = active ? NSImage(systemSymbolName: "mic.fill", accessibilityDescription: "Igris is listening") : statusGlyph
        button.contentTintColor = active ? NSColor.systemRed : nil
    }

    private func configureTalk(_ enabled: Bool) -> Bool {
        talkKey?.unregister()
        talkKey = nil
        holdStart?.cancel()
        guard enabled else { return true }
        let key = HotKey(id: 2) { [weak self] down in self?.talkChanged(down) }
        guard key.register(code: kVK_ANSI_V, modifiers: optionKey | shiftKey) else { return false }
        talkKey = key
        return true
    }

    private func talkChanged(_ down: Bool) {
        holdStart?.cancel()
        if !down { session.endHold(); return }
        guard session.live == nil, !session.writing, !session.library, !session.help, session.preview == nil else { return }
        if !panel.isVisible { session.setCompact(true) }
        show()
        holdStart = Task { [weak self] in
            // Do not start capture if focus or the user's hold is lost.
            for _ in 0..<12 {
                do { try await Task.sleep(for: .milliseconds(20)) } catch { return }
                guard let self, !Task.isCancelled, session.holdEnabled else { return }
                if panel.isKeyWindow && NSApp.isActive { session.beginHold(); return }
            }
        }
    }

    private var visibleFrame: CGRect {
        let screens = NSScreen.screens.map { (frame: $0.frame, visible: $0.visibleFrame) }
        return Geometry.visibleFrame(at: NSEvent.mouseLocation, screens: screens) ?? panel.frame
    }

    private func applyLayout() {
        guard let panel else { return }
        panel.appearance = session.followSystem ? nil : NSAppearance(named: .darkAqua)
        let code = session.sizeCode
        guard code != previousLayout else { return }
        let visible = visibleFrame
        let isBar = code != 0
        if previousLayout == 0 { fullFrame = panel.frame }
        panel.minSize = NSSize(width: 100, height: 60)
        panel.maxSize = NSSize(width: 1100, height: 960)
        if isBar {
            let height: CGFloat = code == 3 ? LiveBar.height : (code == 2 ? 217 : 98)
            let width = min(594, visible.width)
            let x = previousLayout == 0 ? visible.midX - width/2 : panel.frame.minX
            let top = previousLayout == 0 ? visible.maxY - 12 : panel.frame.maxY
            let frame = Geometry.clamped(.init(x: x, y: top-height, width: width, height: height), to: visible)
            panel.setFrame(frame, display: true)
            panel.minSize = frame.size
            panel.maxSize = frame.size
        } else {
            let original = fullFrame ?? CGRect(x: visible.midX-360, y: visible.midY-289, width: 720, height: 578)
            panel.setFrame(Geometry.clamped(original, to: visible), display: true)
            panel.minSize = NSSize(width: 630, height: 515)
        }
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(type)?.isHidden = isBar
        }
        panel.level = isBar ? .floating : .normal
        previousLayout = code
    }

    private func togglePanel(quick: Bool = false) {
        if session.live != nil || (panel.isKeyWindow && panel.isVisible) { hideAndClear() }
        else {
            session.setCompact(quick)
            show()
        }
    }

    #if IGRIS_CONTROL
    @objc private func showPhone() { PhoneStation.shared.show() }

    @objc private func showVoice() {
        session.prepareLive()
        show()
    }
    #endif

    @objc func show() {
        marker.cancel()
        guard let panel else { return }
        let screens = NSScreen.screens.map { (frame: $0.frame, visible: $0.visibleFrame) }
        if !panel.isVisible, let visible = Geometry.visibleFrame(at: NSEvent.mouseLocation, screens: screens) {
            let size = panel.frame.size
            let y = session.compact || session.live != nil ? visible.maxY - 12 - size.height : visible.midY - size.height / 2
            let centered = CGRect(x: visible.midX - size.width / 2, y: y,
                                  width: size.width, height: size.height)
            panel.setFrame(Geometry.clamped(centered, to: visible).integral, display: false)
        }
        if panel.isMiniaturized { panel.deminiaturize(nil) }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        session.requestFocus()
    }

    @objc private func hideAndClear() {
        holdStart?.cancel()
        marker.cancel()
        session.clear()
        panel?.orderOut(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let live = session.live, !live.inSetup else { return }
        live.check()
    }

    func windowWillClose(_ notification: Notification) { session.clear() }
    func windowDidMiniaturize(_ notification: Notification) { session.clear() }
    func applicationDidHide(_ notification: Notification) { session.clear() }
    func applicationDidResignActive(_ notification: Notification) { session.lostFocus() }
    func applicationWillTerminate(_ notification: Notification) {
        holdStart?.cancel()
        marker.cancel()
        talkKey?.unregister()
        hotKey?.unregister()
        #if IGRIS_CONTROL
        PhoneStation.shared.stop()
        #endif
        session.clear()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
}
