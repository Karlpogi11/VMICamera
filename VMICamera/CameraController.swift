import AVFoundation
import UIKit
import Combine

class CameraController: NSObject, ObservableObject {
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.vmi.camera.capture-session", qos: .userInitiated)
    private var photoOutput = AVCapturePhotoOutput()
    private var movieOutput = AVCaptureMovieFileOutput()
    private var videoDevice: AVCaptureDevice?

    @Published var isSessionReady = false
    @Published var isRecording = false
    @Published var isFinishingRecording = false
    @Published var flashMode: AVCaptureDevice.FlashMode = .auto
    @Published var isFrontCamera = false
    @Published var zoomFactor: CGFloat = 1.0

    var onPhotoCaptured: ((Data) -> Void)?
    var onVideoSaved: ((URL) -> Void)?
    var onError: ((String) -> Void)?

    private var shouldStopSessionAfterRecording = false

    private var videoTempURL: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("vmi_temp_\(UUID().uuidString).mp4")
    }

    override init() {
        super.init()
        setupSession()
    }

    private func setupSession() {
        session.beginConfiguration()
        session.sessionPreset = .high

        addVideoInput(front: false)
        addAudioInput()

        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
            if let maxDimensions = deviceMaxPhotoDimensions() {
                photoOutput.maxPhotoDimensions = maxDimensions
            }
        }

        if session.canAddOutput(movieOutput) {
            session.addOutput(movieOutput)
        }

        configurePhotoOutput()
        session.commitConfiguration()
    }

    private func addAudioInput() {
        guard
            let device = AVCaptureDevice.default(for: .audio),
            let input = try? AVCaptureDeviceInput(device: device),
            session.canAddInput(input)
        else { return }

        session.addInput(input)
    }

    @discardableResult
    private func addVideoInput(front: Bool) -> Bool {
        // Remove existing video inputs
        session.inputs
            .compactMap { $0 as? AVCaptureDeviceInput }
            .filter { $0.device.hasMediaType(.video) }
            .forEach { session.removeInput($0) }

        let position: AVCaptureDevice.Position = front ? .front : .back
        guard
            let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
            let input = try? AVCaptureDeviceInput(device: device),
            session.canAddInput(input)
        else { return false }

        session.addInput(input)
        videoDevice = device
        configureDeviceForBestCapture(device)
        return true
    }

    func start() {
        sessionQueue.async { [weak self] in
            guard let self, !self.session.isRunning else {
                DispatchQueue.main.async { [weak self] in self?.isSessionReady = true }
                return
            }

            self.session.startRunning()
            let isRunning = self.session.isRunning
            DispatchQueue.main.async { [weak self] in
                self?.isSessionReady = isRunning
            }
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self else { return }

            if self.movieOutput.isRecording {
                self.shouldStopSessionAfterRecording = true
                DispatchQueue.main.async { [weak self] in
                    self?.isFinishingRecording = true
                }
                self.movieOutput.stopRecording()
            } else {
                self.session.stopRunning()
                DispatchQueue.main.async { [weak self] in
                    self?.isSessionReady = false
                }
            }
        }
    }

    // MARK: - Photo

    func capturePhoto() {
        sessionQueue.async { [weak self] in
            guard let self else { return }

            guard self.session.isRunning,
                  let connection = self.photoOutput.connection(with: .video),
                  connection.isEnabled else {
                DispatchQueue.main.async { [weak self] in
                    self?.onError?("Camera is still starting up. Tap capture again.")
                }
                return
            }

            let settings = AVCapturePhotoSettings()
            settings.flashMode = self.flashMode
            settings.maxPhotoDimensions = self.photoOutput.maxPhotoDimensions
            settings.photoQualityPrioritization = .speed
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    // MARK: - Video

    func startRecording() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard self.session.isRunning,
                  !self.movieOutput.isRecording,
                  !self.shouldStopSessionAfterRecording else { return }

            guard self.movieOutput.connection(with: .video) != nil else {
                self.reportError("Video output is not ready")
                return
            }

            self.movieOutput.startRecording(to: self.videoTempURL, recordingDelegate: self)
            // The output transitions asynchronously. Keep the stop action
            // available until the delegate confirms the final file state.
            DispatchQueue.main.async { [weak self] in
                self?.isRecording = true
                self?.isFinishingRecording = false
            }
        }
    }

    func stopRecording() {
        sessionQueue.async { [weak self] in
            guard let self else { return }

            if self.movieOutput.isRecording {
                DispatchQueue.main.async { [weak self] in
                    self?.isFinishingRecording = true
                }
                self.movieOutput.stopRecording()
            } else {
                DispatchQueue.main.async { [weak self] in
                    self?.isRecording = false
                    self?.isFinishingRecording = false
                }
            }
        }
    }

    // MARK: - Controls

    func toggleCamera() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard !self.movieOutput.isRecording, !self.shouldStopSessionAfterRecording else {
                self.reportError("Stop recording before switching camera")
                return
            }

            self.session.beginConfiguration()
            let nextCameraIsFront = !self.isFrontCamera
            self.addVideoInput(front: nextCameraIsFront)
            self.configurePhotoOutput()
            self.session.commitConfiguration()
            DispatchQueue.main.async { [weak self] in
                self?.isFrontCamera = nextCameraIsFront
            }
        }
    }

    func cycleFlash() {
        switch flashMode {
        case .auto: flashMode = .on
        case .on:   flashMode = .off
        case .off:  flashMode = .auto
        @unknown default: flashMode = .auto
        }
    }

    func setZoom(_ factor: CGFloat) {
        guard let device = videoDevice else { return }
        let clamped = max(1.0, min(factor, device.activeFormat.videoMaxZoomFactor))
        try? device.lockForConfiguration()
        device.videoZoomFactor = clamped
        device.unlockForConfiguration()
        zoomFactor = clamped
    }

    func focus(at devicePoint: CGPoint) {
        guard let device = videoDevice else { return }

        do {
            try device.lockForConfiguration()

            if device.isFocusPointOfInterestSupported {
                device.focusPointOfInterest = devicePoint
                if device.isFocusModeSupported(.autoFocus) {
                    device.focusMode = .autoFocus
                } else if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
            }

            if device.isExposurePointOfInterestSupported {
                device.exposurePointOfInterest = devicePoint
                if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                } else if device.isExposureModeSupported(.autoExpose) {
                    device.exposureMode = .autoExpose
                }
            }

            device.isSubjectAreaChangeMonitoringEnabled = true
            device.unlockForConfiguration()
        } catch {
            onError?("Failed to focus")
        }
    }

    private func configureDeviceForBestCapture(_ device: AVCaptureDevice) {
        do {
            try device.lockForConfiguration()

            if device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            }

            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            }

            if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                device.whiteBalanceMode = .continuousAutoWhiteBalance
            }

            if device.isLowLightBoostSupported {
                device.automaticallyEnablesLowLightBoostWhenAvailable = true
            }

            device.isSubjectAreaChangeMonitoringEnabled = true
            device.unlockForConfiguration()
        } catch {
            onError?("Failed to configure camera")
        }
    }

    private func configurePhotoOutput() {
        if let maxDimensions = deviceMaxPhotoDimensions() {
            photoOutput.maxPhotoDimensions = maxDimensions
        }

        photoOutput.maxPhotoQualityPrioritization = .speed

        if #available(iOS 17.0, *), photoOutput.isResponsiveCaptureSupported {
            photoOutput.isResponsiveCaptureEnabled = true
        }
    }

    private func deviceMaxPhotoDimensions() -> CMVideoDimensions? {
        guard let device = videoDevice else { return nil }
        return device.activeFormat.supportedMaxPhotoDimensions.last
    }
}

// MARK: - Photo Delegate

extension CameraController: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error = error {
            onError?(error.localizedDescription)
            return
        }
        guard let data = photo.fileDataRepresentation() else {
            onError?("Failed to get photo data")
            return
        }
        onPhotoCaptured?(data)
    }
}

// MARK: - Video Delegate

extension CameraController: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput,
                    didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection],
                    error: Error?) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            var savedURL: URL?
            var errorMessage: String?

            if let error = error as NSError? {
                // AVFoundation reports some "errors" even for successful stops
                // (e.g. no-data edge cases). If a playable file exists, keep it.
                if self.recordedFileIsUsable(at: outputFileURL) {
                    savedURL = outputFileURL
                } else {
                    try? FileManager.default.removeItem(at: outputFileURL)
                    // Suppress the benign "recording stopped" success code.
                    if error.domain != AVFoundationErrorDomain
                        || error.code != AVError.Code.operationInterrupted.rawValue {
                        errorMessage = error.localizedDescription
                    }
                }
            } else if self.recordedFileIsUsable(at: outputFileURL) {
                savedURL = outputFileURL
            } else {
                try? FileManager.default.removeItem(at: outputFileURL)
                errorMessage = "Video was too short to save"
            }

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isRecording = false
                self.isFinishingRecording = false
                if let savedURL { self.onVideoSaved?(savedURL) }
                if let errorMessage { self.onError?(errorMessage) }
            }

            if self.shouldStopSessionAfterRecording {
                self.shouldStopSessionAfterRecording = false
                self.session.stopRunning()
                DispatchQueue.main.async { [weak self] in
                    self?.isSessionReady = false
                }
            }
        }
    }

    private func reportError(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onError?(message)
        }
    }

    private func recordedFileIsUsable(at url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return (values?.fileSize ?? 0) > 0
    }
}
