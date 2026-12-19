import AppKit
@preconcurrency import ScreenCaptureKit
import Vision

struct Snapshot: Sendable {
    let image: CGImage
    let document: Document
    let isSample: Bool
    let target: WindowTarget?

    static func recognize(_ image: CGImage, sample: Bool = false, target: WindowTarget? = nil) async throws -> Snapshot {
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        try Task.checkCancellation()
        let lines = (request.results ?? []).compactMap { observation -> Line? in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            return Line(text: text, box: observation.boundingBox)
        }
        let document = Document(lines: lines)
        guard !document.lines.isEmpty else { throw CaptureError.noText }
        return Snapshot(image: image, document: document, isSample: sample, target: sample ? nil : target)
    }
}

enum CaptureError: Error { case wrongTarget, unavailable, noText }

/// Exactly one selection, one image, and no SCStream. The OS owns the picker.
/// A new observer per request prevents a late callback from completing a later request.
@MainActor
final class WindowPicker: NSObject, SCContentSharingPickerObserver {
    private var waiter: CheckedContinuation<Void, Error>?
    private var selection: SCContentFilter?
    private var attached = false
    private(set) var target: WindowTarget?

    static let excluded = [
        "com.apple.Passwords", "com.apple.keychainaccess", "com.1password.1password",
        "com.agilebits.onepassword7", "com.bitwarden.desktop", "com.apple.Terminal"
    ]

    static func configuration() -> SCContentSharingPickerConfiguration {
        var options = SCContentSharingPickerConfiguration()
        options.allowedPickerModes = [.singleWindow]
        options.allowsChangingSelectedContent = false
        options.excludedBundleIDs = excluded + [Bundle.main.bundleIdentifier].compactMap { $0 }
        return options
    }

    func capture() async throws -> CGImage {
        try Task.checkCancellation()
        let picker = SCContentSharingPicker.shared
        picker.defaultConfiguration = Self.configuration()
        picker.maximumStreamCount = 1
        picker.add(self)
        attached = true
        picker.isActive = true
        defer { detach() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waiter = continuation
                picker.present(using: .window)
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancel() }
        }
        try Task.checkCancellation()
        guard let filter = selection, filter.style == .window,
              let size = Geometry.frameSize(filter.contentRect.size, scale: Double(filter.pointPixelScale))
        else { throw CaptureError.wrongTarget }
        if #available(macOS 15.2, *) {
            guard filter.includedWindows.count == 1,
                  let window = filter.includedWindows.first,
                  let owner = window.owningApplication,
                  !Self.configuration().excludedBundleIDs.contains(owner.bundleIdentifier)
            else { throw CaptureError.wrongTarget }
            if abs(window.frame.width - filter.contentRect.width) < 1,
               abs(window.frame.height - filter.contentRect.height) < 1 {
                target = WindowTarget(id: window.windowID, owner: owner.processID,
                                      frame: window.frame, captured: .now)
            }
        }
        let cfg = SCStreamConfiguration()
        cfg.width = size.width
        cfg.height = size.height
        cfg.showsCursor = false
        cfg.capturesAudio = false
        cfg.ignoreShadowsSingleWindow = true
        if #available(macOS 14.2, *) { cfg.includeChildWindows = false }
        if #available(macOS 15.0, *) { cfg.captureMicrophone = false }
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
        try Task.checkCancellation()
        return image
    }

    func cancel() {
        finish(.failure(CancellationError()))
        detach()
    }

    private func detach() {
        guard attached else { return }
        attached = false
        selection = nil
        let picker = SCContentSharingPicker.shared
        picker.remove(self)
        picker.isActive = false
    }

    private func finish(_ result: Result<SCContentFilter, Error>) {
        let pending = waiter
        waiter = nil
        switch result {
        case .success(let filter):
            guard pending != nil else { return }
            selection = filter
            pending?.resume()
        case .failure(let error):
            pending?.resume(throwing: error)
        }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker,
                                         didCancelFor stream: SCStream?) {
        Task { @MainActor [weak self] in self?.cancel() }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker,
                                         didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        guard stream == nil else { return }
        Task { @MainActor [weak self] in self?.finish(.success(filter)) }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        Task { @MainActor [weak self] in self?.finish(.failure(CaptureError.unavailable)) }
    }
}
