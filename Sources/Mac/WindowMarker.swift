import AppKit

/// Stored alongside a snapshot only. Never enumerate any other window IDs.
struct WindowTarget: Sendable {
    let id: CGWindowID
    let owner: pid_t
    let frame: CGRect
    let captured: ContinuousClock.Instant

    func rect(for box: CGRect, live: CGRect, pid: pid_t, primaryTop: CGFloat,
              now: ContinuousClock.Instant = .now) -> CGRect? {
        guard id != kCGNullWindowID, owner > 0, owner == pid, now >= captured,
              captured.duration(to: now) < .seconds(30), frame == live,
              !frame.isEmpty, !frame.isInfinite, primaryTop.isFinite, box.width > 0, box.height > 0,
              CGRect(x: 0, y: 0, width: 1, height: 1).contains(box) else { return nil }
        // WindowServer uses top-left coordinates. Vision and AppKit use bottom-left.
        return CGRect(x: frame.minX + box.minX * frame.width,
                      y: primaryTop - frame.maxY + box.minY * frame.height,
                      width: box.width * frame.width, height: box.height * frame.height)
    }

    @MainActor
    func currentRect(_ box: CGRect) -> CGRect? {
        guard let top = NSScreen.screens.first?.frame.maxY, id != kCGNullWindowID else { return nil }
        // Core Graphics takes a CFArray of unretained, pointer-sized window IDs.
        var value = UnsafeRawPointer(bitPattern: UInt(id))
        guard let ids = CFArrayCreate(nil, &value, 1, nil),
              let rows = CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]],
              rows.count == 1, let row = rows.first,
              row[kCGWindowNumber as String] as? CGWindowID == id,
              row[kCGWindowIsOnscreen as String] as? Bool == true,
              let pid = row[kCGWindowOwnerPID as String] as? pid_t,
              let bounds = row[kCGWindowBounds as String] as? NSDictionary,
              let live = CGRect(dictionaryRepresentation: bounds),
              let mark = rect(for: box, live: live, pid: pid, primaryTop: top),
              NSScreen.screens.contains(where: { $0.frame.contains(mark) }) else { return nil }
        return mark
    }

    @MainActor
    func visibleRect(_ box: CGRect, except window: NSWindow?) -> CGRect? {
        guard let mark = currentRect(box) else { return nil }
        let center = CGPoint(x: mark.midX, y: mark.midY)
        var front = NSWindow.windowNumber(at: center, belowWindowWithWindowNumber: 0)
        if let window, front == window.windowNumber {
            front = NSWindow.windowNumber(at: center, belowWindowWithWindowNumber: front)
        }
        return front == Int(id) ? mark : nil
    }
}

/// A dismissible visual cue. It takes neither key focus nor mouse input.
@MainActor
final class WindowMarker {
    private var expiry: Task<Void, Never>?
    private var panel: NSPanel?

    func cancel() {
        expiry?.cancel()
        expiry = nil
        panel?.orderOut(nil)
        panel = nil
    }

    func show(_ target: WindowTarget, box: CGRect, above assistant: NSWindow) -> Bool {
        cancel()
        guard let rect = target.visibleRect(box, except: assistant) else { return false }
        let cue = NSPanel(contentRect: rect.insetBy(dx: -9, dy: -8),
                          styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        cue.isOpaque = false
        cue.backgroundColor = .clear
        cue.hasShadow = false
        cue.ignoresMouseEvents = true
        cue.isReleasedWhenClosed = false
        cue.isRestorable = false
        cue.hidesOnDeactivate = false
        cue.level = .floating
        cue.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        cue.contentView = Outline(frame: .init(origin: .zero, size: cue.frame.size))
        panel = cue
        assistant.orderOut(nil)
        cue.orderFrontRegardless()
        expiry = Task { [weak self, weak cue] in
            for _ in 0..<20 {
                do { try await Task.sleep(for: .milliseconds(125)) } catch { return }
                guard !Task.isCancelled else { return }
                if target.visibleRect(box, except: cue) != rect { break }
            }
            self?.cancel()
        }
        return true
    }

    private final class Outline: NSView {
        override func draw(_ dirtyRect: NSRect) {
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 4), xRadius: 6, yRadius: 6)
            NSColor(calibratedRed: 0.20, green: 0.08, blue: 0.44, alpha: 0.96).setStroke()
            path.lineWidth = 6
            path.stroke()
            NSColor(calibratedRed: 1, green: 0.79, blue: 0.22, alpha: 1).setStroke()
            path.lineWidth = 3
            path.stroke()
        }
    }
}
