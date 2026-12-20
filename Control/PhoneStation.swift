#if IGRIS_CONTROL
import AppKit
import CoreImage.CIFilterBuiltins
import IOKit.ps
import SwiftUI

@MainActor
final class PhoneStation: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = PhoneStation()
    enum Stage { case idle, starting, pairing, paired }
    @Published private(set) var stage = Stage.idle
    @Published private(set) var message = ""
    @Published private(set) var address = ""
    @Published private(set) var manualCode = ""
    @Published private(set) var qr: CGImage?
    @Published private(set) var expires = ""
    @Published private(set) var receiving = false
    @Published private(set) var holdingAwake = false
    @Published private(set) var accessible = false
    @Published private(set) var canAct = false
    @Published var actions = true
    @Published var typing = true
    @Published var stayAwake = true
    private var window: NSWindow?
    private var current = UUID()
    private var relay: PrivateRelay?
    private var server: PhoneListener?
    private var gateway: PhoneGateway?
    private var setup: Task<Void, Never>?
    private var watch: Task<Void, Never>?
    private var assertion: NSObjectProtocol?

    override init() {
        super.init()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self, selector: #selector(suspend), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(locked),
            name: Notification.Name("com.apple.screenIsLocked"), object: nil)
    }

    @objc private func suspend() { if stage != .idle { stop(PhoneIssue.interrupted.rawValue) } }
    @objc private func locked() {
        gateway?.pause()
        canAct = false
        if stage == .pairing || stage == .starting { stop("Pair again after unlocking your Mac.") }
    }

    func show() {
        if window == nil {
            let size = NSSize(width: 484, height: 612)
            let panel = NSWindow(contentRect: CGRect(origin: .zero, size: size),
                                 styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            panel.title = "Igris Control  ·  iPhone"
            panel.isReleasedWhenClosed = false
            panel.isRestorable = false
            panel.appearance = NSAppearance(named: .darkAqua)
            panel.delegate = self
            panel.contentView = NSHostingView(rootView: PhonePanel(station: self))
            panel.setContentSize(size)
            panel.center()
            window = panel
        }
        refreshAccess()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if stage != .paired { stop() }
    }

    func refreshAccess() {
        let enabled = ForegroundControl.authorized
        if enabled != accessible { accessible = enabled }
    }

    func enableAccess() {
        _ = ForegroundControl.requestPermission()
        refreshAccess()
    }

    static func makeQR(_ value: String) -> CGImage? {
        let qr = CIFilter.qrCodeGenerator()
        qr.message = Data(value.utf8)
        qr.correctionLevel = "M"
        guard let output = qr.outputImage else { return nil }
        let image = output.transformed(by: CGAffineTransform(scaleX: 7, y: 7))
        return CIContext().createCGImage(image, from: image.extent)
    }

    func start() {
        guard stage == .idle else { return }
        refreshAccess()
        message = ""
        let token = UUID()
        current = token
        let relay = PrivateRelay()
        let server = PhoneListener()
        self.relay = relay
        self.server = server
        stage = .starting
        setup = Task { [weak self] in
            guard let self else { return }
            do {
                let files = try PhoneGateway.Resources.bundled()
                let identity = try await relay.identity()
                guard current == token, !Task.isCancelled else { return }
                server.onFailure = { [weak self] in
                    if self?.current == token { self?.stop(PhoneIssue.interrupted.rawValue) }
                }
                let port = try await server.start()
                guard current == token, !Task.isCancelled else { return }
                try await relay.publish(port, address: identity)
                try Task.checkCancellation()
                guard current == token else { return }
                let link = PhoneGateway(address: identity, files: files, allowActions: actions,
                                        allowTyping: typing && accessible, allowAI: !Preferences.builtInsOnly)
                link.available = { [weak relay] in relay?.serving == true }
                link.onPaired = { [weak self] in
                    guard let self, self.current == token else { return }
                    self.stage = .paired
                    self.clearCode()
                    self.tick()
                }
                link.onActivity = { [weak self] active in
                    guard self?.current == token else { return }
                    self?.receiving = active
                }
                link.onDisconnect = { [weak self] in
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(280))
                        guard let self, self.current == token else { return }
                        self.stop(self.stage == .paired ? "iPhone disconnected." : PhoneIssue.expired.rawValue)
                    }
                }
                gateway = link
                server.handle = { [weak link] request in
                    guard let link else { return .error(403) }
                    return await link.handle(request)
                }
                address = identity.origin
                manualCode = link.code
                qr = Self.makeQR(identity.origin + "/#" + link.pairing)
                stage = .pairing
                tick()
                watch = Task { [weak self] in
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .seconds(1)) } catch { return }
                        guard let self, self.current == token else { return }
                        self.tick()
                    }
                }
            } catch {
                guard current == token else { return }
                stop((error as? PhoneIssue)?.rawValue ?? "Couldn’t start the private phone connection. Check Tailscale and try again.")
            }
        }
    }

    private static var onPower: Bool {
        guard let sources = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let kind = IOPSGetProvidingPowerSourceType(sources)?.takeUnretainedValue() else { return false }
        return kind as String == kIOPSACPowerValue
    }

    private func holdAwake(_ hold: Bool) {
        if hold, assertion == nil {
            assertion = ProcessInfo.processInfo.beginActivity(options: .idleSystemSleepDisabled,
                reason: "Answer requests from the paired iPhone while plugged in")
        } else if !hold, let assertion {
            ProcessInfo.processInfo.endActivity(assertion)
            self.assertion = nil
        }
        if holdingAwake != hold { holdingAwake = hold }
    }

    private func tick() {
        guard let gateway, !gateway.closed else { return }
        guard relay?.serving == true, server?.port != nil else { stop(PhoneIssue.interrupted.rawValue); return }
        guard gateway.active else { stop("The connection expired. Create a fresh code."); return }
        let count = max(0, Int(ContinuousClock.now.duration(to: gateway.deadline).components.seconds))
        let remaining = stage == .pairing ? String(format: "%d:%02d", count / 60, count % 60) :
            String(format: "%d hr %02d min", count / 3600, (count / 60) % 60)
        if expires != remaining { expires = remaining }
        let enabled = gateway.canAct
        if canAct != enabled { canAct = enabled }
        holdAwake(stayAwake && gateway.paired && Self.onPower)
    }

    private func clearCode() {
        manualCode = ""
        qr = nil
        address = ""
    }

    func stop(_ note: String = "") {
        current = UUID()
        setup?.cancel()
        watch?.cancel()
        setup = nil
        watch = nil
        gateway?.onDisconnect = nil
        gateway?.disconnect()
        gateway = nil
        server?.stop()
        server = nil
        relay?.stop()
        relay = nil
        holdAwake(false)
        clearCode()
        receiving = false
        canAct = false
        expires = ""
        stage = .idle
        message = note
    }
}

struct PhonePanel: View {
    @ObservedObject var station: PhoneStation
    private var connected: Bool { station.stage == .paired }

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 14) {
                Image(systemName: connected ? "iphone.radiowaves.left.and.right" : "iphone.gen3")
                    .font(.system(size: 29, weight: .medium)).foregroundStyle(Color.lilac)
                    .frame(width: 54, height: 56).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 5) {
                    Text("IGRIS CONTROL").tracking(1.6).font(.caption.bold()).foregroundStyle(Color.lilac)
                    Text(connected ? "iPhone connected" : "Talk from your iPhone").font(.title.bold())
                }
            }
            Divider()
            switch station.stage {
            case .idle: setup
            case .starting:
                Spacer()
                ProgressView().frame(maxWidth: .infinity)
                Text("Checking Tailscale and preparing a private link…").frame(maxWidth: .infinity)
            case .pairing: pairing
            case .paired: active
            }
            Spacer(minLength: 0)
            HStack {
                if !station.expires.isEmpty {
                    Label(station.expires + " left", systemImage: "clock").monospacedDigit().foregroundStyle(Color.lilac)
                }
                Spacer()
                if station.stage == .idle {
                    Button("Create pairing code") { station.start() }.tint(Color.dive)
                } else {
                    Button(connected ? "Disconnect iPhone" : "Cancel") { station.stop() }
                        .tint(connected ? Color.red : Color.dive)
                }
            }.controlSize(.large).buttonStyle(.borderedProminent)
        }
        .padding(26).frame(width: 484, height: 612, alignment: .topLeading).foregroundStyle(.white)
        .background(LinearGradient(colors: [Color(red: 0.066, green: 0.06, blue: 0.12), Color(red: 0.15, green: 0.10, blue: 0.27)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var setup: some View {
        Text("Connect both devices to Tailscale with the same account. Use Safari on your iPhone over Wi-Fi or cellular. Keep this Mac awake with the lid open.")
            .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            .task {
                while !Task.isCancelled {
                    station.refreshAccess()
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                }
            }
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Allow app and website launches when unlocked", isOn: $station.actions)
            Toggle("Allow typing and reviewed menus when unlocked", isOn: $station.typing)
                .disabled(!station.actions || !station.accessible)
            if !station.accessible && station.actions {
                Button("Allow Accessibility for typing") { station.enableAccess() }
            }
            Toggle("Keep this Mac awake on power while paired", isOn: $station.stayAwake)
        }
        .toggleStyle(.checkbox).frame(maxWidth: .infinity, alignment: .leading)
        .padding(15).background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 13))
        Text("Pair one tab for up to 8 hours. Anyone using that tab can issue requests. Locking your Mac blocks desktop actions. Audio is processed on this Mac.")
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Text("Private HTTPS uses Tailscale Serve. The Mac’s network name may appear in public certificate records. Keep public sharing off.")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        if !station.message.isEmpty {
            Text(station.message).foregroundStyle(Color.lilac).font(.callout.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var pairing: some View {
        Text("Scan with your iPhone camera and open in Safari. Keep this code private. It works once.")
            .font(.body.weight(.medium)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        if let qr = station.qr {
            Image(decorative: qr, scale: 1).resizable().interpolation(.none)
                .frame(width: 198, height: 198).padding(17).background(.white, in: RoundedRectangle(cornerRadius: 14))
                .frame(maxWidth: .infinity).accessibilityLabel("One-time iPhone pairing code")
        }
        VStack(alignment: .leading, spacing: 6) {
            Text("Or enter this address and code in Safari").foregroundStyle(.secondary).font(.callout)
            Text(verbatim: station.address).textSelection(.enabled).font(.system(.callout, design: .monospaced))
                .lineLimit(2).minimumScaleFactor(0.8)
            Text(verbatim: station.manualCode).font(.title2.monospacedDigit().bold()).tracking(3)
        }
    }

    @ViewBuilder private var active: some View {
        Label(station.receiving ? "Processing a request…" : "Ready for your voice", systemImage: "waveform")
            .font(.title3.bold()).foregroundStyle(Color.lilac)
        Text("Tap Talk in Safari and allow the microphone. Your iPhone reads replies aloud. Keep Safari visible while talking.")
            .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        VStack(alignment: .leading, spacing: 14) {
            Label(station.canAct ? "Desktop controls available" : "Questions only", systemImage: station.canAct ? "macwindow" : "lock.fill")
            Label(station.holdingAwake ? "Keeping Mac awake on power" : "Mac can sleep", systemImage: "powerplug")
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
        Text("Closing this window keeps the link active. Right-click the Igris menu bar icon and choose iPhone to return. Disconnect here or in Safari to end access.")
            .foregroundStyle(.secondary).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
    }
}
#endif
