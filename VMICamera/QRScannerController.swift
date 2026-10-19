import AVFoundation
import Foundation

enum QRScannerError: String {
    case denied = "Camera access is off for VMI Camera. Turn it on in Settings to scan QR codes."
    case unavailable = "No camera is available on this device."
    case failed = "The camera could not be started."

    var message: String { rawValue }
}

final class QRScannerController: NSObject, ObservableObject {
    let session = AVCaptureSession()

    private let sessionQueue = DispatchQueue(label: "com.vmi.camera.qr-scanner", qos: .userInitiated)
    private let metadataQueue = DispatchQueue(label: "com.vmi.camera.qr-scanner-metadata", qos: .userInteractive)
    private let metadataOutput = AVCaptureMetadataOutput()
    private var videoDevice: AVCaptureDevice?
    private var isConfigured = false
    private var isLocked = false

    @Published private(set) var scannedValue: String?
    @Published private(set) var torchAvailable = false
    @Published private(set) var torchEnabled = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var isRunning = false

    // MARK: - Lifecycle

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndRun()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                guard let self else { return }
                if granted {
                    self.configureAndRun()
                } else {
                    self.publishError(.denied)
                }
            }
        case .denied, .restricted:
            publishError(.denied)
        @unknown default:
            publishError(.failed)
        }
    }

    func stop() {
        sessionQueue.sync { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
        DispatchQueue.main.async {
            self.isRunning = false
            self.torchEnabled = false
        }
    }

    func resumeScanning() {
        metadataQueue.async { [weak self] in
            guard let self else { return }
            self.isLocked = false
            DispatchQueue.main.async { self.scannedValue = nil }
        }
    }

    // MARK: - Session configuration

    private func configureAndRun() {
        sessionQueue.async { [weak self] in
            guard let self else { return }

            if !self.isConfigured {
                guard self.configureSession() else { return }
                self.isConfigured = true
            }

            guard !self.session.isRunning else {
                DispatchQueue.main.async { self.isRunning = true }
                return
            }

            self.session.startRunning()
            let running = self.session.isRunning
            let torchAvailable = self.videoDevice?.hasTorch ?? false
            DispatchQueue.main.async {
                self.isRunning = running
                self.torchAvailable = torchAvailable
                if !running { self.errorMessage = QRScannerError.failed.message }
            }
        }
    }

    private func configureSession() -> Bool {
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        session.sessionPreset = .high

        guard
            let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
            let input = try? AVCaptureDeviceInput(device: device),
            session.canAddInput(input)
        else {
            publishError(.unavailable)
            return false
        }

        session.addInput(input)
        videoDevice = device
        configureDeviceForFastDetection(device)

        guard session.canAddOutput(metadataOutput) else {
            publishError(.failed)
            return false
        }
        session.addOutput(metadataOutput)

        // Intersect with what this device actually supports.
        let supported: [AVMetadataObject.ObjectType] = [.qr]
        metadataOutput.metadataObjectTypes = supported.filter {
            metadataOutput.availableMetadataObjectTypes.contains($0)
        }
        metadataOutput.setMetadataObjectsDelegate(self, queue: metadataQueue)

        return true
    }

    private func configureDeviceForFastDetection(_ device: AVCaptureDevice) {
        try? device.lockForConfiguration()
        defer { device.unlockForConfiguration() }

        if device.isFocusModeSupported(.continuousAutoFocus) {
            device.focusMode = .continuousAutoFocus
        }
        if device.isExposureModeSupported(.continuousAutoExposure) {
            device.exposureMode = .continuousAutoExposure
        }
    }

    // MARK: - Scanning area

    /// Restrict detection to the on-screen reticle. `rect` is in preview-layer
    /// coordinates; the conversion is only valid once the layer has a real frame,
    /// so this is re-driven by the view whenever the reticle moves.
    func setScanningRect(_ rect: CGRect, previewLayer layer: AVCaptureVideoPreviewLayer) {
        guard rect.width > 1, rect.height > 1 else { return }
        let converted = layer.metadataOutputRectConverted(fromLayerRect: rect)
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.metadataOutput.rectOfInterest = converted
        }
    }

    // MARK: - Torch

    func toggleTorch() {
        setTorch(enabled: !torchEnabled)
    }

    private func setTorch(enabled: Bool) {
        sessionQueue.async { [weak self] in
            guard let device = self?.videoDevice, device.hasTorch else { return }
            try? device.lockForConfiguration()
            device.torchMode = enabled ? .on : .off
            device.unlockForConfiguration()
            DispatchQueue.main.async { self?.torchEnabled = enabled }
        }
    }

    // MARK: - Errors

    private func publishError(_ error: QRScannerError) {
        DispatchQueue.main.async { [weak self] in
            self?.errorMessage = error.message
            self?.isRunning = false
        }
    }
}

extension QRScannerController: AVCaptureMetadataOutputObjectsDelegate {
    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !isLocked else { return }

        let value = metadataObjects
            .compactMap { ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }
            .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        guard let value else { return }

        isLocked = true
        DispatchQueue.main.async { [weak self] in
            self?.scannedValue = value
        }
    }
}
