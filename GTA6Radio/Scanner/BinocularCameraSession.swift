import AVFoundation
import CoreImage
import SwiftUI
import UIKit

@MainActor
final class BinocularCameraSession: NSObject, ObservableObject {
    @Published private(set) var isAuthorized = false
    @Published private(set) var isCameraUnavailable = false
    @Published var isTorchOn = false
    @Published var zoomFactor: CGFloat = 1.0

    let captureSession = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let videoQueue = DispatchQueue(label: "com.leonida.viceradio.scanner.video", qos: .userInitiated)
    private var videoDevice: AVCaptureDevice?
    private var isConfigured = false
    private var captureContinuation: CheckedContinuation<UIImage?, Never>?

    @Published private(set) var currentCGImageOrientation: CGImagePropertyOrientation = .right

    var isLiveDetectionEnabled = true
    var onLivePixelBuffer: ((CVPixelBuffer, CGImagePropertyOrientation) -> Void)?
    private var lastFrameDispatchedAt: CFTimeInterval = 0
    private var latestPixelBuffer: CVPixelBuffer?
    private nonisolated static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    func startIfAuthorized() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            isAuthorized = true
            configureAndRun()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isAuthorized = granted
                    if granted {
                        self.configureAndRun()
                    } else {
                        self.isCameraUnavailable = true
                    }
                }
            }
        default:
            isAuthorized = false
            isCameraUnavailable = true
        }
    }

    func stop() {
        setTorch(false)
        let session = captureSession
        DispatchQueue.global(qos: .userInitiated).async {
            if session.isRunning {
                session.stopRunning()
            }
        }
    }

    func toggleTorch() {
        setTorch(!isTorchOn)
    }

    func setTorch(_ on: Bool) {
        guard let dev = videoDevice, dev.hasTorch else {
            isTorchOn = false
            return
        }
        try? dev.lockForConfiguration()
        if on {
            try? dev.setTorchModeOn(level: 0.85)
        } else {
            dev.torchMode = .off
        }
        dev.unlockForConfiguration()
        isTorchOn = on
    }

    func setZoom(_ factor: CGFloat) {
        guard let dev = videoDevice else { return }
        let clamped = min(max(1.0, factor), min(5.0, dev.activeFormat.videoMaxZoomFactor))
        try? dev.lockForConfiguration()
        dev.videoZoomFactor = clamped
        dev.unlockForConfiguration()
        zoomFactor = clamped
    }

    func updateInterfaceOrientation(_ orientation: UIInterfaceOrientation) {
        let angle: CGFloat
        let cgOrient: CGImagePropertyOrientation
        switch orientation {
        case .landscapeRight:
            angle = 0
            cgOrient = .up
        case .landscapeLeft:
            angle = 180
            cgOrient = .down
        case .portraitUpsideDown:
            angle = 270
            cgOrient = .left
        default:
            angle = 90
            cgOrient = .right
        }
        currentCGImageOrientation = cgOrient
        if let photoConn = photoOutput.connection(with: .video),
           photoConn.isVideoRotationAngleSupported(angle) {
            photoConn.videoRotationAngle = angle
        }
    }

    /// Grabs the latest live preview buffer off the main actor as an upright UIImage or falls back to still capture.
    func snapshotOrCaptureStill() async -> UIImage? {
        if let buf = latestPixelBuffer {
            let orient = currentCGImageOrientation
            let image: UIImage? = await Task.detached(priority: .userInitiated) {
                let ci = CIImage(cvPixelBuffer: buf).oriented(orient)
                if let cg = Self.sharedCIContext.createCGImage(ci, from: ci.extent) {
                    return UIImage(cgImage: cg)
                }
                return nil
            }.value
            if let image {
                return image
            }
        }
        return await captureStillPhoto()
    }

    func captureStillPhoto() async -> UIImage? {
        guard isAuthorized, !isCameraUnavailable, captureSession.isRunning else {
            return nil
        }
        return await withCheckedContinuation { continuation in
            self.captureContinuation = continuation
            let settings = AVCapturePhotoSettings()
            photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    private func configureAndRun() {
        guard !isConfigured else {
            let session = captureSession
            DispatchQueue.global(qos: .userInitiated).async {
                if !session.isRunning {
                    session.startRunning()
                }
            }
            return
        }

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            isCameraUnavailable = true
            return
        }
        videoDevice = device

        captureSession.automaticallyConfiguresApplicationAudioSession = false
        captureSession.beginConfiguration()
        captureSession.sessionPreset = .hd1280x720
        if let input = try? AVCaptureDeviceInput(device: device),
           captureSession.canAddInput(input) {
            captureSession.addInput(input)
        } else {
            captureSession.commitConfiguration()
            isCameraUnavailable = true
            return
        }
        if captureSession.canAddOutput(photoOutput) {
            captureSession.addOutput(photoOutput)
        }
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
        if captureSession.canAddOutput(videoOutput) {
            captureSession.addOutput(videoOutput)
        }
        captureSession.commitConfiguration()
        isConfigured = true

        let session = captureSession
        DispatchQueue.global(qos: .userInitiated).async {
            session.startRunning()
        }
    }
}

extension BinocularCameraSession: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let now = CACurrentMediaTime()
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.latestPixelBuffer = pixelBuffer
            guard self.isLiveDetectionEnabled,
                  now - self.lastFrameDispatchedAt >= 0.22 else {
                return
            }
            self.lastFrameDispatchedAt = now
            self.onLivePixelBuffer?(pixelBuffer, self.currentCGImageOrientation)
        }
    }
}

extension BinocularCameraSession: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        let image: UIImage? = {
            guard error == nil, let data = photo.fileDataRepresentation() else { return nil }
            return UIImage(data: data)
        }()
        Task { @MainActor [weak self] in
            self?.captureContinuation?.resume(returning: image)
            self?.captureContinuation = nil
        }
    }
}

struct CameraPreviewRepresentable: UIViewRepresentable {
    let session: AVCaptureSession
    var onOrientationChange: ((UIInterfaceOrientation) -> Void)?

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        view.onOrientationChange = onOrientationChange
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        uiView.previewLayer.session = session
        uiView.onOrientationChange = onOrientationChange
        uiView.syncVideoOrientation()
    }

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        var onOrientationChange: ((UIInterfaceOrientation) -> Void)?
        private var lastAppliedOrientation: UIInterfaceOrientation = .unknown

        override func layoutSubviews() {
            super.layoutSubviews()
            syncVideoOrientation()
        }

        func syncVideoOrientation() {
            guard let interfaceOrientation = window?.windowScene?.interfaceOrientation,
                  interfaceOrientation != .unknown else { return }
            let angle: CGFloat = switch interfaceOrientation {
            case .landscapeRight: 0
            case .landscapeLeft: 180
            case .portraitUpsideDown: 270
            default: 90
            }
            if let conn = previewLayer.connection,
               conn.isVideoRotationAngleSupported(angle),
               conn.videoRotationAngle != angle {
                conn.videoRotationAngle = angle
            }
            if lastAppliedOrientation != interfaceOrientation {
                lastAppliedOrientation = interfaceOrientation
                onOrientationChange?(interfaceOrientation)
            }
        }
    }
}
