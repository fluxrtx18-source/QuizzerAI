@preconcurrency import AVFoundation
import SwiftUI
import os

// MARK: - SwiftUI wrapper

struct CameraPreviewView: UIViewRepresentable {
    @Binding var torchOn: Bool
    /// When `false`, the capture session is paused (no frames, no battery drain).
    /// Toggle this from `onAppear`/`onDisappear` to manage the camera lifecycle
    /// when the parent view enters or leaves the screen (e.g. tab switches).
    var isActive: Bool = true

    func makeUIView(context: Context) -> CameraLiveView {
        let view = CameraLiveView()
        if isActive { view.start() }
        return view
    }

    func updateUIView(_ uiView: CameraLiveView, context: Context) {
        uiView.setTorch(on: torchOn)
        if isActive {
            uiView.resume()
        } else {
            uiView.pause()
        }
    }
}

// MARK: - Session manager (nonisolated, Sendable)

/// Owns AVCaptureSession and all camera configuration.
/// Lives entirely off the main actor so it can be captured in @Sendable closures
/// and accessed from nonisolated deinit.
/// @unchecked Sendable: all mutations happen on the background serial queue we
/// create in CameraLiveView.start().
private final class CameraSession: @unchecked Sendable {
    let session = AVCaptureSession()
    /// Serial queue that serialises every AVCaptureSession mutation —
    /// prevents startRunning from racing with beginConfiguration/commitConfiguration.
    let queue = DispatchQueue(label: "com.quizzerai.camera-session", qos: .userInitiated)
    private var activeDevice: AVCaptureDevice?
    private var isConfigured = false
    /// Set to `true` when the caller wants the session active. The interruption
    /// observer checks this before auto-resuming.
    private(set) var wantsRunning = false

    func configure() {
        dispatchPrecondition(condition: .onQueue(queue))
        session.beginConfiguration()
        // `.high` (1920×1080) instead of `.photo` (12 MP full sensor):
        // This session is a viewfinder only — no AVCapturePhotoOutput is ever
        // attached, so `.photo` provides zero quality benefit while forcing the
        // ISP to process full-sensor frames, increasing CPU/GPU and battery load.
        // Actual photo capture happens via VNDocumentCameraViewController (a
        // separate system-managed session at its own optimal resolution).
        // `.high` comfortably covers the screen's logical resolution on all
        // supported devices and halves the per-frame processing cost.
        session.sessionPreset = .high

        // Best back camera: virtual multi-lens devices first (OS handles lens-switching),
        // then wide-angle as universal fallback.
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [
                .builtInTripleCamera,       // iPhone 15 Pro / 14 Pro / 13 Pro
                .builtInDualWideCamera,     // iPhone 12 +
                .builtInDualCamera,         // older dual-lens iPhones
                .builtInWideAngleCamera     // all other iPhones / iPads
            ],
            mediaType: .video,
            position: .back
        )

        guard let camera = discovery.devices.first else {
            AppLog.camera.warning("configure: no back camera device found")
            session.commitConfiguration()
            return
        }

        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: camera)
        } catch {
            // Camera in use by another process, or entitlement missing.
            // Log instead of silently returning so this shows up in Console.app.
            let desc: String = error.localizedDescription
            AppLog.camera.warning("configure: AVCaptureDeviceInput failed — \(desc, privacy: .public)")
            session.commitConfiguration()
            return
        }

        activeDevice = camera
        session.addInput(input)

        // Continuous AF + AE + AWB — critical for sharp, well-exposed text
        do {
            try camera.lockForConfiguration()
            if camera.isFocusModeSupported(.continuousAutoFocus) {
                camera.focusMode = .continuousAutoFocus
            }
            if camera.isExposureModeSupported(.continuousAutoExposure) {
                camera.exposureMode = .continuousAutoExposure
            }
            if camera.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                camera.whiteBalanceMode = .continuousAutoWhiteBalance
            }
            camera.unlockForConfiguration()
        } catch {
            let desc: String = error.localizedDescription
            AppLog.camera.warning("lockForConfiguration failed: \(desc, privacy: .public)")
        }

        session.commitConfiguration()
    }

    func startRunning() {
        dispatchPrecondition(condition: .onQueue(queue))
        wantsRunning = true
        guard !isConfigured else {
            resumeRunning()
            return
        }
        configure()
        session.startRunning()
        // Set AFTER startRunning so a failed start doesn't permanently lock out
        // retries via the isConfigured guard at the top of this method.
        isConfigured = true
    }

    func stopRunning() {
        dispatchPrecondition(condition: .onQueue(queue))
        wantsRunning = false
        session.stopRunning()
    }

    func pauseRunning() {
        dispatchPrecondition(condition: .onQueue(queue))
        wantsRunning = false
        guard session.isRunning else { return }
        session.stopRunning()
    }

    func resumeRunning() {
        dispatchPrecondition(condition: .onQueue(queue))
        wantsRunning = true
        guard isConfigured, !session.isRunning else { return }
        session.startRunning()
    }

    /// Retry resume after a short delay — used when the camera was interrupted
    /// by another capture client (e.g. VNDocumentCameraViewController) and the
    /// XPC connection needs a moment to reset.
    func resumeWithRetry(attempts: Int = 3, delay: TimeInterval = 0.4) {
        dispatchPrecondition(condition: .onQueue(queue))
        wantsRunning = true
        guard isConfigured else { return }
        scheduleResume(attempts: attempts, delay: delay)
    }

    /// Recursive retry helper. Promoted to a method so Swift 6 strict concurrency
    /// can verify Sendable conformance without a non-Sendable local function capture.
    private func scheduleResume(attempts: Int, delay: TimeInterval) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard wantsRunning, !session.isRunning else { return }
        session.startRunning()
        guard !session.isRunning, attempts > 1 else { return }
        queue.asyncAfter(deadline: .now() + delay) { [self] in
            self.scheduleResume(attempts: attempts - 1, delay: delay)
        }
    }

    func setTorch(on: Bool) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let device = activeDevice, device.hasTorch, device.isTorchAvailable else { return }
        do {
            try device.lockForConfiguration()
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
        } catch {
            let desc: String = error.localizedDescription
            AppLog.camera.warning("lockForConfiguration failed: \(desc, privacy: .public)")
        }
    }
}

// MARK: - UIView backed by AVCaptureVideoPreviewLayer

/// Override `layerClass` so the view's own CALayer is the preview layer —
/// no sublayer management, no frame-sync work.
final class CameraLiveView: UIView {

    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    private var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer    // safe: layerClass guarantees this
    }

    // CameraSession is @unchecked Sendable — safe to capture in closures and deinit
    private let cameraSession = CameraSession()

    /// Retains the opaque observer tokens returned by the block-based
    /// `NotificationCenter.addObserver(forName:queue:using:)` API.
    ///
    /// The block-based API does NOT register `self` as an observer — it returns an
    /// opaque `NSObjectProtocol` token that must be stored and passed back to
    /// `removeObserver(_:)` on cleanup. `removeObserver(self)` in deinit has no
    /// effect for block-based observers and silently leaks the notification blocks.
    private var interruptionObservers: [NSObjectProtocol] = []

    func start() {
        previewLayer.videoGravity = .resizeAspectFill

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            activateSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                // requestAccess delivers on an arbitrary thread — must touch UIKit on main.
                DispatchQueue.main.async {
                    if granted { self?.activateSession() }
                    else       { self?.showPermissionDenied() }
                }
            }
        default:
            showPermissionDenied()
        }
    }

    private func activateSession() {
        // Attach session on main thread before startRunning so the preview layer
        // begins rendering as soon as the first frame arrives.
        previewLayer.session = cameraSession.session
        registerInterruptionObservers()
        let cs = cameraSession
        cs.queue.async {
            cs.startRunning()
        }
    }

    // MARK: - Interruption observers

    /// Watches for the camera being taken over by another client (e.g.
    /// VNDocumentCameraViewController) and auto-resumes when it's released.
    ///
    /// Tokens are stored in `interruptionObservers` and removed in `deinit`.
    private func registerInterruptionObservers() {
        let session = cameraSession.session

        let t1 = NotificationCenter.default.addObserver(
            forName: AVCaptureSession.wasInterruptedNotification,
            object: session,
            queue: .main
        ) { notification in
            let reason = (notification.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int)
                .flatMap(AVCaptureSession.InterruptionReason.init(rawValue:))
            let reasonDesc: String = String(describing: reason)
            AppLog.camera.info("Camera interrupted: \(reasonDesc, privacy: .public)")
        }

        let t2 = NotificationCenter.default.addObserver(
            forName: AVCaptureSession.interruptionEndedNotification,
            object: session,
            queue: .main
        ) { [weak self] _ in
            AppLog.camera.info("Camera interruption ended — resuming")
            guard let self else { return }
            // `queue: .main` in addObserver guarantees this closure runs on the
            // main thread. NotificationCenter observer closures are @Sendable in
            // Swift 6, so the compiler cannot statically verify main-actor isolation.
            // MainActor.assumeIsolated bridges the @Sendable closure into Swift's
            // MainActor isolation context — it asserts (at runtime) that the calling
            // thread is the main actor's executor, satisfying the static isolation
            // check without a Task hop. This replaces the previous direct access that
            // produced "Main actor-isolated property cannot be referenced from a
            // Sendable closure" in Xcode 26 / Swift 6.3.
            MainActor.assumeIsolated {
                let torchState = self.lastTorchState
                let cs = self.cameraSession
                cs.queue.async {
                    guard cs.wantsRunning else { return }
                    cs.resumeWithRetry()
                    // Restore torch after resume — the interrupting capture client (e.g.
                    // VNDocumentCameraViewController) takes exclusive torch control and
                    // always leaves it off on release, regardless of the prior state.
                    cs.setTorch(on: torchState)
                }
            }
        }

        interruptionObservers = [t1, t2]
    }

    private func showPermissionDenied() {
        backgroundColor = .black
        let label = UILabel()
        label.text = "Camera access is required to scan pages.\n\nGo to Settings → QuizzerAI → Camera."
        label.numberOfLines = 0
        label.textAlignment = .center
        label.font = .systemFont(ofSize: 15, weight: .medium)
        label.textColor = UIColor(white: 0.8, alpha: 1)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 32),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -32)
        ])
    }

    func pause() {
        let cs = cameraSession
        cs.queue.async {
            cs.pauseRunning()
        }
    }

    func resume() {
        // Re-check authorization before resuming — the user may have revoked camera
        // access in Settings while the app was backgrounded. `authorizationStatus` is
        // thread-safe; checking it here (main thread) avoids the session silently
        // failing to start with no user-visible feedback.
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            // showPermissionDenied modifies UIKit views — must run on main thread.
            // resume() is called from updateUIView (main thread), but guard against
            // future call sites by dispatching explicitly.
            DispatchQueue.main.async { [weak self] in self?.showPermissionDenied() }
            return
        }
        let cs = cameraSession
        cs.queue.async {
            // Simple resume for tab-switch: the session was only paused, not
            // interrupted by another client. resumeWithRetry() (3 × 0.4 s retries)
            // is reserved for the interruptionEndedNotification handler where the
            // OS may not have fully released the camera device yet.
            cs.resumeRunning()
        }
    }

    /// Last torch state requested by the parent via `CameraPreviewView.updateUIView`.
    /// Persisted on the main thread so the interruption-ended handler can restore it
    /// after the OS releases the camera back from VNDocumentCameraViewController (or
    /// any other exclusive capture client). Without this, the torch stays off even
    /// if the user had it on before the scanner sheet was presented.
    private var lastTorchState: Bool = false

    func setTorch(on: Bool) {
        lastTorchState = on      // main thread — safe; read again on .main observer
        let cs = cameraSession
        cs.queue.async {
            cs.setTorch(on: on)
        }
    }

    deinit {
        // Remove block-based observer tokens (NOT removeObserver(self) — self was
        // never registered; the block API returns opaque tokens that must be passed
        // back to removeObserver(_:) explicitly or the blocks are never unregistered).
        interruptionObservers.forEach { NotificationCenter.default.removeObserver($0) }
        // deinit is nonisolated in Swift 6 — only Sendable captures are allowed.
        // CameraSession is @unchecked Sendable, so this is safe.
        let cs = cameraSession
        cs.queue.async {
            cs.stopRunning()
        }
    }
}
