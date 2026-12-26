import AVFoundation
import CoreImage
import CoreVideo
import Foundation
import Combine
import Vision

/// Delegate protocol for receiving raw camera frames and timestamps.
public protocol CameraDelegate: AnyObject {
    func cameraDidCapture(pixelBuffer: CVPixelBuffer, timestamp: CMTime)
}

/// Manages AVFoundation camera capture session with zero frame conversion overhead,
/// live frame publishing for SwiftUI preview, and robust auto-exposure warmup handling.
public final class CameraController: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, ObservableObject, @unchecked Sendable {

    // MARK: - Published State for SwiftUI

    @Published public var isRunning: Bool = false
    @Published public var isSessionReady: Bool = false
    @Published public var errorMessage: String?
    @Published public var activeDeviceName: String = "None"

    /// Current live frame for SwiftUI rendering.
    @Published public var currentFrame: CGImage?

    /// Real-time face tracking on preview feed.
    @Published public var detectedFaceRect: CGRect?
    @Published public var detectedFaceCount: Int = 0

    /// Real-time attention and gaze status.
    @Published public var isAttentionActive: Bool = false
    @Published public var livenessStatusText: String = "Align Face"

    // MARK: - Callbacks & Delegate

    public weak var delegate: CameraDelegate?
    public var onFrame: ((CVPixelBuffer) -> Void)?

    // MARK: - Internal State

    private var captureSession: AVCaptureSession?
    private let sessionQueue = DispatchQueue(label: "com.visionsight.camera", qos: .userInitiated)
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private var latestBuffer: CVPixelBuffer?
    private let bufferLock = NSLock()

    private func getSnapshot() -> (count: Int, buffer: CVPixelBuffer?) {
        bufferLock.lock()
        defer { bufferLock.unlock() }
        return (frameCount, latestBuffer)
    }

    private var frameCount: Int = 0
    private var lastPreviewTime: TimeInterval = 0
    private var isAnalyzingFace: Bool = false
    private var previewEnabled: Bool = true
    private let faceDetectionQueue = DispatchQueue(label: "com.visionsight.preview.face", qos: .utility)

    public override init() {
        super.init()
    }

    // MARK: - Device Enumeration

    /// Check if camera permission has been granted.
    public static var isAuthorized: Bool {
        AVCaptureDevice.authorizationStatus(for: .video) == .authorized
    }

    /// Request camera permission from macOS.
    public static func requestPermission() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .video)
    }

    /// List all available video capture devices on the system.
    public static func availableDevices() -> [AVCaptureDevice] {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video,
            position: .unspecified
        )
        return discovery.devices
    }

    /// Resolve preferred camera device by index or system default.
    public static func preferredDevice(cameraIndex: Int = 0) -> AVCaptureDevice? {
        // Fast path for default built-in MacBook webcam: avoids slow Continuity Camera wireless discovery.
        if cameraIndex == 0,
           let builtInFront = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) {
            return builtInFront
        }

        let devices = availableDevices()
        if cameraIndex >= 0 && cameraIndex < devices.count {
            return devices[cameraIndex]
        }
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
            ?? AVCaptureDevice.default(for: .video)
    }

    // MARK: - Session Control

    /// Start camera capture asynchronously.
    /// Pass `enablePreview: false` for headless background scans to avoid CGImage conversion and preview Vision work.
    public func start(cameraIndex: Int = 0, width: Int = 640, height: Int = 480, enablePreview: Bool = true) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard self.captureSession == nil || !(self.captureSession?.isRunning ?? false) else { return }

            self.frameCount = 0
            self.previewEnabled = enablePreview
            DispatchQueue.main.async {
                self.isSessionReady = false
            }

            let session = AVCaptureSession()
            session.beginConfiguration()
            session.sessionPreset = (width >= 1280) ? .hd1280x720 : .medium

            guard let selectedDevice = Self.preferredDevice(cameraIndex: cameraIndex) else {
                DispatchQueue.main.async {
                    self.errorMessage = "No camera device available."
                    self.isRunning = false
                    self.activeDeviceName = "None"
                }
                session.commitConfiguration()
                return
            }

            do {
                if (try? selectedDevice.lockForConfiguration()) != nil {
                    if selectedDevice.isExposureModeSupported(.continuousAutoExposure) {
                        selectedDevice.exposureMode = .continuousAutoExposure
                    }
                    if selectedDevice.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                        selectedDevice.whiteBalanceMode = .continuousAutoWhiteBalance
                    }
                    selectedDevice.unlockForConfiguration()
                }

                let input = try AVCaptureDeviceInput(device: selectedDevice)
                if session.canAddInput(input) {
                    session.addInput(input)
                }

                let output = AVCaptureVideoDataOutput()
                output.alwaysDiscardsLateVideoFrames = true
                output.videoSettings = [
                    kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
                ]
                output.setSampleBufferDelegate(self, queue: self.sessionQueue)

                if session.canAddOutput(output) {
                    session.addOutput(output)
                }

                session.commitConfiguration()
                session.startRunning()

                self.captureSession = session
                DispatchQueue.main.async {
                    self.isRunning = true
                    self.errorMessage = nil
                    self.activeDeviceName = selectedDevice.localizedName
                }
            } catch {
                DispatchQueue.main.async {
                    self.errorMessage = "Failed to open camera: \(error.localizedDescription)"
                    self.isRunning = false
                    self.activeDeviceName = "None"
                }
                session.commitConfiguration()
            }
        }
    }

    /// Stop camera capture and release hardware resources.
    public func stop() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if let session = self.captureSession, session.isRunning {
                session.stopRunning()
            }
            self.captureSession = nil

            self.bufferLock.lock()
            self.latestBuffer = nil
            self.bufferLock.unlock()

            DispatchQueue.main.async {
                self.isRunning = false
                self.isSessionReady = false
                self.currentFrame = nil
                self.detectedFaceRect = nil
                self.detectedFaceCount = 0
            }
        }
    }

    // MARK: - Frame Capture

    /// Capture the active pixel buffer immediately from the running live session.
    /// Returns `nil` if session is not ready or has not produced a frame yet.
    public func captureActiveBuffer() -> CVPixelBuffer? {
        getSnapshot().buffer
    }

    /// Returns the latest pixel buffer only if a newer frame than `lastFrameIndex` has arrived.
    public func captureNewBuffer(after lastFrameIndex: Int) -> (frameIndex: Int, buffer: CVPixelBuffer)? {
        let snap = getSnapshot()
        guard snap.count > lastFrameIndex, let buf = snap.buffer else { return nil }
        return (snap.count, buf)
    }

    /// Capture multiple distinct frames across ~250ms for robust multi-sample enrollment.
    public func captureBurstBuffers(
        cameraIndex: Int = 0,
        count: Int = 3,
        warmupFrames: Int = 10,
        timeoutSeconds: Double = 6.0
    ) async -> [CVPixelBuffer] {
        let wasRunning = isRunning
        if !wasRunning {
            start(cameraIndex: cameraIndex, enablePreview: false)
        }

        let startTime = Date()
        var samples: [CVPixelBuffer] = []
        var lastCount = -1

        while samples.count < count && Date().timeIntervalSince(startTime) < timeoutSeconds {
            let snapshot = getSnapshot()
            let minFrames = wasRunning ? 1 : warmupFrames
            if snapshot.count >= minFrames,
               snapshot.count != lastCount,
               let buffer = snapshot.buffer {
                samples.append(buffer)
                lastCount = snapshot.count
                if samples.count < count {
                    try? await Task.sleep(nanoseconds: 80_000_000) // 80ms spacing between burst frames
                    continue
                }
            }
            try? await Task.sleep(nanoseconds: 35_000_000)
        }

        if !wasRunning {
            stop()
        }
        return samples
    }

    /// Capture a stable frame asynchronously with sensor warmup.
    /// Discards initial warmup frames to allow auto-exposure (AE) and auto-white-balance (AWB) to lock.
    public func capturePhotoAsync(
        cameraIndex: Int = 0,
        warmupFrames: Int = 10,
        timeoutSeconds: Double = 6.0
    ) async -> CVPixelBuffer? {
        let wasRunning = isRunning

        if !wasRunning {
            start(cameraIndex: cameraIndex, enablePreview: false)
        }

        let startTime = Date()
        var stableBuffer: CVPixelBuffer?

        while Date().timeIntervalSince(startTime) < timeoutSeconds {
            let snapshot = getSnapshot()
            if snapshot.count >= warmupFrames, let buffer = snapshot.buffer {
                stableBuffer = buffer
                break
            }

            try? await Task.sleep(nanoseconds: 50_000_000) // 50ms
        }

        if !wasRunning {
            stop()
        }

        return stableBuffer
    }

    /// Synchronous frame capture with 6-second timeout and 10-frame sensor warmup.
    public func capturePhoto(timeoutSeconds: Double = 6.0) -> CVPixelBuffer? {
        let semaphore = DispatchSemaphore(value: 0)
        var capturedBuffer: CVPixelBuffer?

        Task {
            capturedBuffer = await capturePhotoAsync(warmupFrames: 10, timeoutSeconds: timeoutSeconds)
            semaphore.signal()
        }

        _ = semaphore.wait(timeout: .now() + timeoutSeconds + 0.5)
        return capturedBuffer
    }

    // MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

    public func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)

        bufferLock.lock()
        frameCount += 1
        let currentCount = frameCount
        latestBuffer = pixelBuffer
        bufferLock.unlock()

        // Discard first 3 frames for fast auto-exposure warmup
        if currentCount >= 3 && !isSessionReady {
            DispatchQueue.main.async {
                self.isSessionReady = true
            }
        }

        // Notify delegate & raw callback
        delegate?.cameraDidCapture(pixelBuffer: pixelBuffer, timestamp: timestamp)
        onFrame?(pixelBuffer)

        // Headless daemon scans skip preview CGImage creation and duplicate preview Vision work
        guard previewEnabled else { return }

        // Throttle UI preview rendering to ~30 FPS (0.033s)
        let now = CACurrentMediaTime()
        guard (now - lastPreviewTime) >= 0.033 else { return }
        lastPreviewTime = now

        // Create CGImage for preview
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return }

        DispatchQueue.main.async { [weak self] in
            self?.currentFrame = cgImage
        }

        // Run lightweight face & attention tracking on preview feed (every ~6 frames)
        if currentCount % 6 == 0 && !isAnalyzingFace {
            isAnalyzingFace = true
            faceDetectionQueue.async { [weak self, cgImage] in
                defer { self?.isAnalyzingFace = false }
                let request = VNDetectFaceLandmarksRequest()
                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                try? handler.perform([request])
                let results = request.results ?? []

                var attention = false
                var status = "Looking for Face..."

                if let first = results.first {
                    let detector = LivenessDetector()
                    let eval = detector.evaluate(observation: first, requireAttention: true, antiSpoofing: false)
                    attention = eval.isValid
                    status = eval.isValid ? "Looking into Camera" : (eval.rejectionReason ?? "Looking Away")
                }

                DispatchQueue.main.async {
                    self?.detectedFaceCount = results.count
                    self?.detectedFaceRect = results.first?.boundingBox
                    self?.isAttentionActive = attention
                    self?.livenessStatusText = status
                }
            }
        }
    }
}
