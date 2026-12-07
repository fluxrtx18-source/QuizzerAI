@preconcurrency import AVFoundation
@preconcurrency import Vision
import SwiftUI
import os

// MARK: - Detected Document Quad

/// Normalized (0…1) top-left-origin quadrilateral representing a detected page
/// in the camera viewfinder's coordinate space.
struct DocumentQuad: Equatable, Sendable {
    let topLeft: CGPoint
    let topRight: CGPoint
    let bottomRight: CGPoint
    let bottomLeft: CGPoint

    /// Converts normalized points into a SwiftUI `Path` sized to `size`.
    func path(in size: CGSize) -> Path {
        Path { p in
            p.move(to: CGPoint(x: topLeft.x * size.width, y: topLeft.y * size.height))
            p.addLine(to: CGPoint(x: topRight.x * size.width, y: topRight.y * size.height))
            p.addLine(to: CGPoint(x: bottomRight.x * size.width, y: bottomRight.y * size.height))
            p.addLine(to: CGPoint(x: bottomLeft.x * size.width, y: bottomLeft.y * size.height))
            p.closeSubpath()
        }
    }
}

// MARK: - SwiftUI wrapper

struct CameraPreviewView: UIViewRepresentable {
    @Binding var torchOn: Bool
    /// When `false`, the capture session is paused (no frames, no battery drain).
    var isActive: Bool = true
    /// Called on the main actor whenever camera authorization status resolves or changes.
    var onAuthorizationChanged: (@MainActor (AVAuthorizationStatus) -> Void)? = nil
    /// Called on the main actor (~6–8 Hz) with the live detected document quad, or `nil` when none.
    var onDocumentDetected: (@MainActor (DocumentQuad?) -> Void)? = nil

    func makeUIView(context: Context) -> CameraLiveView {
        let view = CameraLiveView()
        view.onAuthorizationChanged = onAuthorizationChanged
        view.onDocumentDetected = onDocumentDetected
        if isActive { view.start() }
        return view
    }

    func updateUIView(_ uiView: CameraLiveView, context: Context) {
        uiView.onAuthorizationChanged = onAuthorizationChanged
        uiView.onDocumentDetected = onDocumentDetected
        uiView.setTorch(on: torchOn)
        if isActive {
            uiView.resume()
        } else {
            uiView.pause()
        }
    }
}

// MARK: - Session manager (nonisolated, Sendable)

/// Owns AVCaptureSession, video data output, and throttled Vision rectangle detection.
/// Lives entirely off the main actor; mutations are serialized on `queue`, and
/// frame analysis runs on `visionQueue`.
private final class CameraSession: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    let queue = DispatchQueue(label: "com.quizzerai.camera-session", qos: .userInitiated)
    private let visionQueue = DispatchQueue(label: "com.quizzerai.camera-vision", qos: .utility)
    private var activeDevice: AVCaptureDevice?
    private var isConfigured = false
    private(set) var wantsRunning = false

    /// Throttles Vision requests to ~7 Hz so viewfinder battery/thermal cost stays minimal.
    private var lastAnalysisTime: CFTimeInterval = 0
    private let minAnalysisInterval: CFTimeInterval = 0.14
    private var consecutiveMisses = 0

    /// Delivers normalized Vision-space (bottom-left origin) quad corners off-main.
    /// `CameraLiveView` converts them through `previewLayer` on the main thread.
    var onRawQuadDetected: (@Sendable (DocumentQuad?) -> Void)?

    func configure() {
        dispatchPrecondition(condition: .onQueue(queue))
        session.beginConfiguration()
        session.sessionPreset = .high

        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [
                .builtInTripleCamera,
                .builtInDualWideCamera,
                .builtInDualCamera,
                .builtInWideAngleCamera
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
            let desc: String = error.localizedDescription
            AppLog.camera.warning("configure: AVCaptureDeviceInput failed — \(desc, privacy: .public)")
            session.commitConfiguration()
            return
        }

        activeDevice = camera
        if session.canAddInput(input) {
            session.addInput(input)
        }

        // Attach lightweight video output for live document edge detection.
        let videoOutput = AVCaptureVideoDataOutput()
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ]
        videoOutput.setSampleBufferDelegate(self, queue: visionQueue)
        if session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
        }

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

    func resumeWithRetry(attempts: Int = 3, delay: TimeInterval = 0.4) {
        dispatchPrecondition(condition: .onQueue(queue))
        wantsRunning = true
        guard isConfigured else { return }
        scheduleResume(attempts: attempts, delay: delay)
    }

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

    // MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let now = CACurrentMediaTime()
        guard now - lastAnalysisTime >= minAnalysisInterval else { return }
        lastAnalysisTime = now

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let request = VNDetectRectanglesRequest()
        request.maximumObservations = 1
        request.minimumConfidence = 0.65
        request.minimumSize = 0.25
        request.minimumAspectRatio = 0.4
        request.maximumAspectRatio = 1.0
        request.quadratureTolerance = 25

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .right, options: [:])
        do {
            try handler.perform([request])
            if let rect = request.results?.first {
                consecutiveMisses = 0
                // Vision returns normalized bottom-left origin points (already oriented for portrait).
                // Flip Y to standard top-left normalized space for SwiftUI.
                let quad = DocumentQuad(
                    topLeft: CGPoint(x: rect.topLeft.x, y: 1 - rect.topLeft.y),
                    topRight: CGPoint(x: rect.topRight.x, y: 1 - rect.topRight.y),
                    bottomRight: CGPoint(x: rect.bottomRight.x, y: 1 - rect.bottomRight.y),
                    bottomLeft: CGPoint(x: rect.bottomLeft.x, y: 1 - rect.bottomLeft.y)
                )
                onRawQuadDetected?(quad)
            } else {
                // Hold the last quad briefly (3 frames ≈ 0.4 s) to prevent flicker.
                consecutiveMisses += 1
                if consecutiveMisses >= 3 {
                    onRawQuadDetected?(nil)
                }
            }
        } catch {
            // Non-fatal: skip frame silently.
        }
    }
}

// MARK: - UIView backed by AVCaptureVideoPreviewLayer

final class CameraLiveView: UIView {

    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    private var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }

    private let cameraSession = CameraSession()
    private var interruptionObservers: [NSObjectProtocol] = []
    private var lastTorchState: Bool = false

    var onAuthorizationChanged: (@MainActor (AVAuthorizationStatus) -> Void)?
    var onDocumentDetected: (@MainActor (DocumentQuad?) -> Void)?

    func start() {
        backgroundColor = .black
        previewLayer.videoGravity = .resizeAspectFill

        cameraSession.onRawQuadDetected = { [weak self] quad in
            Task { @MainActor [weak self] in
                self?.onDocumentDetected?(quad)
            }
        }

        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            onAuthorizationChanged?(.authorized)
            activateSession()
        case .notDetermined:
            onAuthorizationChanged?(.notDetermined)
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    let updated: AVAuthorizationStatus = granted ? .authorized : .denied
                    self.onAuthorizationChanged?(updated)
                    if granted { self.activateSession() }
                }
            }
        default:
            onAuthorizationChanged?(status)
        }
    }

    private func activateSession() {
        previewLayer.session = cameraSession.session
        registerInterruptionObservers()
        let cs = cameraSession
        cs.queue.async {
            cs.startRunning()
        }
    }

    // MARK: - Interruption observers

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
            MainActor.assumeIsolated {
                let torchState = self.lastTorchState
                let cs = self.cameraSession
                cs.queue.async {
                    guard cs.wantsRunning else { return }
                    cs.resumeWithRetry()
                    cs.setTorch(on: torchState)
                }
            }
        }

        interruptionObservers = [t1, t2]
    }

    func pause() {
        onDocumentDetected?(nil)
        let cs = cameraSession
        cs.queue.async {
            cs.pauseRunning()
        }
    }

    func resume() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        guard status == .authorized else {
            DispatchQueue.main.async { [weak self] in
                self?.onAuthorizationChanged?(status)
            }
            return
        }
        let cs = cameraSession
        cs.queue.async {
            cs.resumeRunning()
        }
    }

    func setTorch(on: Bool) {
        lastTorchState = on
        let cs = cameraSession
        cs.queue.async {
            cs.setTorch(on: on)
        }
    }

    deinit {
        interruptionObservers.forEach { NotificationCenter.default.removeObserver($0) }
        let cs = cameraSession
        cs.queue.async {
            cs.stopRunning()
        }
    }
}
